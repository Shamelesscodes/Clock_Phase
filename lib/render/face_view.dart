import 'dart:ui' as ui show Image;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../core/time/clock_ticker.dart';
import '../domain/clock_face.dart';
import 'face_image_cache.dart';
import 'face_painter.dart';

/// Renders a clock face at whatever size its parent gives it.
///
/// The two painters are separated by a [RepaintBoundary] on purpose: the
/// backdrop involves gradient shaders, and without the boundary every clock
/// tick would re-rasterize them along with the digits. With it, the backdrop
/// is rasterized once per face and the tick only touches the element layer.
///
/// This is also where a face's declared animations are driven from. The ticker
/// is created lazily and started only when the face actually has motion the
/// current settings permit, so the default face — no animations — costs
/// exactly what it did before animations existed: one repaint per clock tick.
class FaceView extends StatefulWidget {
  const FaceView({
    super.key,
    required this.face,
    required this.snapshot,
    this.options = FaceRenderOptions.preview,
    this.animate = true,
  });

  final ClockFace face;
  final ClockSnapshot snapshot;
  final FaceRenderOptions options;

  /// Whether this surface is allowed to animate at all.
  ///
  /// Distinct from the power and effects gates: those are the user's and the
  /// device's answer, this is the *host's* — a thumbnail in a grid is a design
  /// sample and stays still no matter what the face asks for.
  final bool animate;

  @override
  State<FaceView> createState() => _FaceViewState();
}

class _FaceViewState extends State<FaceView>
    with SingleTickerProviderStateMixin {
  /// Seconds since the ticker started. Read by the element painter and, as its
  /// `repaint` listenable, the thing that drives each animation frame — no
  /// `setState`, so no widget in this subtree rebuilds while animating.
  final ValueNotifier<double> _clock = ValueNotifier<double>(0);

  Ticker? _ticker;

  /// Milliseconds since the displayed time last changed, while a transition
  /// is in flight, and infinite the rest of the time.
  final ValueNotifier<double> _sinceChange = ValueNotifier<double>(
    double.infinity,
  );

  /// Either signal repaints the element layer. Built once, so the painter is
  /// not resubscribed on every rebuild.
  late final Listenable _repaint = Listenable.merge([_clock, _sinceChange]);

  /// What the face showed before the last change — the text a transition is
  /// leaving.
  ClockSnapshot? _previousSnapshot;

  /// Ticker time of the first frame after the last change. Taken from the
  /// frame rather than the wall clock so the transition's zero is the first
  /// frame anyone could actually see.
  Duration? _changeOrigin;

  bool get _inTransition => _sinceChange.value.isFinite;

  /// Whether this face should animate a change of time at all. Honours the
  /// platform's reduce-motion setting as well as the app's effects level: a
  /// digit sliding a full screen-height is exactly the motion that setting
  /// exists to turn off.
  bool get _wantsTransitions =>
      widget.animate &&
      widget.options.effects.allowsAnimation &&
      widget.face.hasTransitions &&
      !(MediaQuery.maybeDisableAnimationsOf(context) ?? false);

  /// Whether the time moved by enough to show. A face that transitions only
  /// minute digits still receives a new snapshot whenever the battery level
  /// changes, and that must not start a transition that has nothing to move.
  bool _timeMoved(DateTime before, DateTime after) {
    final unit = widget.face.hasSecondTransitions ? 1000 : 60000;
    return before.millisecondsSinceEpoch ~/ unit !=
        after.millisecondsSinceEpoch ~/ unit;
  }

  /// Whether anything on this face is actually moving right now.
  ///
  /// Every gate has to agree, and each is a different party's answer: the host
  /// ([FaceView.animate]), the user (`EffectsLevel`), the device
  /// (`animationsPaused`), and the face itself.
  bool get _wantsMotion =>
      widget.animate &&
      widget.options.effects.allowsAnimation &&
      widget.face.hasAnimationsWhile(
        onBattery: widget.options.animationsPaused,
      );

  /// The decoded backdrop photograph, when the face has one.
  ui.Image? _backgroundImage;

  /// Which image [_backgroundImage] is for, so a face swapped mid-flight
  /// cannot be overtaken by the previous face's decode finishing late.
  String? _backgroundName;

  @override
  void initState() {
    super.initState();
    _syncTicker();
    _syncBackgroundImage();
  }

  @override
  void didUpdateWidget(FaceView oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Only the same face moving through time transitions. Paging to another
    // face, or editing this one, is a new design rather than a new minute.
    if (_wantsTransitions &&
        oldWidget.face.id == widget.face.id &&
        _timeMoved(oldWidget.snapshot.now, widget.snapshot.now)) {
      _previousSnapshot = oldWidget.snapshot;
      _changeOrigin = null;
      _sinceChange.value = 0;
    } else if (_inTransition && !_wantsTransitions) {
      // Effects dropped to minimal mid-flight: land immediately.
      _sinceChange.value = double.infinity;
    }
    // Covers editing an animation into or out of a face, toggling effects, and
    // the charger being plugged in — all of which change the answer.
    _syncTicker();
    _syncBackgroundImage();
  }

  void _syncBackgroundImage() {
    final background = widget.face.background;
    final name = background is ImageBackground ? background.image : null;
    if (name == _backgroundName) return;
    _backgroundName = name;

    if (name == null) {
      if (_backgroundImage != null) {
        setState(() => _backgroundImage = null);
      }
      return;
    }

    // Already decoded: take it now rather than through a future, so a face
    // paged back to does not flash its canvas colour for a frame.
    final ready = FaceImageCache.peek(name);
    if (ready != null) {
      _backgroundImage = ready;
      return;
    }

    _backgroundImage = null;
    FaceImageCache.load(name).then((image) {
      if (!mounted || _backgroundName != name) return;
      setState(() => _backgroundImage = image);
    });
  }

  void _syncTicker() {
    // A transition borrows the ticker only for as long as it runs. That is the
    // whole cost of one: a few hundred milliseconds of frames each minute, on
    // a face that otherwise repaints once a minute.
    if (_wantsMotion || _inTransition) {
      // Created on first need rather than in initState: a library grid holds
      // dozens of these, and a face without motion should never own a ticker.
      _ticker ??= createTicker(_onTick);
      if (!_ticker!.isActive) {
        _ticker!.start();
      }
    } else if (_ticker != null && _ticker!.isActive) {
      _ticker!.stop();
      // Rewind rather than freeze. A paused animation should show the element
      // as it was authored, not stranded at whatever value the last frame
      // happened to land on.
      _clock.value = 0;
    }
  }

  void _onTick(Duration elapsed) {
    if (_wantsMotion) {
      _clock.value = elapsed.inMicroseconds / Duration.microsecondsPerSecond;
    }
    if (!_inTransition) return;

    final origin = _changeOrigin ??= elapsed;
    final ms = (elapsed - origin).inMicroseconds / 1000.0;
    if (ms < widget.face.longestTransitionMs) {
      _sinceChange.value = ms;
      return;
    }
    // Landed. Infinity rather than the final value, so the painter draws the
    // element at rest instead of sampling the last frame of the transition.
    _sinceChange.value = double.infinity;
    _syncTicker();
  }

  @override
  void dispose() {
    _ticker?.dispose();
    _clock.dispose();
    _sinceChange.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          child: CustomPaint(
            painter: FaceBackgroundPainter(
              background: widget.face.background,
              options: widget.options,
              image: _backgroundImage,
            ),
            isComplex: true,
            willChange: false,
          ),
        ),
        CustomPaint(
          painter: FaceElementsPainter(
            face: widget.face,
            snapshot: widget.snapshot,
            options: widget.options,
            // Null, not a stopped clock: the painter reads a null clock as
            // "this surface does not animate" and draws every element at its
            // authored values, which is not the same as sampling a paused
            // animation at time zero.
            animationClock: _wantsMotion ? _clock : null,
            previousSnapshot: _previousSnapshot,
            sinceChange: _wantsTransitions ? _sinceChange : null,
            repaint: _wantsTransitions ? _repaint : null,
          ),
        ),
      ],
    );
  }
}

