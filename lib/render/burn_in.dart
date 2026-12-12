import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';

/// Maps a continuous 0–1 protection strength onto concrete behaviour.
///
/// This replaced a four-value enum. Fixed presets meant the only way to soften
/// the movement was to drop a whole step and lose most of the protection with
/// it; a scalar lets the travel and the cadence be tuned together.
abstract final class BurnInStrength {
  /// Travel at full strength, in logical pixels.
  static const double maxShiftDp = 20.0;

  /// Cadence bounds. Stronger protection also moves more often, because a
  /// large shift that only happens twice an hour protects less than a small
  /// one that happens constantly.
  static const Duration slowestInterval = Duration(minutes: 5);
  static const Duration fastestInterval = Duration(minutes: 1);

  static bool isOff(double strength) => strength <= 0.001;

  static double shiftDpFor(double strength) =>
      strength.clamp(0.0, 1.0) * maxShiftDp;

  static Duration intervalFor(double strength) {
    final t = strength.clamp(0.0, 1.0);
    final ms =
        slowestInterval.inMilliseconds +
        (fastestInterval.inMilliseconds - slowestInterval.inMilliseconds) * t;
    return Duration(milliseconds: ms.round());
  }

  /// Short human description of what the current setting does.
  static String describe(double strength) {
    if (isOff(strength)) return 'Off — no protection';
    final shift = shiftDpFor(strength).toStringAsFixed(0);
    final every = intervalFor(strength).inMinutes;
    final unit = every == 1 ? 'minute' : '$every minutes';
    return '±$shift dp every $unit';
  }

  static String label(double strength) {
    if (isOff(strength)) return 'Off';
    if (strength < 0.34) return 'Gentle';
    if (strength < 0.67) return 'Standard';
    return 'Strong';
  }
}

/// Which defense technique is applied.
enum BurnInMode {
  positionShift(
    'Position Shift',
    'Nudges the whole layout on a slow cycle so no pixel holds one color.',
  ),
  pixelDimming(
    'Pixel Grid Dimming',
    'Dims a rotating grid of physical pixels. At full strength, three out '
        'of every four pixels are black.',
  ),
  hybrid('Hybrid', 'Gentle micro-shifting combined with grid dimming.');

  const BurnInMode(this.title, this.description);

  final String title;
  final String description;

  bool get shiftsPosition =>
      this == BurnInMode.positionShift || this == BurnInMode.hybrid;
  bool get dimsPixels =>
      this == BurnInMode.pixelDimming || this == BurnInMode.hybrid;
}

/// The computed protection state for a given instant.
@immutable
class BurnInState {
  const BurnInState({
    this.offset = Offset.zero,
    this.gridPhase = 0,
    this.dimming = false,
    this.dimStrength = 0.0,
  });

  /// Spatial nudge in logical pixels.
  final Offset offset;

  /// Rotates through the four positions of the tile, one per minute, so
  /// each physical pixel spends equal time at every mask opacity.
  final int gridPhase;

  final bool dimming;

  /// How opaque the sub-pixel mask is, 0–1.
  final double dimStrength;

  @override
  bool operator ==(Object other) =>
      other is BurnInState &&
      other.offset == offset &&
      other.gridPhase == gridPhase &&
      other.dimming == dimming &&
      other.dimStrength == dimStrength;

  @override
  int get hashCode => Object.hash(offset, gridPhase, dimming, dimStrength);
}

/// Pure, testable burn-in math.
///
/// Everything here is a function of wall-clock time, so the ambient screen can
/// recompute it on its existing minute tick instead of owning a second timer.
abstract final class BurnInEngine {
  static const Duration gridPhaseInterval = Duration(seconds: 60);
  static const int gridPhaseCount = 4;

  /// Rotates the layout through the four corners of a small square. A cycle
  /// rather than random jitter, so movement is predictable and never
  /// distracting in peripheral vision.
  static BurnInState stateAt({
    required DateTime now,
    required double strength,
    required BurnInMode mode,
  }) {
    if (BurnInStrength.isOff(strength)) return const BurnInState();

    final millis = now.millisecondsSinceEpoch;
    final interval = BurnInStrength.intervalFor(strength);

    var offset = Offset.zero;
    if (mode.shiftsPosition) {
      // Hybrid halves the travel: the grid dimming is already doing most of
      // the protective work, so the movement only needs to be a hint.
      final base = BurnInStrength.shiftDpFor(strength);
      final shift = mode == BurnInMode.hybrid ? base * 0.5 : base;
      final step = (millis ~/ interval.inMilliseconds) % 4;
      offset = switch (step) {
        0 => Offset(shift, shift),
        1 => Offset(-shift, shift),
        2 => Offset(-shift, -shift),
        _ => Offset(shift, -shift),
      };
    }

    return BurnInState(
      offset: offset,
      gridPhase: (millis ~/ gridPhaseInterval.inMilliseconds) % gridPhaseCount,
      dimming: mode.dimsPixels,
      // The same dial that sets the travel also sets how much of the grid is
      // blanked, so one slider expresses one coherent idea.
      dimStrength: mode.dimsPixels ? strength.clamp(0.0, 1.0) : 0.0,
    );
  }

