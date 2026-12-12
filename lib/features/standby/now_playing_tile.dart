import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/now_playing.dart';
import '../../core/theme/tokens.dart';
import '../../render/face_painter.dart';
import 'playhead.dart';

/// Cover art and controls for whatever the device is playing.
///
/// The art is shown as a real image inside the tile rather than washed across
/// the background of the face. A full-bleed cover would be a bright, nearly
/// static image held for hours — precisely what the burn-in defenses and the
/// OLED strategy exist to avoid. Inside a tile it is small, bounded, and
/// changes with the track.
///
/// Sourced from Android's media session, so it follows whatever is actually
/// making sound — Spotify, YouTube Music, a podcast — rather than integrating
/// with any one service.
class NowPlayingTile extends ConsumerStatefulWidget {
  const NowPlayingTile({super.key, required this.options, required this.tint});

  final FaceRenderOptions options;
  final Color tint;

  @override
  ConsumerState<NowPlayingTile> createState() => _NowPlayingTileState();
}

class _NowPlayingTileState extends ConsumerState<NowPlayingTile> {
  /// A seek the user has made that the player has not confirmed yet.
  ///
  /// Sessions acknowledge a seek on their own schedule — a second is not
  /// unusual — and until they do they keep reporting the old playhead. Without
  /// this the bar springs back to where it was the instant the finger lifts,
  /// which reads as the gesture having failed.
  NowPlaying? _optimistic;

  /// Reconciles the platform's view of the track with a pending local seek.
  NowPlaying _resolve(NowPlaying track) {
    final pending = _optimistic;
    if (pending == null) return track;

    // A different track means the seek is irrelevant: drop it rather than
    // holding a stale position over something else.
    if (pending.title != track.title || pending.album != track.album) {
      _optimistic = null;
      return track;
    }

    final now = DateTime.now();
    final expected = pending.positionAt(now);
    final reported = track.positionAt(now);

    // Landed. Two seconds of tolerance covers players that round the seek to
    // a frame or key-frame boundary rather than honouring it exactly.
    if ((expected - reported).abs() < 2000) {
      _optimistic = null;
      return track;
    }

    // Give up after a few seconds even if it never lands, so a player that
    // ignored the seek outright does not leave the bar permanently wrong.
    if (pending.anchoredAt != null &&
        now.difference(pending.anchoredAt!).inSeconds >= 5) {
      _optimistic = null;
      return track;
    }

    // Keep the pending playhead, but take everything else from the platform:
    // play/pause and the artwork are still authoritative during the wait.
    return NowPlaying(
      title: track.title,
      artist: track.artist,
      album: track.album,
      artwork: track.artwork,
      isPlaying: track.isPlaying,
      durationMs: track.durationMs,
      positionMs: pending.positionMs,
      packageName: track.packageName,
      speed: track.speed,
      canSeek: track.canSeek,
      anchoredAt: pending.anchoredAt,
    );
  }

  void _seek(NowPlaying track, double fraction) {
    if (track.durationMs <= 0) return;
    final target = (track.durationMs * fraction.clamp(0.0, 1.0)).round();
    setState(() => _optimistic = track.seekedTo(target));
    NowPlayingService.seek(target);
  }

