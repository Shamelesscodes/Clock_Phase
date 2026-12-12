import 'dart:async';

import 'package:flutter/widgets.dart';

/// How often a ticker wakes the UI.
enum TickResolution {
  /// One wake per minute, on the minute. The nightstand default.
  minute,

  /// One wake per second, on the second. Only for faces that actually show
  /// seconds or an analog second hand.
  second,
}

/// Battery-aware clock source.
///
/// The whole point of this class is what it *doesn't* do: it never runs an
/// [AnimationController] or a per-frame callback. It schedules a single
/// one-shot [Timer] that fires exactly on the next boundary, then reschedules.
/// With seconds hidden that is 60 wakes an hour instead of 216,000 frames —
/// which is the single biggest power difference between this app and a naive
/// clock that rebuilds every frame.
///
/// One-shot rescheduling (rather than [Timer.periodic]) also keeps the tick
/// pinned to the wall clock: periodic timers accumulate drift and eventually
/// update the display a visible fraction of a second late.
class ClockTicker extends ValueNotifier<DateTime> with WidgetsBindingObserver {
  ClockTicker({TickResolution resolution = TickResolution.minute})
    : _resolution = resolution,
      super(DateTime.now()) {
    WidgetsBinding.instance.addObserver(this);
    _schedule();
  }

  TickResolution _resolution;
  Timer? _timer;
  bool _paused = false;
  bool _disposed = false;

  TickResolution get resolution => _resolution;

  /// Switching resolution restarts the schedule immediately so the display
  /// does not wait out the remainder of a minute before showing seconds.
  set resolution(TickResolution next) {
    if (_resolution == next) return;
    _resolution = next;
    value = DateTime.now();
    _schedule();
  }

  /// Stops all wakeups. Called when the app leaves the foreground — an
  /// ambient screen that keeps ticking while backgrounded is pure waste.
  void pause() {
    if (_paused) return;
    _paused = true;
    _timer?.cancel();
    _timer = null;
  }

  void resume() {
    if (!_paused) return;
    _paused = false;
    // Catch up immediately: the displayed time is stale by however long we
    // were away, and the user is looking at it right now.
    value = DateTime.now();
    _schedule();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        resume();
      case AppLifecycleState.inactive:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
      case AppLifecycleState.hidden:
        pause();
    }
  }

  void _schedule() {
    _timer?.cancel();
    if (_paused || _disposed) return;

    final now = DateTime.now();
    final delay = _untilNextBoundary(now, _resolution);
    _timer = Timer(delay, _onTick);
  }

  void _onTick() {
    if (_disposed || _paused) return;
    value = DateTime.now();
    _schedule();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _timer = null;
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Time remaining until the next whole second or whole minute.
  ///
  /// A small guard floor prevents a zero-delay timer storm if we happen to be
  /// called exactly on a boundary.
  @visibleForTesting
  static Duration untilNextBoundary(DateTime now, TickResolution resolution) =>
      _untilNextBoundary(now, resolution);
}

Duration _untilNextBoundary(DateTime now, TickResolution resolution) {
  final ms = switch (resolution) {
    TickResolution.second => 1000 - now.millisecond,
    TickResolution.minute => 60000 - (now.second * 1000 + now.millisecond),
  };
  // Fire a hair after the boundary so DateTime.now() inside the callback has
  // definitely rolled over; landing 1ms early would render the previous minute.
  return Duration(milliseconds: ms <= 0 ? 1 : ms + 4);
}
