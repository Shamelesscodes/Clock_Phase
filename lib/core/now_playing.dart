import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// What is playing on the device right now.
///
/// Sourced from Android's media session, not from any one music app, so this
/// is whatever is actually making sound — Spotify, YouTube Music, a podcast
/// player. The app has no idea which, and does not need to.
@immutable
class NowPlaying {
  const NowPlaying({
    this.title,
    this.artist,
    this.album,
    this.artwork,
    this.isPlaying = false,
    this.durationMs = 0,
    this.positionMs = 0,
    this.packageName,
    this.speed = 0.0,
    this.canSeek = false,
    this.anchoredAt,
  });

  final String? title;
  final String? artist;
  final String? album;

  /// Cover art as encoded image bytes, already downscaled by the platform.
  final Uint8List? artwork;

  final bool isPlaying;
  final int durationMs;

  /// Where the playhead was at [anchoredAt] — not where it is now.
  ///
  /// Android reports the position as a reading plus the moment it was taken,
  /// because a session emits a state only when something *changes*. Treating
  /// it as the current position is what made the bar sit still for minutes and
  /// then jump the instant playback was paused.
  final int positionMs;

  /// The app that owns the session, e.g. `com.spotify.music`.
  final String? packageName;

  /// Playback rate at the anchor: 1.0 for normal playback, 0 when paused, and
  /// whatever a podcast app is set to otherwise.
  final double speed;

  /// Whether the session accepts a seek at all. Live streams and some casting
  /// targets do not, and a scrubber that silently does nothing is worse than
  /// one that is visibly absent.
  final bool canSeek;

  /// Local time [positionMs] was true at.
  ///
  /// Converted out of Android's monotonic clock on arrival: the platform sends
  /// its own `elapsedRealtime` alongside the anchor, and the difference between
  /// the two is applied to the local clock. Doing the conversion once, here,
  /// keeps every reader in one time base.
  final DateTime? anchoredAt;

  /// Whether there is enough here to show a tile at all.
  bool get hasTrack => (title ?? '').trim().isNotEmpty;

  /// Where the playhead is at [now], extrapolated from the anchor.
  ///
  /// Exact for the overwhelmingly common case of a track playing straight
  /// through, and self-correcting: any drift is wiped out by the next state
  /// the session emits.
  int positionAt(DateTime now) {
    final anchor = anchoredAt;
    if (anchor == null || speed <= 0) return positionMs;
    final elapsed = now.difference(anchor).inMilliseconds;
    if (elapsed <= 0) return positionMs;
    final projected = positionMs + (elapsed * speed).round();
    return durationMs > 0 ? projected.clamp(0, durationMs) : projected;
  }

  /// How far through the track at [now], 0–1, or null when the duration is
  /// unknown — live streams and some podcast apps report zero.
  double? progressAt(DateTime now) {
    if (durationMs <= 0) return null;
    return (positionAt(now) / durationMs).clamp(0.0, 1.0);
  }

  /// Progress at the anchor instant. Only meaningful for a paused track; live
  /// surfaces want [progressAt].
  double? get progress {
    if (durationMs <= 0) return null;
    return (positionMs / durationMs).clamp(0.0, 1.0);
  }

  static NowPlaying? fromMap(Map<Object?, Object?>? map) {
    if (map == null) return null;

    // Android's anchor is on `SystemClock.elapsedRealtime`, which Dart cannot
    // read. The platform sends its own reading of that clock in the same
    // message, so the age of the anchor is known and can be subtracted from
    // the local clock to place it on this side's timeline.
    final updatedAt = (map['positionUpdatedAtMs'] as num?)?.toInt();
    final platformNow = (map['elapsedRealtimeMs'] as num?)?.toInt();
    final ageMs = (updatedAt != null && platformNow != null)
        ? (platformNow - updatedAt).clamp(0, 24 * 60 * 60 * 1000)
        : 0;

    return NowPlaying(
      title: map['title'] as String?,
      artist: map['artist'] as String?,
      album: map['album'] as String?,
      artwork: map['art'] as Uint8List?,
      isPlaying: map['isPlaying'] as bool? ?? false,
      durationMs: (map['durationMs'] as num?)?.toInt() ?? 0,
      positionMs: (map['positionMs'] as num?)?.toInt() ?? 0,
      packageName: map['package'] as String?,
      speed: (map['speed'] as num?)?.toDouble() ?? 0.0,
      canSeek: map['canSeek'] as bool? ?? false,
      anchoredAt: DateTime.now().subtract(Duration(milliseconds: ageMs)),
    );
  }

