import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/now_playing.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/glass_surface.dart';
import '../../render/face_painter.dart';
import 'album_palette.dart';
import 'playhead.dart';

/// The media surface for a clock that has the display to itself.
///
/// With the widget pane closed there is no Now Playing tile, and a nightstand
/// that gives no sign of what it is playing is a worse nightstand than one that
/// does. So while a session is alive a badge sits at the top of the face —
/// cover art and a four-bar meter, nothing else — and a tap opens it into a
/// transport: the cover as a disc, the track's position drawn as a ring around
/// it, and the controls worth reaching for half asleep.
///
/// The transport takes its colour from the cover it is showing. A dark panel
/// behind a circular photograph reads as a hole cut in the screen; sharing the
/// picture's hue is what makes the two look like one object. See [AlbumPalette].
///
/// Everything here is sized against how long it will be on screen. The badge is
/// the only part held for hours, so it is small, it rides the burn-in offset
/// with the face, and its meter only moves where a face animation would. The
/// transport closes itself after [_idleTimeout] without input, which stops both
/// the bright surface and the ticker behind its ring rather than leaving them
/// to whoever remembers to dismiss it.
class NowPlayingOverlay extends ConsumerStatefulWidget {
  const NowPlayingOverlay({
    super.key,
    required this.options,
    required this.tint,
    required this.topInset,
  });

  final FaceRenderOptions options;

  /// Accent for the badge — the face's own, so the one part of this that is
  /// held on screen for hours reads as belonging to the design it sits on. The
  /// transport uses the cover's colour instead.
  final Color tint;

  /// How far below the safe area to sit.
  ///
  /// Grows while the ambient control bar is out, because that bar puts the face
  /// name in exactly this spot.
  final double topInset;

  @override
  ConsumerState<NowPlayingOverlay> createState() => _NowPlayingOverlayState();
}

class _NowPlayingOverlayState extends ConsumerState<NowPlayingOverlay> {
  /// Long enough to read the title and reach for a control, short enough that
  /// a transport opened by a sleeve does not stay lit all night.
  static const Duration _idleTimeout = Duration(seconds: 6);

  bool _expanded = false;
  Timer? _idle;

  AlbumPalette _palette = AlbumPalette.neutral;

  /// Which artwork [_palette] was read from, so the decode happens once per
  /// cover rather than once per playback tick.
  ///
  /// Keyed on the byte length for the same reason [NowPlaying] compares
  /// artwork that way: a session re-sends the same cover as a fresh list on
  /// every update, and comparing hundreds of kilobytes to discover they match
  /// costs more than the work it would save.
  int? _paletteFor;

  void _syncPalette(Uint8List? art) {
    final key = art?.length;
    if (key == _paletteFor) return;
    _paletteFor = key;
    AlbumPalette.of(art).then((palette) {
      if (mounted && _paletteFor == key) setState(() => _palette = palette);
    });
  }

  void _open() {
    setState(() => _expanded = true);
    _keepAlive();
  }

  void _collapse() {
    _idle?.cancel();
    _idle = null;
    if (_expanded) setState(() => _expanded = false);
  }

  /// Restarts the dismissal countdown.
  ///
  /// Called from a [Listener] over the whole transport, so a scroll, a miss, or
  /// a press on any control all count as someone still being there — not only
  /// the taps that did something.
  void _keepAlive() {
    _idle?.cancel();
    _idle = Timer(_idleTimeout, () {
      if (mounted) setState(() => _expanded = false);
    });
  }

  void _act(Future<void> Function() control) {
    _keepAlive();
    control();
  }

