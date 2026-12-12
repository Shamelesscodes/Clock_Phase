import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:screen_brightness/screen_brightness.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../app/providers.dart';
import '../../core/display_rate.dart';
import '../../core/theme/tokens.dart';
import '../../core/time/clock_ticker.dart';
import '../../core/widgets/page_dots.dart';
import '../../domain/app_settings.dart';
import '../../domain/clock_face.dart';
import '../../domain/clock_element.dart';
import '../../render/burn_in.dart';
import '../../render/face_painter.dart';
import '../../render/face_view.dart';
import '../../services/lockscreen_service.dart';
import 'ambient_controls.dart';
import 'now_playing_popup.dart';
import 'standby_panes.dart';
import 'widget_pane.dart';

final _lightBand = StreamProvider.autoDispose<int>(
  (ref) => const EventChannel(
    'org.openclock/light',
  ).receiveBroadcastStream().cast<int>(),
);

Color _widgetAccent(ClockFace face, Color background) {
  if (face.background is ImageBackground) return background;
  // Ink and hands carry the palette when a clock is drawn on black.
  double chroma(Color c) =>
      math.max(c.r, math.max(c.g, c.b)) - math.min(c.r, math.min(c.g, c.b));
  var best = background;
  for (final element in face.elements.where((e) => e.visible)) {
    final colors = switch (element) {
      TimeElement() => [...element.digitColors, element.color],
      AnalogHandsElement() => [
        element.hourHandColor,
        element.minuteHandColor,
        element.secondHandColor,
      ],
      DotScaleElement() => [element.activeColor],
      _ => [element.color],
    };
    for (final value in colors) {
      final candidate = Color(value);
      if (candidate.a > 0 && chroma(candidate) > chroma(best)) best = candidate;
    }
  }
  return best;
}

/// The nightstand display.
///
/// Landscape, full immersive, screen held awake. The layout is StandBy's — a
/// clock pane and a widget pane side by side — but which arrangement is on
/// screen is a gesture rather than a setting:
///
/// - **swipe across** to walk the three stops: the clock alone, both panes,
///   then the widget pane alone,
/// - **swipe along** to change the face, or, over the widget pane, the tile.
///
/// Two axes, two questions, and neither of them requires leaving the screen.
/// Where the panes end up is still written to settings, so the display comes
/// back the way it was left.
///
/// Everything about this screen is built around staying lit for hours:
/// - one ticker for the whole screen, waking on the minute unless a face
///   genuinely shows seconds,
/// - burn-in state derived from that same tick rather than its own timer,
/// - face animations run only on the selected clock page.
class StandbyScreen extends ConsumerStatefulWidget {
  const StandbyScreen({super.key, this.initialFaceId});

  final String? initialFaceId;

  @override
  ConsumerState<StandbyScreen> createState() => _StandbyScreenState();
}