  /// The same track with the playhead moved, used to hold a scrub in place
  /// until the player confirms it.
  ///
  /// Without this the bar snaps back to the old position for however long the
  /// session takes to acknowledge the seek — up to a second on some players,
  /// which reads as the gesture having failed.
  NowPlaying seekedTo(int positionMs) => NowPlaying(
    title: title,
    artist: artist,
    album: album,
    artwork: artwork,
    isPlaying: isPlaying,
    durationMs: durationMs,
    positionMs: durationMs > 0 ? positionMs.clamp(0, durationMs) : positionMs,
    packageName: packageName,
    speed: speed,
    canSeek: canSeek,
    anchoredAt: DateTime.now(),
  );

  /// Compared without the artwork bytes, and without [anchoredAt].
  ///
  /// Two updates for the same track carry two distinct byte lists, so
  /// comparing them would report a change on every playback tick and repaint
  /// the tile — and comparing multi-hundred-kilobyte lists to discover that is
  /// expensive in itself. The track identity is what actually decides whether
  /// the art needs redrawing.
  ///
  /// [anchoredAt] is excluded for the same reason and is safe to exclude: two
  /// states with the same position *and* the same speed describe the same
  /// playhead, because extrapolating either one forward gives the same answer.
  /// A track genuinely moving reports a different [positionMs]; a paused one
  /// has a speed of zero and does not move at all.
  @override
  bool operator ==(Object other) =>
      other is NowPlaying &&
      other.title == title &&
      other.artist == artist &&
      other.album == album &&
      other.isPlaying == isPlaying &&
      other.durationMs == durationMs &&
      other.positionMs == positionMs &&
      other.speed == speed &&
      other.canSeek == canSeek &&
      other.packageName == packageName &&
      (other.artwork?.length ?? 0) == (artwork?.length ?? 0);

  @override
  int get hashCode => Object.hash(
    title,
    artist,
    album,
    isPlaying,
    durationMs,
    positionMs,
    speed,
    canSeek,
    packageName,
    artwork?.length,
  );
}

/// The platform side of the now-playing tile.
///
/// Reads Android's active media session, which requires notification access —
/// the permission that gates `MediaSessionManager`. The app never reads a
/// notification; the declared listener service exists only because that is
/// what the permission is granted against.
abstract final class NowPlayingService {
  static const EventChannel _events = EventChannel(
    'org.openclock/media_events',
  );
  static const MethodChannel _channel = MethodChannel('org.openclock/display');

  static Stream<NowPlaying?>? _stream;

  /// Emits whenever the track, artwork, or playback state changes.
  ///
  /// Broadcast and cached, so the tile and anything else interested share one
  /// platform subscription rather than each opening their own session
  /// listener. Null means nothing is playing, or permission was never granted.
  static Stream<NowPlaying?> stream() =>
      _stream ??= _open().asBroadcastStream();

  /// Opens the platform stream, tolerating there not being one.
  ///
  /// On iOS, desktop, and under test there is no implementation behind the
  /// channel, and activating it throws rather than delivering an error through
  /// the stream. Unhandled, that surfaces as a platform exception during a
  /// perfectly ordinary build. Yielding null instead is the honest answer:
  /// nothing is playing, as far as this app can tell.
  static Stream<NowPlaying?> _open() async* {
    try {
      yield* _events.receiveBroadcastStream().map(
        (event) => NowPlaying.fromMap(event as Map<Object?, Object?>?),
      );
    } on Object {
      yield null;
    }
  }

  static Future<bool> hasPermission() async {
    try {
      return await _channel.invokeMethod<bool>('hasMediaPermission') ?? false;
    } on Object {
      return false;
    }
  }

  static Future<void> requestPermission() async {
    try {
      await _channel.invokeMethod<bool>('requestMediaPermission');
    } on Object {
      // Nothing to do; the tile keeps showing its "not connected" state.
    }
  }

  static Future<void> playPause() => _control('playPause');
  static Future<void> next() => _control('next');
  static Future<void> previous() => _control('previous');

  /// Moves the playhead. Silently ignored by sessions that do not support it,
  /// which is why the tile only offers a scrubber when `canSeek` is set.
  static Future<void> seek(int positionMs) =>
      _control('seek', {'positionMs': positionMs});

  static Future<void> _control(
    String action, [
    Map<String, Object?> arguments = const {},
  ]) async {
    try {
      await _channel.invokeMethod<bool>('mediaControl', {
        'action': action,
        ...arguments,
      });
    } on Object {
      // The session can vanish between the tap and the call.
    }
  }
}