  /// When the next visible change happens, so the caller can schedule exactly
  /// one wakeup instead of polling.
  static Duration untilNextChange({
    required DateTime now,
    required double strength,
    required BurnInMode mode,
  }) {
    if (BurnInStrength.isOff(strength)) return const Duration(days: 365);

    final millis = now.millisecondsSinceEpoch;
    var soonest = const Duration(days: 365);

    if (mode.shiftsPosition) {
      final period = BurnInStrength.intervalFor(strength).inMilliseconds;
      soonest = Duration(milliseconds: period - (millis % period));
    }
    if (mode.dimsPixels) {
      final period = gridPhaseInterval.inMilliseconds;
      final untilPhase = Duration(milliseconds: period - (millis % period));
      if (untilPhase < soonest) soonest = untilPhase;
    }
    return soonest;
  }
}

/// Draws a rotating mask over three out of every four physical pixels.
///
/// The whole mask is a single `drawRect` with a repeating 2x2 image shader.
///
/// The obvious implementations are both unusable at real densities. One
/// `drawRect` per cell is hundreds of thousands of draw calls; batching them
/// into one `Path` is worse still, because a 1080x2400 display at 3x needs a
/// cell per *physical* pixel — about 1.3 million rects in a single path, which
/// takes long enough to build and replay that the clock visibly stutters.
///
/// A two-by-two tile repeated by the GPU uses four pixels of texture. The
/// phase changes the shader translation without rebuilding the tile.
class PixelDimmingPainter extends CustomPainter {
  const PixelDimmingPainter({
    required this.gridPhase,
    required this.devicePixelRatio,
    this.strength = 1.0,
  });

  final int gridPhase;

  /// Physical pixels per logical pixel.
  ///
  /// The mask must be built in *physical* pixels. Sizing a cell in logical
  /// pixels made each cell 2-3 device pixels wide, which is big enough to see:
  /// the screen picked up a visible screen-door texture and the whole image
  /// looked washed out, because clusters of pixels were being blanked instead
  /// of every other one.
  final double devicePixelRatio;

  /// Mask strength, 0–1. Two cells reach black at 0.5, and a third reaches
  /// black at 1.0.
  ///
  /// Baked into the tile's alpha rather than applied with a `saveLayer`, so
  /// partial strength costs exactly the same as full strength.
  final double strength;

  static ui.Image? _tile;
  static double _tileStrength = -1;

  /// One physical pixel, expressed in the logical units the canvas uses.
  double get cellSize =>
      1.0 /
      (devicePixelRatio.isFinite && devicePixelRatio > 0
          ? devicePixelRatio
          : 1.0);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || strength <= 0) return;

    final alpha = strength.clamp(0.0, 1.0);
    if (_tile == null || _tileStrength != alpha) {
      _tile?.dispose();
      _tile = _buildTile(alpha);
      _tileStrength = alpha;
    }

    final cell = cellSize;
    // Maps image space to canvas space: one texture pixel becomes one device
    // pixel. Translate along both axes over four phases so every physical
    // pixel takes a turn in each of the four cells.
    final matrix = Matrix4.identity()
      ..scaleByDouble(cell, cell, 1.0, 1.0)
      ..translateByDouble(
        (gridPhase % 2).toDouble(),
        ((gridPhase ~/ 2) % 2).toDouble(),
        0.0,
        1.0,
      );

    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ui.ImageShader(
          _tile!,
          TileMode.repeated,
          TileMode.repeated,
          matrix.storage,
          filterQuality: FilterQuality.none,
        ),
    );
  }

  /// The two-by-two mask tile. One cell stays transparent in every phase.
  static ui.Image _buildTile(double alpha) {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final paint = Paint()
      ..color = const Color(
        0xFF000000,
      ).withValues(alpha: (alpha * 2).clamp(0.0, 1.0))
      ..isAntiAlias = false;

    canvas.drawRect(const Rect.fromLTWH(0, 0, 1, 1), paint);
    canvas.drawRect(const Rect.fromLTWH(1, 1, 1, 1), paint);
    paint.color = const Color(0xFF000000).withValues(alpha: alpha);
    canvas.drawRect(const Rect.fromLTWH(0, 1, 1, 1), paint);

    final picture = recorder.endRecording();
    // Cache the tile synchronously so it is ready for the first paint.
    final image = picture.toImageSync(2, 2);
    picture.dispose();
    return image;
  }

  /// Frees the cached tile. Called when leaving ambient mode.
  static void evictCache() {
    _tile?.dispose();
    _tile = null;
    _tileStrength = -1;
  }

  @override
  bool shouldRepaint(PixelDimmingPainter oldDelegate) =>
      oldDelegate.gridPhase != gridPhase ||
      oldDelegate.devicePixelRatio != devicePixelRatio ||
      oldDelegate.strength != strength;
}