class _StandbyScreenState extends ConsumerState<StandbyScreen>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  /// Extra size a face gets while it has the display to itself.
  ///
  /// Handed back as the widget pane arrives, and interpolated rather than
  /// switched so the type does not jump a step at the end of the swipe.
  static const double _fullBleedBoost = 1.15;

  /// Fling speed, in logical pixels a second, past which the direction of the
  /// swipe decides the outcome rather than how far it got.
  static const double _flingVelocity = 320;

  late final ClockTicker _ticker;
  late final AnimationController _reveal;

  /// Recreated rather than reused, because either pane leaves the tree once it
  /// is fully off the display. See [_restored].
  late PageController _clockPageController;
  late PageController _widgetPageController;

  Timer? _controlsTimer;
  bool _controlsVisible = false;
  bool _layoutLocked = false;
  bool _foreground = true;
  double? _requestedBrightness;
  int _clockPage = 0;
  int _widgetPage = 0;

  /// Where [_reveal] is heading once nothing is dragging it, so a settings
  /// change made elsewhere is only chased once rather than on every rebuild.
  double _revealTarget = 0;
  bool _draggingReveal = false;

  /// The face list arrives asynchronously, so the requested starting face can
  /// only be honored once it has loaded — and only once, or every rebuild
  /// would yank the user back to where they started.
  bool _appliedInitialFace = false;

  /// Which way up the display was on the previous build, so a turn can be
  /// noticed and the panes put back on the pages they were on.
  Orientation? _lastOrientation;

  /// Set across the frame a rotation is being absorbed in, so a page a resized
  /// `PageView` reports on its way through cannot be mistaken for the user
  /// having swiped.
  bool _restoringPages = false;

  /// Whether this screen currently holds the device backlight down.
  bool _dimmed = false;

  bool _immersive = false;
  AmbientOrientation? _appliedOrientation;

  /// Whether this screen has asked to be drawn in front of the keyguard.
  ///
  /// Tracked rather than re-read from settings on the way out: the toggle can
  /// be turned off from the settings screen while ambient is open, and the
  /// window still has to be handed back by whoever took it.
  bool _overLockscreen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ticker = ClockTicker()..addListener(_onTick);
    _clockPageController = PageController();
    _widgetPageController = PageController();

    final settings = ref.read(settingsProvider);
    _revealTarget = _storedStop(settings);
    _reveal = AnimationController(
      vsync: this,
      duration: Tokens.motionSlow,
      value: _revealTarget,
      upperBound: kMaxReveal,
    );

    _enterAmbient();
  }

  Future<void> _enterAmbient() async {
    final settings = ref.read(settingsProvider);

    // First, and before the immersive switch. A phone put down for the night is
    // a locked phone, so on the path that matters most — a charger firing at
    // 2am — the window has to be in front of the keyguard before anything else
    // changes how it is presented. Asking afterwards makes the arrival a
    // two-step visible shuffle instead of the screen simply being the clock.
    await _applyLockscreen(settings.showOverLockscreen);

    await _applyOrientation(settings.orientation);
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _immersive = true;

    // The screen must stay on — that is the entire point of the mode.
    await WakelockPlus.enable();

    // Ask the panel to scan slower. Nothing in Dart can do this, and it saves
    // power that an idle render pipeline does not.
    await DisplayRate.request(settings.refreshRateHz);
  }

  /// Takes the window in front of the keyguard, or hands it back.
  ///
  /// Only ever called with the two states this screen can be in, and it records
  /// which one it left the window in so leaving can undo exactly that. The app
  /// outside ambient mode has no business floating over a lock screen.
  Future<void> _applyLockscreen(bool enabled) async {
    if (_overLockscreen == enabled) return;
    _overLockscreen = enabled;

    final service = ref.read(lockscreenServiceProvider);
    if (enabled) {
      await service.enableShowWhenLocked();
    } else {
      await service.disableShowWhenLocked();
    }
  }

  /// Leaves ambient mode, offering the user their phone back.
  ///
  /// The keyguard is only touched when it is actually up *and* this screen was
  /// the thing in front of it: popping back to a shell hidden behind a lock
  /// screen would look like the app had closed, but putting a PIN prompt in
  /// front of someone who never locked their phone is worse. A declined prompt
  /// is a real answer — the pop still happens, and the phone stays locked with
  /// the keyguard where it belongs.
  Future<void> _exitToPhone() async {
    if (_overLockscreen) {
      final service = ref.read(lockscreenServiceProvider);
      if (await service.isDeviceLocked()) {
        await service.dismissKeyguard();
      }
    }
    if (mounted) await Navigator.of(context).maybePop();
  }

  Future<void> _applyOrientation(AmbientOrientation orientation) async {
    _appliedOrientation = orientation;

    await SystemChrome.setPreferredOrientations(switch (orientation) {
      AmbientOrientation.landscape => const [
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ],
      AmbientOrientation.portrait => const [
        DeviceOrientation.portraitUp,
        DeviceOrientation.portraitDown,
      ],
      AmbientOrientation.auto => const <DeviceOrientation>[],
    });

    // Then say it again natively, because the call above cannot express what
    // Auto Rotate actually means here.
    //
    // Neither of the framework's ways of asking for "any orientation" — all
    // four, or none — escapes the system rotation lock, and a phone being put
    // in a dock is very likely to have that lock on. The platform call uses
    // the sensor mode, so the face follows the device the way the setting
    // says it will. On anything without the channel this is a no-op and the
    // framework call above stands.
    await DisplayRate.setOrientation(switch (orientation) {
      AmbientOrientation.landscape => 'landscape',
      AmbientOrientation.portrait => 'portrait',
      AmbientOrientation.auto => 'auto',
    });
  }

  /// Re-asserts the wakelock if anything dropped it.
  ///
  /// `enable()` alone is not reliable across a long session: some OEM power
  /// managers release the lock, and returning from another app can land here
  /// without a `resumed` callback. Checking costs a single platform call and
  /// rides the tick that already exists, so it is effectively free insurance
  /// against the screen going dark mid-night.
  Future<void> _ensureAwake() async {
    try {
      if (!await WakelockPlus.enabled) await WakelockPlus.enable();
    } on Object {
      // Nothing actionable; the display simply follows the system timeout.
    }
  }

  /// Lowering the backlight is the single largest power lever available, far
  /// bigger than anything in the render pipeline.
  ///
  /// It is also the setting most capable of leaving the phone in a state the
  /// user cannot explain, so it is scoped tightly: applied only while this
  /// screen is on top and in front, and given back at every exit — popping the
  /// route, being backgrounded, or the process being torn down. [_dimmed]
  /// records whether this screen currently owns the backlight so those paths
  /// can be idempotent.
  Future<void> _applySystemBrightness(double value) async {
    try {
      await ScreenBrightness().setApplicationScreenBrightness(
        value.clamp(0.0, 1.0),
      );
      _dimmed = true;
    } on Object {
      // Permission-restricted on some OEM builds; software dimming still applies.
    }
  }

  /// Hands the backlight back to the system.
  ///
  /// Resets rather than restores a captured value on purpose: the phone's own
  /// brightness is whatever the system says it is *now*, which is not
  /// necessarily what it was when ambient opened — auto-brightness may well
  /// have moved it in the hours since.
  Future<void> _releaseSystemBrightness() async {
    if (!_dimmed) return;
    _dimmed = false;
    try {
      await ScreenBrightness().resetApplicationScreenBrightness();
    } on Object {
      // Nothing to restore.
    }
  }

  Future<void> _exitAmbient() async {
    _controlsTimer?.cancel();

    // Brightness first, and on its own.
    //
    // It used to be fourth, behind three awaited platform calls, in a method
    // that `dispose` fires and does not wait for. Any one of those stalling or
    // throwing left the phone stranded dim with nothing on screen to explain
    // it — the worst failure this screen can produce, because the user cannot
    // see what took their backlight or how to get it back. Nothing else here
    // has a consequence the user has to live with, so nothing else goes first.
    //
    // `deactivate` has usually done this already; this is the path for
    // everything that is not a route pop.
    await _releaseSystemBrightness();

    // An app left floating over the lock screen after the user walked away
    // from the dock is a privacy problem rather than a leftover flag.
    await _applyLockscreen(false);
    await WakelockPlus.disable();
    // Releasing this matters more than setting it: a stranded 30 Hz request
    // would make the whole phone feel broken after leaving ambient.
    await DisplayRate.clear();
    if (_immersive) {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      // Back to upright, not to all four. Releasing the sensor lock matters as
      // much as setting it — a stranded FULL_SENSOR would leave the rest of the
      // app ignoring the user's rotation lock long after ambient closed — but
      // handing every other screen the freedom to rotate was the other half of
      // that bug, and the reason Auto Rotate turned the whole app on its side.
      await DisplayRate.restoreAppOrientation();
      _immersive = false;
    }
    PixelDimmingPainter.evictCache();
  }

  void _onTick() {
    // Piggyback both the battery poll and the wakelock check on the clock tick
    // rather than owning timers for them.
    ref.read(batteryProvider.notifier).refresh();
    _ensureAwake();
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      setState(() {
        _foreground = false;
        _requestedBrightness = null;
      });
      WakelockPlus.disable();
      // Given back whenever this screen is not the thing being looked at.
      // Application brightness is a window attribute, so leaving it set while
      // the user is in another app is at best untidy — and at worst, if the
      // process is killed while backgrounded, it is the last thing that ever
      // happens to it.
      _releaseSystemBrightness();
      evictTextCache();
    } else if (state == AppLifecycleState.resumed) {
      _ensureAwake();
      // And taken back on the way in, so returning to the dock is not a
      // brighter screen than leaving it was.
      setState(() => _foreground = true);
    }
  }

  /// Gives the backlight back the moment this screen leaves the tree.
  ///
  /// `deactivate` runs synchronously as the route is popped, which is a frame
  /// earlier than `dispose` and — unlike `dispose` — before anything about this
  /// state is torn down. The backlight is the one thing here the user keeps
  /// after they navigate away, so it is released at the earliest point the
  /// framework offers rather than from an async teardown nobody awaits.
  ///
  /// Safe to run twice: [_releaseSystemBrightness] is a no-op once released.
  @override
  void deactivate() {
    _releaseSystemBrightness();
    super.deactivate();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controlsTimer?.cancel();
    _ticker
      ..removeListener(_onTick)
      ..dispose();
    _reveal.dispose();
    _clockPageController.dispose();
    _widgetPageController.dispose();
    _exitAmbient();
    super.dispose();
  }

  void _revealControls() {
    _controlsTimer?.cancel();
    setState(() => _controlsVisible = true);
    _controlsTimer = Timer(const Duration(seconds: 5), () {
      if (mounted) setState(() => _controlsVisible = false);
    });
  }

  void _hideControls() {
    _controlsTimer?.cancel();
    if (_controlsVisible) setState(() => _controlsVisible = false);
  }

  // ── the widget pane, and the swipe that brings it out ──────────────────────

  /// Which of the three stops the stored settings describe, as a reveal value.
  ///
  /// Turning every tile off is a complete answer on its own, so it collapses to
  /// the clock alone rather than leaving part — or all — of the display holding
  /// an empty pane. It also disables the gesture, because there is nothing on
  /// the other side of it.
  static double _storedStop(AppSettings settings) =>
      settings.widgets.isEmpty ? 0.0 : settings.standbyLayout.index.toDouble();

  /// Chases a stop that was chosen somewhere else — the settings screen, or
  /// every tile being turned off while ambient is open.
  ///
  /// A finger on the display outranks all of that, and the animation is only
  /// started once per target rather than on every rebuild that agrees with it.
  void _syncReveal(double target) {
    if (_draggingReveal || _revealTarget == target) return;
    _revealTarget = target;
    // Deferred: starting an animation during a build would notify listeners
    // mid-build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _draggingReveal || _revealTarget != target) return;
      _reveal.animateTo(target, curve: Tokens.motionCurve);
    });
  }

  void _dragReveal(DragUpdateDetails details, double travel, double direction) {
    if (travel <= 0) return;
    _draggingReveal = true;
    // Dragging towards the trailing edge pulls the next pane in after the
    // finger, which is the direction they live in.
    _reveal.value = (_reveal.value - direction * details.primaryDelta! / travel)
        .clamp(0.0, kMaxReveal);
  }

  void _endRevealDrag(DragEndDetails? details, double direction) {
    if (!_draggingReveal) return;
    _draggingReveal = false;

    // A flick is an instruction on its own: it says which way, not how far, so
    // a short fast swipe moves a whole stop where a short slow one would fall
    // back. One stop at a time, whatever the speed — a hard fling that skipped
    // the middle arrangement would be a gesture nobody could aim.
    final velocity = -direction * (details?.primaryVelocity ?? 0);
    final settled = _revealTarget;
    final double stop;
    if (velocity.abs() > _flingVelocity) {
      stop = velocity > 0 ? settled + 1 : settled - 1;
    } else {
      stop = _reveal.value.roundToDouble();
    }

    _settleReveal(stop.clamp(0.0, kMaxReveal));
  }

  void _settleReveal(double stop) {
    _revealTarget = stop;
    _reveal.animateTo(stop, curve: Tokens.motionCurve);

    // The swipe and the settings screen are two ways of saying the same thing,
    // so the gesture writes where the settings screen reads. That is also what
    // makes the arrangement survive the dock being closed and reopened.
    final layout = StandbyLayout
        .values[stop.round().clamp(0, StandbyLayout.values.length - 1)];
    ref
        .read(settingsProvider.notifier)
        .update((s) => s.copyWith(standbyLayout: layout));
  }

  /// A pane's controller, on the page that pane was last left on.
  ///
  /// Either pane leaves the tree once it is fully off the display — the clock
  /// at the third stop, the widget pane at the first — and leaving detaches its
  /// controller. A `PageController` reattaches at its `initialPage`, which is
  /// final, so coming back on the right page means a *new* controller rather
  /// than a jump a frame after the pane reappears, which would be visible.
  ///
  /// Safe to do from a build: a controller with no clients has no scroll
  /// position to pull out from under anything, and the pane that is about to
  /// take this one has not been mounted yet.
  static PageController _restored(
    PageController current,
    int page,
    void Function(PageController) replace,
  ) {
    if (!current.hasClients && current.initialPage != page) {
      current.dispose();
      final next = PageController(initialPage: page);
      replace(next);
      return next;
    }
    return current;
  }

  PageController _clockPaneController(int page) => _restored(
    _clockPageController,
    page,
    (next) => _clockPageController = next,
  );

  PageController _widgetPaneController(int page) => _restored(
    _widgetPageController,
    page,
    (next) => _widgetPageController = next,
  );

  // ── rotation ───────────────────────────────────────────────────────────────

  /// Puts both panes back on the page they were on before the display turned.
  ///
  /// Rotating must not change which face is showing. The panes are laid out so
  /// that turning the display no longer rebuilds them — that was the actual
  /// bug, and the comment on [StandbyPanes] explains it — but a `PageView`
  /// still stores its position in pixels and still has to re-derive the page
  /// when its viewport changes shape. Re-asserting the page this state already
  /// knows about costs one jump on the frames where the display turned, and
  /// makes the guarantee explicit rather than emergent.
  void _restorePagesAfterRotation(int faceCount, int tileCount) {
    _restoringPages = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;

      // Clamped against what is on screen now, because a face deleted from the
      // library while ambient was open would leave this pointing past the end.
      final face = _clockPage.clamp(0, faceCount - 1);
      if (_clockPageController.hasClients &&
          _clockPageController.page?.round() != face) {
        _clockPageController.jumpToPage(face);
      }

      if (tileCount > 0) {
        final tile = _widgetPage.clamp(0, tileCount - 1);
        if (_widgetPageController.hasClients &&
            _widgetPageController.page?.round() != tile) {
          _widgetPageController.jumpToPage(tile);
        }
      }

      _restoringPages = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final base = ref.watch(settingsProvider);
    final now = _ticker.value;
    final automation = base.standby;
    final style = automation.style(automation.profile(now));
    final scheduled = automation.enabled('profiles');
    final band = automation.enabled('sensor') && _foreground
        ? ref.watch(_lightBand).valueOrNull
        : null;
    final factor = switch (band) {
      0 => 0.30,
      1 => 0.55,
      2 => 0.8,
      _ => 1.0,
    };
    final ceiling = scheduled ? style.brightness : base.ambientBrightness;
    final brightness = (ceiling * factor).clamp(
      AppSettings.minAmbientBrightness,
      1.0,
    );
    final settings = base.copyWith(
      ambientBrightness: brightness,
      effectsLevel: scheduled
          ? EffectsLevel.values.byName(style.effects)
          : base.effectsLevel,
      widgetColor: scheduled ? style.color : base.widgetColor,
      faceInkColor: scheduled ? style.color : base.faceInkColor,
    );
    if (_foreground &&
        settings.controlSystemBrightness &&
        _requestedBrightness != brightness) {
      _requestedBrightness = brightness;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _foreground && _requestedBrightness == brightness) {
          _applySystemBrightness(brightness);
        }
      });
    }
    final battery = ref.watch(batteryProvider);
    final library = ref.watch(faceLibraryProvider);

    final faces = library.valueOrNull ?? const <ClockFace>[];
    if (faces.isEmpty) {
      return const ColoredBox(
        color: Tokens.ambientBlack,
        child: Center(
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: Tokens.inkTertiary,
            ),
          ),
        ),
      );
    }

    if (_appliedOrientation != null &&
        _appliedOrientation != settings.orientation) {
      // Changed from the controls while ambient is open.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _applyOrientation(settings.orientation);
      });
    }

    if (_overLockscreen != settings.showOverLockscreen) {
      // Turned off from the settings screen with the dock still open behind
      // it. Applied here rather than only on the way out, so revoking it takes
      // the clock off the lock screen at once rather than at some later exit.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _applyLockscreen(settings.showOverLockscreen);
      });
    }

    if (!_appliedInitialFace) {
      _appliedInitialFace = true;
      final wanted = widget.initialFaceId ?? settings.activeFaceId;
      final index = faces.indexWhere((f) => f.id == wanted);
      if (index > 0) {
        _clockPage = index;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_clockPageController.hasClients) {
            _clockPageController.jumpToPage(index);
          }
        });
      }
    }

    final canReveal = settings.widgets.isNotEmpty;
    _syncReveal(_storedStop(settings));

    // Match the ticker to the face actually on screen: only pay for 1 Hz when
    // the visible design has something that moves every second.
    final activeClockPage = _clockPage.clamp(0, faces.length - 1);
    final activeFace = faces[activeClockPage];
    final showsClock = !canReveal || settings.standbyLayout.showsClock;
    final activeWidgetPage = canReveal
        ? _widgetPage.clamp(0, settings.widgets.length - 1)
        : 0;
    // A widget can ask for seconds just as a face can — the seconds tile is
    // unreadable at one frame a minute — so both get a say in the rate, but
    // only while the pane holding it is actually out.
    final wantsSeconds =
        (showsClock && activeFace.needsSecondTicks) ||
        (canReveal &&
            settings.standbyLayout.showsWidgets &&
            settings.widgets[activeWidgetPage].needsSecondTicks);
    final desired = wantsSeconds
        ? TickResolution.second
        : TickResolution.minute;
    if (_ticker.resolution != desired) {
      // Deferred: changing the ticker mid-build would notify listeners during
      // a build phase.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _ticker.resolution = desired;
      });
    }

    final nightActive = settings.isNightModeActive(now);
    final viewport = MediaQuery.sizeOf(context);
    final isPortrait = viewport.height > viewport.width;

    final orientation = isPortrait
        ? Orientation.portrait
        : Orientation.landscape;
    if (_lastOrientation != null && _lastOrientation != orientation) {
      _restorePagesAfterRotation(faces.length, settings.widgets.length);
    }
    _lastOrientation = orientation;

    final options = FaceRenderOptions(
      // Faces are authored against a portrait phone canvas. Shown in a wide
      // landscape pane they read small and far away, so they get a boost —
      // but upright the canvas already matches how they were drawn, and
      // boosting there would push them past the edges. The user's own scale
      // rides on top of that, because how far away a nightstand sits is not
      // something a constant can know.
      sizeScale: (isPortrait ? 1.0 : 1.28) * settings.faceScale,
      is24Hour: settings.is24Hour,
      effects: settings.effectsLevel,
      luminance: settings.ambientBrightness,
      nightTint: nightActive ? settings.nightTintStrength : 0.0,
      // Ambient mode is the one surface where the power state is real: a
      // nightstand display runs for hours, and an animation is the only thing
      // a face can ask for that costs current continuously rather than once.
      // Only animations that opted in are affected — this reports the state,
      // it does not overrule the author.
      animationsPaused: battery.percent != null && !battery.isCharging,
      // Null unless the user reached for the ink swatches, in which case every
      // face on the display draws its type in that colour.
      inkOverride: settings.faceInkColor,
    );

    final burnIn = BurnInEngine.stateAt(
      now: now,
      strength: settings.burnInStrength,
      mode: settings.burnInMode,
    );

    final snapshot = ClockSnapshot(
      now: now,
      batteryPercent: battery.percent,
      isCharging: battery.isCharging,
    );

    // ── which axis does what ─────────────────────────────────────────────────
    //
    // The panes always split along the display's *long* axis, because that is
    // the only direction there is room to split in: side by side on a phone on
    // its side, stacked upright. So the swipe that moves between the three
    // stops runs along that axis, and paging through faces and tiles takes the
    // other one. Both flip together when the display turns, which keeps the
    // gesture pointing the same way at the thing it moves — the pane follows
    // your finger, whichever way up the phone is.
    //
    //   landscape   swipe ↔ walks the stops,  swipe ↕ pages
    //   portrait    swipe ↕ walks the stops,  swipe ↔ pages
    final revealAxis = isPortrait ? Axis.vertical : Axis.horizontal;
    final revealDirection = settings.widgetPreferences.paneFirst ? -1.0 : 1.0;
    final pagingAxis = isPortrait ? Axis.horizontal : Axis.vertical;
    final travel =
        (isPortrait ? viewport.height : viewport.width) * kWidgetPaneFraction;

    // The user's colour when they picked one, otherwise the face's own — which
    // keeps the original behaviour of the pane taking its hue from the clock
    // beside it. For a face backed by a photograph "its own" means a colour
    // read out of the picture; see [faceAccent].
    final paneAccent = Color(
      settings.widgetColor ??
          settings.faceInkColor ??
          _widgetAccent(
            activeFace,
            Color(faceAccent(ref, activeFace)),
          ).toARGB32(),
    );

    return PopScope(
      canPop: !_layoutLocked,
      child: Scaffold(
        backgroundColor: Tokens.ambientBlack,
        body: Stack(
          fit: StackFit.expand,
          children: [
            ExcludeSemantics(
              excluding: _layoutLocked,
              child: IgnorePointer(
                ignoring: _layoutLocked,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _controlsVisible ? _hideControls : _revealControls,
                  // Only the axis the panes move on. The other one belongs to the
                  // `PageView` inside each pane, and the gesture arena hands it over
                  // without either recognizer having to know about the other — which is
                  // also why exactly one of these two pairs is ever wired up at a time.
                  onHorizontalDragUpdate:
                      canReveal && revealAxis == Axis.horizontal
                      ? (details) =>
                            _dragReveal(details, travel, revealDirection)
                      : null,
                  onHorizontalDragEnd:
                      canReveal && revealAxis == Axis.horizontal
                      ? (details) => _endRevealDrag(details, revealDirection)
                      : null,
                  onHorizontalDragCancel:
                      canReveal && revealAxis == Axis.horizontal
                      ? () => _endRevealDrag(null, revealDirection)
                      : null,
                  onVerticalDragUpdate: canReveal && revealAxis == Axis.vertical
                      ? (details) =>
                            _dragReveal(details, travel, revealDirection)
                      : null,
                  onVerticalDragEnd: canReveal && revealAxis == Axis.vertical
                      ? (details) => _endRevealDrag(details, revealDirection)
                      : null,
                  onVerticalDragCancel: canReveal && revealAxis == Axis.vertical
                      ? () => _endRevealDrag(null, revealDirection)
                      : null,
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: Transform.translate(
                          offset: burnIn.offset,
                          child: StandbyPanes(
                            reveal: _reveal,
                            widgetFirst: settings.widgetPreferences.paneFirst,
                            clockBuilder: (context, t) => _ClockPane(
                              faces: faces,
                              controller: _clockPaneController(activeClockPage),
                              snapshot: snapshot,
                              options: options.scaled(
                                lerpDouble(_fullBleedBoost, 1.0, t)!,
                              ),
                              axis: pagingAxis,
                              currentPage: activeClockPage,
                              onPageChanged: _onClockPageChanged(faces),
                            ),
                            widgetBuilder: canReveal
                                ? (context) => WidgetPane(
                                    controller: _widgetPaneController(
                                      activeWidgetPage,
                                    ),
                                    snapshot: snapshot,
                                    options: options,
                                    settings: settings,
                                    accent: paneAccent,
                                    axis: pagingAxis,
                                    currentPage: activeWidgetPage,
                                    onPageChanged: (index) =>
                                        setState(() => _widgetPage = index),
                                  )
                                : null,
                          ),
                        ),
                      ),

                      if (burnIn.dimming)
                        Positioned.fill(
                          child: IgnorePointer(
                            child: RepaintBoundary(
                              child: CustomPaint(
                                painter: PixelDimmingPainter(
                                  gridPhase: burnIn.gridPhase,
                                  devicePixelRatio:
                                      MediaQuery.devicePixelRatioOf(context),
                                  strength: burnIn.dimStrength,
                                ),
                              ),
                            ),
                          ),
                        ),

                      // Only while the face has the display to itself: with the pane out
                      // there is a Now Playing tile to select, and two media surfaces at
                      // once would be one too many. Leaving the tree also takes the
                      // badge's animation and any open transport with it.
                      Positioned.fill(
                        child: Transform.translate(
                          // Rides the burn-in walk with the face. This is the one part of
                          // the media UI that is held on screen for hours, so it is also
                          // the one part that has to move.
                          offset: burnIn.offset,
                          child: AnimatedBuilder(
                            animation: _reveal,
                            builder: (context, child) => _reveal.value > 0
                                ? const SizedBox.shrink()
                                : child!,
                            child: NowPlayingOverlay(
                              options: options,
                              tint: paneAccent,
                              // Out of the way of the face name, which the control bar
                              // puts in exactly this spot.
                              topInset: _controlsVisible ? 72 : 14,
                            ),
                          ),
                        ),
                      ),

                      Positioned.fill(
                        child: AmbientControls(
                          visible: _controlsVisible,
                          settings: settings,
                          now: now,
                          faceName: activeFace.name,
                          hasWidgets: canReveal,
                          onKeepAlive: _revealControls,
                          onExit: _exitToPhone,
                          onLock: () {
                            _hideControls();
                            setState(() => _layoutLocked = true);
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Layout locked. Hold the screen to unlock.',
                                ),
                              ),
                            );
                          },
                          onSettingsChanged: (transform) {
                            ref.read(settingsProvider.notifier).update((
                              current,
                            ) {
                              if (!scheduled) return transform(current);
                              final changed = transform(settings);
                              final appearanceChanged =
                                  changed.ambientBrightness !=
                                      settings.ambientBrightness ||
                                  changed.effectsLevel !=
                                      settings.effectsLevel ||
                                  changed.faceInkColor != settings.faceInkColor;
                              if (!appearanceChanged) return transform(current);
                              final profile = automation.profile(now);
                              return current.copyWith(
                                standby: current.standby.change({
                                  profile: {
                                    'brightness':
                                        changed.ambientBrightness ==
                                            settings.ambientBrightness
                                        ? style.brightness
                                        : changed.ambientBrightness,
                                    'effects': changed.effectsLevel.name,
                                    'color':
                                        changed.faceInkColor ?? style.color,
                                  },
                                }),
                              );
                            });
                            _revealControls();
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (_layoutLocked)
              Semantics(
                label: 'Unlock Standby layout',
                onLongPress: () => setState(() => _layoutLocked = false),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  excludeFromSemantics: true,
                  onLongPress: () => setState(() => _layoutLocked = false),
                  onTap: () => ScaffoldMessenger.of(context)
                    ..hideCurrentSnackBar()
                    ..showSnackBar(
                      const SnackBar(
                        content: Text('Hold the screen to unlock.'),
                      ),
                    ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  ValueChanged<int> _onClockPageChanged(List<ClockFace> faces) => (index) {
    // A page reported while a rotation is being absorbed is the viewport
    // changing shape, not the user choosing a face.
    if (_restoringPages) return;
    setState(() => _clockPage = index);
    ref
        .read(settingsProvider.notifier)
        .update((s) => s.copyWith(activeFaceId: faces[index].id));
  };
}

/// The clock faces, paging along whichever axis the panes are not using.
class _ClockPane extends StatelessWidget {
  const _ClockPane({
    required this.faces,
    required this.controller,
    required this.snapshot,
    required this.options,
    required this.axis,
    required this.currentPage,
    required this.onPageChanged,
  });

  final List<ClockFace> faces;
  final PageController controller;
  final ClockSnapshot snapshot;
  final FaceRenderOptions options;
  final Axis axis;
  final int currentPage;
  final ValueChanged<int> onPageChanged;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(
          child: PageView.builder(
            controller: controller,
            scrollDirection: axis,
            itemCount: faces.length,
            onPageChanged: onPageChanged,
            itemBuilder: (context, index) => FaceView(
              key: ValueKey(faces[index].id),
              face: faces[index],
              snapshot: snapshot,
              options: options,
              // Adjacent faces can be visible during a swipe. Only the
              // selected page drives frame animations and time transitions.
              animate: index == currentPage,
            ),
          ),
        ),
        // Down the leading edge when the faces stack, along the bottom when
        // they sit side by side — the dots run the way the pages do. Leading
        // rather than trailing so that in the two-pane arrangement they hug
        // the outside of the display instead of crowding the split.
        Positioned(
          left: 0,
          top: axis == Axis.vertical ? 0 : null,
          right: axis == Axis.vertical ? null : 0,
          bottom: 0,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: PageDots(
              count: faces.length,
              active: currentPage,
              axis: axis,
            ),
          ),
        ),
      ],
    );
  }
}