  @override
  Widget build(BuildContext context) {
    final raw = ref.watch(nowPlayingProvider).valueOrNull;
    final ink = widget.options.transform(Tokens.inkPrimary);
    final muted = widget.options.transform(Tokens.inkSecondary);
    final tint = widget.tint;

    return Padding(
      padding: const EdgeInsets.all(Tokens.spaceSm),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final unit = constraints.biggest.shortestSide;

          if (raw == null || !raw.hasTrack) {
            return _Idle(unit: unit, tint: tint, muted: muted);
          }
          final track = _resolve(raw);

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  // A filled dot while playing, hollow when paused — the same
                  // state the label says, readable at a glance from across a
                  // room where 9pt letterforms are not.
                  _PlayingDot(playing: track.isPlaying, tint: tint),
                  SizedBox(width: unit * 0.028),
                  Text(
                    track.isPlaying ? 'NOW PLAYING' : 'PAUSED',
                    style: Tokens.overline.copyWith(
                      color: tint.withValues(alpha: 0.9),
                      letterSpacing: 2.4,
                    ),
                  ),
                ],
              ),
              SizedBox(height: unit * 0.05),
              Expanded(
                child: Row(
                  children: [
                    _Cover(
                      bytes: track.artwork,
                      size: unit * 0.40,
                      tint: tint,
                      muted: muted,
                      options: widget.options,
                    ),
                    SizedBox(width: unit * 0.06),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            track.title ?? '',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: Tokens.title.copyWith(
                              color: ink,
                              fontSize: math.max(13, unit * 0.085),
                              height: 1.2,
                            ),
                          ),
                          if ((track.artist ?? '').isNotEmpty) ...[
                            SizedBox(height: unit * 0.02),
                            Text(
                              track.artist!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Tokens.body.copyWith(
                                color: muted,
                                fontSize: math.max(11, unit * 0.062),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              // Only when the player reports a duration. Live streams and many
              // podcast apps report zero, and a bar pinned at the left reads as
              // a track that never started.
              if (track.durationMs > 0) ...[
                SizedBox(height: unit * 0.04),
                MediaScrubber(
                  track: track,
                  unit: unit,
                  tint: tint,
                  muted: muted,
                  onSeek: (fraction) => _seek(track, fraction),
                ),
              ],

              SizedBox(height: unit * 0.03),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _Control(
                    icon: Icons.skip_previous_rounded,
                    size: unit * 0.10,
                    color: muted,
                    onTap: NowPlayingService.previous,
                  ),
                  _Control(
                    icon: track.isPlaying
                        ? Icons.pause_rounded
                        : Icons.play_arrow_rounded,
                    size: unit * 0.14,
                    color: tint,
                    onTap: NowPlayingService.playPause,
                  ),
                  _Control(
                    icon: Icons.skip_next_rounded,
                    size: unit * 0.10,
                    color: muted,
                    onTap: NowPlayingService.next,
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

/// The progress bar: live, draggable, and with the two timecodes under it.
///
/// Split out as its own widget because it is the only part of the tile that
/// moves. Everything above it — the art, the title, the transport row — is
/// static for the length of a track, and rebuilding all of it to advance a bar
/// by a pixel would be the expensive way to do this.
class MediaScrubber extends StatefulWidget {
  const MediaScrubber({
    super.key,
    required this.track,
    required this.unit,
    required this.tint,
    required this.muted,
    required this.onSeek,
  });

  final NowPlaying track;
  final double unit;
  final Color tint;
  final Color muted;
  final ValueChanged<double> onSeek;

  @override
  State<MediaScrubber> createState() => _MediaScrubberState();
}

class _MediaScrubberState extends State<MediaScrubber> {
  /// Where the finger is while scrubbing, or null when it is not.
  ///
  /// Handed to [Playhead] as the pinned position, which both stops it
  /// extrapolating and puts the bar exactly under the finger.
  double? _scrub;

  /// Bar width from the last layout, used to decide when a repaint would
  /// actually change a pixel. Read through a callback rather than passed by
  /// value because it is only known after layout.
  double _barWidth = 200;

  void _onScrub(double fraction) =>
      setState(() => _scrub = fraction.clamp(0.0, 1.0));

  void _endScrub() {
    final target = _scrub;
    if (target == null) return;
    setState(() => _scrub = null);
    widget.onSeek(target);
  }

  @override
  Widget build(BuildContext context) {
    return Playhead(
      track: widget.track,
      pinned: _scrub,
      resolution: () => _barWidth,
      builder: _buildBar,
    );
  }

  Widget _buildBar(BuildContext context, ValueListenable<double> progress) {
    final seekable = widget.track.canSeek && widget.track.durationMs > 0;
    final unit = widget.unit;
    final barHeight = math.max(3.0, unit * 0.016);
    // A touch target the size of the bar itself would be three pixels tall.
    // The padding is what makes this usable on a device being tapped at from
    // across a nightstand, and it is why the gesture detector wraps the
    // padded box rather than the bar.
    final touchPadding = math.max(8.0, unit * 0.045);

    Widget bar = LayoutBuilder(
      builder: (context, constraints) {
        _barWidth = math.max(1.0, constraints.maxWidth);
        return SizedBox(
          height: barHeight + touchPadding * 2,
          child: Center(
            child: SizedBox(
              height: math.max(
                barHeight,
                _scrub != null ? barHeight * 2 : barHeight,
              ),
              child: RepaintBoundary(
                child: CustomPaint(
                  size: Size(_barWidth, barHeight),
                  painter: _ScrubberPainter(
                    progress: progress,
                    color: widget.tint,
                    trackColor: widget.muted.withValues(alpha: 0.20),
                    height: barHeight,
                    // The handle only appears while scrubbing. At rest this is
                    // an ambient display, and a permanent dot on the bar is a
                    // bright static pixel held for hours.
                    showHandle: _scrub != null,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );

    if (seekable) {
      bar = GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (details) => _onScrub(details.localPosition.dx / _barWidth),
        onTapUp: (_) => _endScrub(),
        onTapCancel: _endScrub,
        onHorizontalDragStart: (details) =>
            _onScrub(details.localPosition.dx / _barWidth),
        onHorizontalDragUpdate: (details) =>
            _onScrub(details.localPosition.dx / _barWidth),
        onHorizontalDragEnd: (_) => _endScrub(),
        onHorizontalDragCancel: _endScrub,
        child: bar,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        bar,
        _Timecodes(
          progress: progress,
          durationMs: widget.track.durationMs,
          color: widget.muted,
          highlight: _scrub != null ? widget.tint : null,
          fontSize: math.max(9, unit * 0.048),
        ),
      ],
    );
  }
}

/// Elapsed on the left, remaining on the right — the way every player shows it.
///
/// Driven by the same notifier as the bar, so the numbers move with it without
/// a rebuild of anything around them.
class _Timecodes extends StatelessWidget {
  const _Timecodes({
    required this.progress,
    required this.durationMs,
    required this.color,
    required this.fontSize,
    this.highlight,
  });

  final ValueListenable<double> progress;
  final int durationMs;
  final Color color;
  final Color? highlight;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<double>(
      valueListenable: progress,
      builder: (context, value, _) {
        final elapsed = (durationMs * value).round();
        final style = Tokens.mono.copyWith(
          fontSize: fontSize,
          color: highlight ?? color,
          height: 1.0,
        );
        return Padding(
          padding: EdgeInsets.only(top: fontSize * 0.25),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(formatDuration(elapsed), style: style),
              Text(
                '-${formatDuration(durationMs - elapsed)}',
                style: style.copyWith(color: color),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// `m:ss`, or `h:mm:ss` once a track is over an hour — a two-hour podcast
/// showing `126:43` is technically correct and useless.
String formatDuration(int milliseconds) {
  final total = (milliseconds / 1000).floor().clamp(0, 359999);
  final hours = total ~/ 3600;
  final minutes = (total % 3600) ~/ 60;
  final seconds = total % 60;
  final ss = seconds.toString().padLeft(2, '0');
  if (hours > 0) return '$hours:${minutes.toString().padLeft(2, '0')}:$ss';
  return '$minutes:$ss';
}

class _ScrubberPainter extends CustomPainter {
  _ScrubberPainter({
    required this.progress,
    required this.color,
    required this.trackColor,
    required this.height,
    required this.showHandle,
  }) : super(repaint: progress);

  final ValueListenable<double> progress;
  final Color color;
  final Color trackColor;
  final double height;
  final bool showHandle;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0) return;
    final radius = Radius.circular(height);
    final centerY = size.height / 2;
    final top = centerY - height / 2;

    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0, top, size.width, height),
        radius,
      ),
      Paint()..color = trackColor,
    );

    final value = progress.value.clamp(0.0, 1.0);
    final filled = size.width * value;
    if (filled > 0) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(0, top, math.max(filled, height), height),
          radius,
        ),
        Paint()..color = color,
      );
    }

    if (showHandle) {
      canvas.drawCircle(
        Offset(filled.clamp(height, size.width - height), centerY),
        height * 1.6,
        Paint()..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(_ScrubberPainter old) =>
      old.color != color ||
      old.trackColor != trackColor ||
      old.height != height ||
      old.showHandle != showHandle;
}

/// Playback state as a shape rather than a word.
class _PlayingDot extends StatelessWidget {
  const _PlayingDot({required this.playing, required this.tint});

  final bool playing;
  final Color tint;

  @override
  Widget build(BuildContext context) => Container(
    width: 6,
    height: 6,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: playing ? tint : null,
      border: playing
          ? null
          : Border.all(color: tint.withValues(alpha: 0.65), width: 1.2),
    ),
  );
}

/// Cover art, or a placeholder when the player gave none.
class _Cover extends StatelessWidget {
  const _Cover({
    required this.bytes,
    required this.size,
    required this.tint,
    required this.muted,
    required this.options,
  });

  final Uint8List? bytes;
  final double size;
  final Color tint;
  final Color muted;
  final FaceRenderOptions options;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(size * 0.14);
    final art = bytes;

    if (art == null) {
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          borderRadius: radius,
          color: muted.withValues(alpha: 0.10),
          border: Border.all(color: muted.withValues(alpha: 0.18)),
        ),
        child: Icon(
          Icons.music_note_rounded,
          size: size * 0.4,
          color: tint.withValues(alpha: 0.7),
        ),
      );
    }

    return ClipRRect(
      borderRadius: radius,
      // Album art is the one thing on this screen whose colours the app did
      // not choose, so it gets the same luminance and night-tint treatment as
      // everything else. Without this a bright cover blazes out of a dimmed,
      // amber-tinted display at three in the morning.
      child: ColorFiltered(
        colorFilter: ColorFilter.mode(
          options.transform(const Color(0xFFFFFFFF)),
          BlendMode.modulate,
        ),
        child: Image.memory(
          art,
          width: size,
          height: size,
          fit: BoxFit.cover,
          // Already downscaled by the platform; this stops Flutter decoding a
          // 512px cover at full resolution for a tile a third that size.
          cacheWidth: (size * 2).round(),
          // Holds the previous frame while the next track's art decodes,
          // instead of flashing empty between songs.
          gaplessPlayback: true,
          errorBuilder: (_, _, _) => ColoredBox(
            color: muted.withValues(alpha: 0.10),
            child: Icon(
              Icons.music_note_rounded,
              color: tint,
              size: size * 0.4,
            ),
          ),
        ),
      ),
    );
  }
}

class _Control extends StatelessWidget {
  const _Control({
    required this.icon,
    required this.size,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final double size;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    behavior: HitTestBehavior.opaque,
    // Padded to a comfortable target however small the glyph is drawn: this
    // pane is looked at from across a room and tapped without looking.
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      child: Icon(icon, size: math.max(18, size), color: color),
    ),
  );
}

/// Shown when nothing is playing, or when notification access was never given.
///
/// Says the same thing either way on purpose: the tile is not the place to
/// explain a permission, and a nightstand at 3am is not the moment to ask for
/// one. The settings screen is where it is offered.
class _Idle extends StatelessWidget {
  const _Idle({required this.unit, required this.tint, required this.muted});

  final double unit;
  final Color tint;
  final Color muted;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      Icon(
        Icons.music_note_rounded,
        size: unit * 0.20,
        color: tint.withValues(alpha: 0.5),
      ),
      SizedBox(height: unit * 0.05),
      Text(
        'Nothing playing',
        style: Tokens.body.copyWith(
          color: muted,
          fontSize: math.max(12, unit * 0.07),
        ),
      ),
    ],
  );
}
