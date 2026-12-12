import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../../core/now_playing.dart';

/// A live playhead, published as a listenable rather than as state.
///
/// Android emits a playback state only when something *changes*, so the
/// position in a [NowPlaying] is an anchor rather than a reading: turning it
/// into a bar that moves means extrapolating from it every frame. This owns
/// that ticker for anything that draws progress — the scrubber under the tile
/// and the ring around the popup's cover — so there is one copy of the rules
/// about when it may run and how often it may publish.
///
/// Nothing in the subtree rebuilds as the playhead moves. The value goes to a
/// [ValueNotifier] that a painter takes as its `repaint`, which turns a frame
/// of movement into a repaint of the bar and nothing else.
class Playhead extends StatefulWidget {
  const Playhead({
    super.key,
    required this.track,
    required this.builder,
    this.pinned,
    this.resolution,
  });

  final NowPlaying track;

  /// A position the caller is holding the playhead at — a scrub under a finger,
  /// or a seek the player has not acknowledged yet. Non-null stops the ticker,
  /// because there is nothing to extrapolate while someone else is driving.
  final double? pinned;

  /// How many pixels the consumer draws the playhead across, read at tick time
  /// rather than passed by value: a bar only learns its width during layout,
  /// which is a frame later than the build that hands this over.
  final double Function()? resolution;

  final Widget Function(BuildContext context, ValueListenable<double> progress)
  builder;

  @override
  State<Playhead> createState() => _PlayheadState();
}

class _PlayheadState extends State<Playhead>
    with SingleTickerProviderStateMixin {
  final ValueNotifier<double> _progress = ValueNotifier<double>(0);

  Ticker? _ticker;

  /// Assumed drawing width until the consumer reports one, and the width used
  /// by consumers that never do.
  static const double _defaultResolution = 240;

  @override
  void initState() {
    super.initState();
    _publish(force: true);
    _sync();
  }

  @override
  void didUpdateWidget(Playhead old) {
    super.didUpdateWidget(old);
    // A new anchor arrived — a seek elsewhere, a track change, a pause — or the
    // caller took the playhead over. Either way the extrapolation restarts from
    // what is in front of it rather than drifting on from the old one.
    _publish(force: true);
    _sync();
  }

  /// Runs only while something is actually moving.
  ///
  /// A paused track and a live stream both hold still, and the screens this
  /// appears on stay lit for hours: a ticker left running would keep the whole
  /// vsync pipeline awake to recompute a number that never changes.
  void _sync() {
    final moving =
        widget.pinned == null &&
        widget.track.speed > 0 &&
        widget.track.durationMs > 0;
    if (moving) {
      _ticker ??= createTicker((_) => _publish());
      if (!_ticker!.isActive) _ticker!.start();
    } else if (_ticker?.isActive ?? false) {
      _ticker!.stop();
    }
  }

  /// Recomputes the playhead and repaints — but only if a pixel would move.
  ///
  /// The ticker fires at the display rate; a four-minute track crossing a 200px
  /// bar moves one pixel every 1.2 seconds. Publishing every frame would mean
  /// sixty repaints for each visible change, so the notifier is only written
  /// when the difference is worth a frame.
  void _publish({bool force = false}) {
    final next =
        widget.pinned ?? widget.track.progressAt(DateTime.now()) ?? 0.0;
    final pixels = math.max(
      1.0,
      widget.resolution?.call() ?? _defaultResolution,
    );
    if (force || (next - _progress.value).abs() >= 1.0 / (pixels * 2)) {
      _progress.value = next.clamp(0.0, 1.0);
    }
  }

  @override
  void dispose() {
    _ticker?.dispose();
    _progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _progress);
}
