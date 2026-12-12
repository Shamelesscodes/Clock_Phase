import 'dart:typed_data';
import 'dart:ui';

import '../domain/clock_element.dart' show ShapeFillRule;
import '../domain/path_data.dart';

/// Turns path data into [Path]s, and remembers them.
///
/// Everything is built once in the shape's unit box and cached there; placing
/// it on the canvas is a matrix transform per paint, which is cheap next to
/// parsing text and combining regions. The cache is kept per face path library,
/// so the same text never means two different outlines.
abstract final class ShapePaths {
  static final Expando<Map<String, Path?>> _byLibrary = Expando();

  /// Entries kept per library before starting over. A face has a few dozen
  /// distinct outlines at most; the code editor, which re-renders as it is
  /// typed, is what this bound is for.
  static const int maxCached = 512;

  static Map<String, Path?> _cacheFor(Map<String, String> library) {
    final cache = _byLibrary[library] ??= <String, Path?>{};
    if (cache.length > maxCached) cache.clear();
    return cache;
  }

  /// [source] as a path in its unit box, or null when it is empty or does not
  /// parse. A broken outline draws nothing rather than failing the face.
  static Path? unit(
    String source,
    Map<String, String> library, {
    ShapeFillRule fillRule = ShapeFillRule.nonZero,
  }) {
    if (source.trim().isEmpty) return null;
    final cache = _cacheFor(library);
    final key = '${fillRule.index}|$source';
    if (cache.containsKey(key)) return cache[key];
    Path? path;
    try {
      path = build(PathData.parse(source, library: library))
        ..fillType = fillRule == ShapeFillRule.evenOdd
            ? PathFillType.evenOdd
            : PathFillType.nonZero;
    } on PathDataException {
      path = null;
    }
    return cache[key] = path;
  }

  /// The region a shape may draw in: inside [clip] when there is one, and
  /// never inside [cut]. Null when the shape has neither, or when both fail to
  /// parse — an element whose region is broken is drawn unclipped rather than
  /// vanishing.
  static Path? region(
    String clip,
    String cut,
    Map<String, String> library,
  ) {
    if (clip.isEmpty && cut.isEmpty) return null;
    final cache = _cacheFor(library);
    final key = 'region|$clip|$cut';
    if (cache.containsKey(key)) return cache[key];

    final clipPath = unit(clip, library);
    final cutPath = unit(cut, library);
    Path? result;
    if (clipPath != null || cutPath != null) {
      // Wide of the box on every side, so a stroke or an outline that runs
      // past its box is not trimmed by a clip that never asked for it.
      final base =
          clipPath ?? (Path()..addRect(const Rect.fromLTRB(-1, -1, 2, 2)));
      result = cutPath == null
          ? base
          : Path.combine(PathOperation.difference, base, cutPath);
    }
    return cache[key] = result;
  }

  /// [unit] placed in [bounds].
  static Path fit(Path unit, Rect bounds) => unit.transform(
    Float64List.fromList([
      bounds.width, 0, 0, 0, //
      0, bounds.height, 0, 0,
      0, 0, 1, 0,
      bounds.left, bounds.top, 0, 1,
    ]),
  );

  static Path build(List<PathCommand> commands) {
    final path = Path();
    for (final command in commands) {
      switch (command) {
        case MoveTo(:final x, :final y):
          path.moveTo(x, y);
        case LineTo(:final x, :final y):
          path.lineTo(x, y);
        case QuadTo(:final x1, :final y1, :final x, :final y):
          path.quadraticBezierTo(x1, y1, x, y);
        case CubicTo(
          :final x1,
          :final y1,
          :final x2,
          :final y2,
          :final x,
          :final y,
        ):
          path.cubicTo(x1, y1, x2, y2, x, y);
        case ArcTo(
          :final rx,
          :final ry,
          :final rotation,
          :final largeArc,
          :final clockwise,
          :final x,
          :final y,
        ):
          path.arcToPoint(
            Offset(x, y),
            radius: Radius.elliptical(rx, ry),
            rotation: rotation,
            largeArc: largeArc,
            clockwise: clockwise,
          );
        case ClosePath():
          path.close();
      }
    }
    return path;
  }

  /// Nothing to release beyond the maps themselves, which go with their faces;
  /// this drops the shared one faces without a library use.
  static void evict() => _byLibrary[const <String, String>{}]?.clear();
}