/// A [FaceView] driven by a live clock.
///
/// Chooses its own tick rate from the face's contents: a design without
/// seconds wakes once a minute. The ticker is released while a route covers
/// the preview.
class LiveFaceView extends StatefulWidget {
  const LiveFaceView({
    super.key,
    required this.face,
    this.options = FaceRenderOptions.preview,
    this.batteryPercent,
    this.isCharging = false,
  });

  final ClockFace face;
  final FaceRenderOptions options;
  final int? batteryPercent;
  final bool isCharging;

  @override
  State<LiveFaceView> createState() => _LiveFaceViewState();
}

class _LiveFaceViewState extends State<LiveFaceView> {
  ClockTicker? _ticker;
  DateTime _lastVisibleTime = DateTime.now();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // An opaque route disables TickerMode for the route beneath it. The
    // clock uses a Timer, so it needs to be stopped explicitly.
    if (TickerMode.of(context)) {
      _ticker ??= ClockTicker(resolution: _resolutionFor(widget.face));
    } else if (_ticker case final ticker?) {
      _lastVisibleTime = ticker.value;
      ticker.dispose();
      _ticker = null;
    }
  }

  @override
  void didUpdateWidget(LiveFaceView oldWidget) {
    super.didUpdateWidget(oldWidget);
    _ticker?.resolution = _resolutionFor(widget.face);
  }

  static TickResolution _resolutionFor(ClockFace face) =>
      face.needsSecondTicks ? TickResolution.second : TickResolution.minute;

  @override
  void dispose() {
    _ticker?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ticker = _ticker;
    if (ticker == null) {
      return _faceAt(_lastVisibleTime, animate: false);
    }
    return ValueListenableBuilder<DateTime>(
      valueListenable: ticker,
      builder: (context, now, _) => _faceAt(now),
    );
  }

  FaceView _faceAt(DateTime now, {bool animate = true}) => FaceView(
    face: widget.face,
    snapshot: ClockSnapshot(
      now: now,
      batteryPercent: widget.batteryPercent,
      isCharging: widget.isCharging,
    ),
    options: widget.options,
    animate: animate,
  );
}

/// Non-interactive thumbnail of a face at a fixed sample time.
///
/// Deliberately static: a grid of these must not each own a timer, and a
/// frozen 9:41 reads as a design sample rather than a broken clock. The same
/// reasoning rules out animating them — a wall of independently pulsing cards
/// is unreadable, and it would put every visible cell on the frame budget.
class FaceThumbnail extends StatelessWidget {
  const FaceThumbnail({
    super.key,
    required this.face,
    this.options = FaceRenderOptions.preview,
  });

  final ClockFace face;
  final FaceRenderOptions options;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: FaceView(
        face: face,
        snapshot: ClockSnapshot.preview(),
        options: options,
        animate: false,
      ),
    );
  }
}
