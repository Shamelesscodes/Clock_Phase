import 'package:flutter_test/flutter_test.dart';
import 'package:openclock/core/now_playing.dart';
import 'package:openclock/features/standby/now_playing_tile.dart';

/// The shape of a message from the platform side, so the parsing under test is
/// the same code path a real media session goes through.
Map<Object?, Object?> event({
  String title = 'Everything In Its Right Place',
  bool isPlaying = true,
  int durationMs = 251000,
  int positionMs = 96000,
  int positionUpdatedAtMs = 500000,
  int elapsedRealtimeMs = 500000,
  double speed = 1.0,
  bool canSeek = true,
}) => {
  'title': title,
  'artist': 'Radiohead',
  'album': 'Kid A',
  'isPlaying': isPlaying,
  'durationMs': durationMs,
  'positionMs': positionMs,
  'positionUpdatedAtMs': positionUpdatedAtMs,
  'elapsedRealtimeMs': elapsedRealtimeMs,
  'speed': speed,
  'canSeek': canSeek,
};

void main() {
  group('playhead extrapolation', () {
    test('a playing track advances between platform updates', () {
      final track = NowPlaying.fromMap(event())!;
      final anchor = track.anchoredAt!;

      // The bug this covers: Android emits a PlaybackState only when
      // something changes, so a track playing straight through reports the
      // same position for minutes. Read literally, the bar sat still until
      // the user hit pause — which emitted a state and made it jump.
      expect(track.positionAt(anchor), 96000);
      expect(track.positionAt(anchor.add(const Duration(seconds: 30))), 126000);
      expect(
        track.progressAt(anchor.add(const Duration(seconds: 30))),
        closeTo(126000 / 251000, 0.0001),
      );
    });

    test('a paused track does not', () {
      final track = NowPlaying.fromMap(event(isPlaying: false, speed: 0.0))!;
      final anchor = track.anchoredAt!;
      expect(track.positionAt(anchor.add(const Duration(minutes: 5))), 96000);
    });

    test('playback speed is honoured', () {
      final track = NowPlaying.fromMap(event(speed: 1.5))!;
      final anchor = track.anchoredAt!;
      expect(track.positionAt(anchor.add(const Duration(seconds: 10))), 111000);
    });

    test('it never runs past the end of the track', () {
      final track = NowPlaying.fromMap(event(positionMs: 250000))!;
      final anchor = track.anchoredAt!;
      expect(track.positionAt(anchor.add(const Duration(minutes: 1))), 251000);
      expect(track.progressAt(anchor.add(const Duration(minutes: 1))), 1.0);
    });

    test('an unknown duration has no progress at all', () {
      // Live streams and several podcast apps report zero, and a bar pinned
      // at the left reads as a track that never started.
      final track = NowPlaying.fromMap(event(durationMs: 0))!;
      expect(track.progressAt(DateTime.now()), isNull);
    });

    test('an anchor taken before the message was sent is accounted for', () {
      // The platform reads its clock after the session recorded the position,
      // so the anchor is already a little old when it arrives. Ignoring that
      // gap would put the playhead behind by however long it was.
      final fresh = NowPlaying.fromMap(
        event(positionUpdatedAtMs: 500000, elapsedRealtimeMs: 500000),
      )!;
      final stale = NowPlaying.fromMap(
        event(positionUpdatedAtMs: 495000, elapsedRealtimeMs: 500000),
      )!;

      final now = DateTime.now();
      expect(stale.positionAt(now) - fresh.positionAt(now), closeTo(5000, 200));
    });
  });

  group('equality', () {
    test('two readings of the same playhead are equal', () {
      // The tile holds decoded artwork; comparing unequal would re-decode a
      // cover on every platform tick. Two states with the same position and
      // speed describe the same playhead however far apart they arrived.
      final a = NowPlaying.fromMap(event())!;
      final b = NowPlaying.fromMap(
        event(positionUpdatedAtMs: 600000, elapsedRealtimeMs: 600000),
      )!;
      expect(a, b);
    });

    test('a moved playhead is not', () {
      expect(
        NowPlaying.fromMap(event())!,
        isNot(NowPlaying.fromMap(event(positionMs: 120000))!),
      );
    });

    test('pausing is not', () {
      expect(
        NowPlaying.fromMap(event())!,
        isNot(NowPlaying.fromMap(event(isPlaying: false, speed: 0))!),
      );
    });
  });

  test('a seek moves the playhead and re-anchors it', () {
    final track = NowPlaying.fromMap(event())!;
    final seeked = track.seekedTo(200000);

    expect(seeked.positionMs, 200000);
    expect(seeked.title, track.title);
    expect(seeked.speed, track.speed);
    // Clamped, so a scrub that ran off the end of the bar cannot ask a player
    // to seek past the end of the track.
    expect(track.seekedTo(999999).positionMs, 251000);
    expect(track.seekedTo(-5).positionMs, 0);
  });

  test('a null event means nothing is playing', () {
    expect(NowPlaying.fromMap(null), isNull);
  });

  group('timecodes', () {
    test('minutes and seconds under an hour', () {
      expect(formatDuration(0), '0:00');
      expect(formatDuration(9000), '0:09');
      expect(formatDuration(96000), '1:36');
      expect(formatDuration(251000), '4:11');
    });

    test('hours appear once a track is long enough to need them', () {
      // A two-hour podcast reading "126:43" is technically correct and
      // useless.
      expect(formatDuration(3600000), '1:00:00');
      expect(formatDuration(7603000), '2:06:43');
    });

    test('a negative remainder rounds to zero rather than going backwards', () {
      expect(formatDuration(-500), '0:00');
    });
  });
}