  @override
  void dispose() {
    _idle?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final track = ref.watch(nowPlayingProvider).valueOrNull;

    if (track == null || !track.hasTrack) {
      // The session ended, possibly under an open transport. There is nothing
      // left to time out and nothing to draw; the fields are reset directly
      // rather than through setState because this build is already producing
      // the empty tree a setState would have asked for.
      _idle?.cancel();
      _idle = null;
      _expanded = false;
      return const SizedBox.shrink();
    }

    _syncPalette(track.artwork);

    final options = widget.options;
    final tint = options.transform(widget.tint);
    final muted = options.transform(Tokens.inkSecondary);

    // Motion is the one thing on an ambient display that costs current
    // continuously rather than once, so the meter runs under the same gates a
    // face's own animations do: plugged in, and effects that allow it. Denied,
    // the bars still stand at staggered heights — a meter holding still, which
    // is honest, rather than no indicator at all.
    final animate =
        track.isPlaying &&
        !options.animationsPaused &&
        options.effects.allowsAnimation;

    final cover = (MediaQuery.sizeOf(context).shortestSide * 0.34).clamp(
      96.0,
      170.0,
    );

    return Stack(
      children: [
        // Dims the face behind the transport so the panel is the thing being
        // looked at. Tinted rather than plain black, and painted from the same
        // palette, so the whole screen leans towards the cover's colour for as
        // long as it is open. Tapping it puts the transport away.
        Positioned.fill(
          child: IgnorePointer(
            ignoring: !_expanded,
            child: AnimatedOpacity(
              opacity: _expanded ? 1 : 0,
              duration: Tokens.motionBase,
              curve: Tokens.motionCurve,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _collapse,
                child: ColoredBox(
                  color: options
                      .transform(_palette.base)
                      .withValues(alpha: 0.72),
                ),
              ),
            ),
          ),
        ),

        SafeArea(
          child: AnimatedPadding(
            duration: Tokens.motionBase,
            curve: Tokens.motionCurve,
            padding: EdgeInsets.only(top: widget.topInset),
            child: Align(
              alignment: Alignment.topCenter,
              child: AnimatedSwitcher(
                duration: Tokens.motionBase,
                switchInCurve: Tokens.motionCurve,
                // Grown from the top edge, which is where the badge the user
                // just touched was, so the transport reads as that badge
                // opening rather than as a card arriving from nowhere.
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: ScaleTransition(
                    alignment: Alignment.topCenter,
                    scale: Tween<double>(
                      begin: 0.92,
                      end: 1.0,
                    ).animate(animation),
                    child: child,
                  ),
                ),
                child: _expanded
                    ? Listener(
                        key: const ValueKey('transport'),
                        onPointerDown: (_) => _keepAlive(),
                        child: _Transport(
                          track: track,
                          options: options,
                          palette: _palette,
                          cover: cover,
                          onCollapse: _collapse,
                          onAct: _act,
                        ),
                      )
                    : _Badge(
                        key: const ValueKey('badge'),
                        track: track,
                        options: options,
                        tint: tint,
                        muted: muted,
                        animate: animate,
                        onTap: _open,
                      ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The resting state: cover art and a meter, in a pill the width of a thumb.
class _Badge extends StatelessWidget {
  const _Badge({
    super.key,
    required this.track,
    required this.options,
    required this.tint,
    required this.muted,
    required this.animate,
    required this.onTap,
  });

  final NowPlaying track;
  final FaceRenderOptions options;
  final Color tint;
  final Color muted;
  final bool animate;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GlassSurface(
      borderRadius: BorderRadius.circular(999),
      tint: tint,
      padding: const EdgeInsets.fromLTRB(5, 5, 14, 5),
      onTap: onTap,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _Artwork(
            bytes: track.artwork,
            size: 28,
            options: options,
            tint: tint,
            muted: muted,
          ),
          const SizedBox(width: 9),
          SizedBox(
            width: 15,
            height: 13,
            child: PlayingMeter(
              color: tint,
              animate: animate,
              playing: track.isPlaying,
            ),
          ),
        ],
      ),
    );
  }
}

/// The opened state: the cover as a disc with the playhead ringed around it,
/// and the transport under it.
class _Transport extends StatelessWidget {
  const _Transport({
    required this.track,
    required this.options,
    required this.palette,
    required this.cover,
    required this.onCollapse,
    required this.onAct,
  });

  final NowPlaying track;
  final FaceRenderOptions options;
  final AlbumPalette palette;
  final double cover;
  final VoidCallback onCollapse;
  final void Function(Future<void> Function()) onAct;

  /// Clear air between the artwork and the ring around it.
  ///
  /// The ring used to be drawn onto the rim of the cover, which read as a
  /// scratch across the picture. Standing it off makes it a dial that belongs
  /// to the art rather than damage to it.
  static const double _ringGap = 7;

  /// How much wider than the ring the card is drawn.
  ///
  /// Tuned against the height the rest of the content needs, so the panel comes
  /// out very close to square whatever size the cover ends up.
  static const double _boxiness = 150;

  /// Generous, because a nearly square panel with tight corners reads as a
  /// dialog rather than as part of this screen.
  static const double _corner = 34;

  @override
  Widget build(BuildContext context) {
    final stroke = math.max(3.5, cover * 0.028);
    final ringBox = cover + (_ringGap + stroke) * 2;

    final ink = options.transform(const Color(0xFFF4F6FA));
    final muted = options.transform(const Color(0xFFAAB2C0));
    final accent = options.transform(palette.accent);
    final surface = options.transform(palette.base);

    // Squared off deliberately.
    //
    // Stacked straight down — button, ring, two lines, transport — the panel
    // came out half as wide as it was tall, which reads as a strip rather than
    // as a card. Widening it past the ring and lifting the close button out of
    // the flow brings the two dimensions together, so the whole thing sits on
    // the face as one block.
    final width = ringBox + _boxiness;

    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: width, minWidth: width),
      child: GlassSurface(
        borderRadius: BorderRadius.circular(_corner),
        // The cover's own colour, not the face's. See the class comment.
        // [AlbumPalette] has already settled on a surface, so it is used as-is
        // rather than blended into the app's — blending one dark colour into
        // another barely moves it.
        baseColor: surface,
        tint: accent,
        elevated: true,
        // A clock face showing through the middle of the transport made both
        // unreadable. This is the one media surface that sits directly on a
        // face rather than in a pane of its own.
        opaque: true,
        padding: const EdgeInsets.all(Tokens.spaceMd),
        child: Stack(
          children: [
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: ringBox,
                  height: ringBox,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      // Live streams and several podcast apps report no duration,
                      // and a ring pinned at twelve o'clock reads as a track that
                      // never started.
                      if (track.durationMs > 0)
                        Playhead(
                          track: track,
                          // The arc is drawn around the rim, so what decides
                          // whether a repaint moves anything is its length rather
                          // than the diameter.
                          resolution: () => ringBox * math.pi,
                          builder: (context, progress) => RepaintBoundary(
                            child: CustomPaint(
                              size: Size.square(ringBox),
                              painter: _RingPainter(
                                progress: progress,
                                color: ink,
                                trackColor: muted.withValues(alpha: 0.28),
                                stroke: stroke,
                              ),
                            ),
                          ),
                        ),

                      // Tapping the art puts it away too: the gesture that opened
                      // it read backwards, and the target a thumb finds first.
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: onCollapse,
                        child: _Artwork(
                          bytes: track.artwork,
                          size: cover,
                          options: options,
                          tint: accent,
                          muted: muted,
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: Tokens.spaceMd),
                Text(
                  track.title ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: Tokens.title
                      .copyWith(color: ink, fontSize: 19)
                      .weighted(FontWeight.w700),
                ),
                if ((track.artist ?? '').isNotEmpty) ...[
                  const SizedBox(height: 1),
                  Text(
                    track.artist!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: Tokens.body.copyWith(color: muted, fontSize: 14),
                  ),
                ],

                const SizedBox(height: Tokens.spaceMd),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _TransportButton(
                      icon: Icons.fast_rewind_rounded,
                      size: 30,
                      color: accent,
                      onTap: () => onAct(NowPlayingService.previous),
                    ),
                    _TransportButton(
                      icon: track.isPlaying
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                      size: 42,
                      color: accent,
                      onTap: () => onAct(NowPlayingService.playPause),
                    ),
                    _TransportButton(
                      icon: Icons.fast_forward_rounded,
                      size: 30,
                      color: accent,
                      onTap: () => onAct(NowPlayingService.next),
                    ),
                  ],
                ),
              ],
            ),

            // Out of the column and into the corner, so it costs the card no
            // height at all — the row it used to sit in was most of what made
            // the panel a strip.
            Positioned(
              top: 0,
              right: 0,
              child: _IconWell(
                icon: Icons.close_fullscreen_rounded,
                color: muted,
                onTap: onCollapse,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Cover art as a disc, or a placeholder when the player gave none.
class _Artwork extends StatelessWidget {
  const _Artwork({
    required this.bytes,
    required this.size,
    required this.options,
    required this.tint,
    required this.muted,
  });

  final Uint8List? bytes;
  final double size;
  final FaceRenderOptions options;
  final Color tint;
  final Color muted;

  @override
  Widget build(BuildContext context) {
    final art = bytes;

    if (art == null) {
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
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

    return ClipOval(
      // Album art is the one thing on this screen whose colours the app did not
      // choose, so it gets the same luminance and night-tint treatment as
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
          // 512px cover at full resolution for a badge a tenth that size.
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

/// The playhead, drawn as a ring standing off the edge of the cover.
class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.progress,
    required this.color,
    required this.trackColor,
    required this.stroke,
  }) : super(repaint: progress);

  final ValueListenable<double> progress;
  final Color color;
  final Color trackColor;
  final double stroke;

  @override
  void paint(Canvas canvas, Size size) {
    // Half a stroke in from the edge of the box, which is what puts the outside
    // of the ring exactly on the boundary the caller sized for it.
    final radius = (size.shortestSide - stroke) / 2;
    if (radius <= 0) return;
    final center = size.center(Offset.zero);

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..color = trackColor,
    );

    final swept = progress.value.clamp(0.0, 1.0) * 2 * math.pi;
    if (swept <= 0) return;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      // From twelve o'clock, the way every other dial on this screen reads.
      -math.pi / 2,
      swept,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.color != color ||
      old.trackColor != trackColor ||
      old.stroke != stroke;
}

/// Four bars that rise and fall while a track plays.
///
/// Playback state as motion rather than as a word: readable from across a room
/// at a size where a label would not be, and unmistakably "this is playing"
/// without saying so.
class PlayingMeter extends StatefulWidget {
  const PlayingMeter({
    super.key,
    required this.color,
    required this.animate,
    required this.playing,
  });

  final Color color;

  /// Whether the bars may actually move. Distinct from [playing]: the device
  /// gets a say here too, and a meter frozen mid-stagger still reads as one.
  final bool animate;

  final bool playing;

  @override
  State<PlayingMeter> createState() => _PlayingMeterState();
}

class _PlayingMeterState extends State<PlayingMeter>
    with SingleTickerProviderStateMixin {
  late final AnimationController _phase = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1300),
  );

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(PlayingMeter old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    if (widget.animate) {
      if (!_phase.isAnimating) _phase.repeat();
    } else if (_phase.isAnimating) {
      _phase.stop();
    }
  }

  @override
  void dispose() {
    _phase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      painter: _MeterPainter(
        phase: _phase,
        color: widget.color,
        flat: !widget.playing,
      ),
    ),
  );
}

class _MeterPainter extends CustomPainter {
  _MeterPainter({required this.phase, required this.color, required this.flat})
    : super(repaint: phase);

  final Animation<double> phase;
  final Color color;

  /// Paused: one level row, which reads as a meter that has stopped rather than
  /// as a meter caught at an arbitrary moment.
  final bool flat;

  static const int _bars = 4;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    // Bars and the gaps between them are the same width, which is what keeps
    // the group reading as one object at fifteen pixels across.
    final bar = size.width / (_bars * 2 - 1);
    final paint = Paint()..color = color;

    for (var i = 0; i < _bars; i++) {
      // Phase-shifted per bar, so the four never move as one block — and so a
      // frozen frame still shows a stagger rather than a solid slab.
      final swing =
          0.5 + 0.5 * math.sin((phase.value + i * 0.19) * 2 * math.pi);
      final height = math.max(
        bar,
        size.height * (flat ? 0.34 : 0.28 + 0.72 * swing),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(i * bar * 2, size.height - height, bar, height),
          Radius.circular(bar / 2),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_MeterPainter old) =>
      old.color != color || old.flat != flat;
}

/// A small round well for a secondary action, in the transport's own palette.
class _IconWell extends StatelessWidget {
  const _IconWell({
    required this.icon,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    behavior: HitTestBehavior.opaque,
    child: Container(
      width: 32,
      height: 32,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: const Color(0xFF000000).withValues(alpha: 0.28),
      ),
      child: Icon(icon, size: 15, color: color),
    ),
  );
}

class _TransportButton extends StatelessWidget {
  const _TransportButton({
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
  Widget build(BuildContext context) {
    // Padded well past the glyph: this is tapped at from across a nightstand,
    // in the dark, by someone who is not looking at it.
    final target = math.max(48.0, size + 16);
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: SizedBox(
        width: target,
        height: target,
        child: Icon(icon, size: size, color: color),
      ),
    );
  }
}
