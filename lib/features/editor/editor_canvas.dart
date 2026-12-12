import 'package:flutter/material.dart';

import '../../core/theme/tokens.dart';
import '../../domain/clock_element.dart';
import '../../render/face_painter.dart';
import '../../render/face_view.dart';
import 'editor_controller.dart';

/// Direct-manipulation canvas.
///
/// Renders the face through the same painter the ambient screen uses — what
/// you drag here is literally what ships — with a selection frame and
/// alignment guides drawn on top in a separate layer.
class EditorCanvas extends StatefulWidget {
  const EditorCanvas({
    super.key,
    required this.controller,
    required this.options,
  });

  final EditorController controller;
  final FaceRenderOptions options;

  @override
  State<EditorCanvas> createState() => _EditorCanvasState();
}

class _EditorCanvasState extends State<EditorCanvas> {
  /// Distance, in normalized units, within which an element snaps to a guide.
  static const double _snapThreshold = 0.018;

  /// Guides offered: the two centre lines and the horizontal thirds.
  static const List<double> _guidesX = [0.5];
  static const List<double> _guidesY = [1 / 3, 0.5, 2 / 3];

  /// How close to a corner handle counts as grabbing it, in logical pixels.
  /// Generous, because a 4 px dot is not a finger-sized target.
  static const double _handleHitRadius = 26.0;

  bool _snappedX = false;
  bool _snappedY = false;
  Offset? _grabOffset;

  /// Non-null while a corner handle is being dragged.
  ClockElement? _resizeReference;
  double _resizeStartDistance = 0;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);

        return ListenableBuilder(
          listenable: widget.controller,
          builder: (context, _) {
            final controller = widget.controller;
            final selected = controller.selected;

            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (details) {
                final normalized = Offset(
                  details.localPosition.dx / size.width,
                  details.localPosition.dy / size.height,
                );
                controller.select(controller.hitTest(normalized, size));
              },
              onPanStart: (details) {
                final normalized = Offset(
                  details.localPosition.dx / size.width,
                  details.localPosition.dy / size.height,
                );

                // A corner handle wins over moving: the handles sit on the
                // element's own bounds, so without this the drag would always
                // be read as a move and resizing would be unreachable.
                final current = controller.selected;
                if (current != null && !current.locked) {
                  final box = hitBoxOf(current, size);
                  if (_nearCorner(details.localPosition, box)) {
                    _resizeReference = current;
                    _resizeStartDistance =
                        (details.localPosition - box.center).distance;
                    _grabOffset = null;
                    controller.beginGesture();
                    return;
                  }
                }

                final hit = controller.hitTest(normalized, size);
                if (hit == null) {
                  _grabOffset = null;
                  return;
                }
                controller.select(hit);

                // Preserve where inside the element the finger landed, so it
                // does not jump to have its centre under the touch point.
                final element = controller.selected!;
                _grabOffset = Offset(
                  normalized.dx - element.xRatio,
                  normalized.dy - element.yRatio,
                );
                controller.beginGesture();
              },
              onPanUpdate: (details) {
                final reference = _resizeReference;
                if (reference != null) {
                  final box = hitBoxOf(reference, size);
                  final distance =
                      (details.localPosition - box.center).distance;
                  if (_resizeStartDistance > 1) {
                    controller.scaleSelected(
                      distance / _resizeStartDistance,
                      reference,
                    );
                  }
                  return;
                }

                final grab = _grabOffset;
                if (grab == null) return;

                var x = details.localPosition.dx / size.width - grab.dx;
                var y = details.localPosition.dy / size.height - grab.dy;

                final snappedX = _nearestGuide(x, _guidesX);
                final snappedY = _nearestGuide(y, _guidesY);
                if (snappedX != null) x = snappedX;
                if (snappedY != null) y = snappedY;

                if (_snappedX != (snappedX != null) ||
                    _snappedY != (snappedY != null)) {
                  setState(() {
                    _snappedX = snappedX != null;
                    _snappedY = snappedY != null;
                  });
                }
                controller.moveSelectedTo(x, y);
              },
              onPanEnd: (_) {
                _grabOffset = null;
                _resizeReference = null;
                widget.controller.endGesture();
                if (_snappedX || _snappedY) {
                  setState(() {
                    _snappedX = false;
                    _snappedY = false;
                  });
                }
              },
              onPanCancel: () {
                _grabOffset = null;
                _resizeReference = null;
                widget.controller.endGesture();
              },
              child: Stack(
                fit: StackFit.expand,
                children: [
                  FaceView(
                    face: controller.face,
                    snapshot: ClockSnapshot.preview(),
                    options: widget.options,
                  ),
                  // Overlay chrome sits in its own boundary so dragging
                  // repaints the frame without re-rasterizing the face.
                  RepaintBoundary(
                    child: CustomPaint(
                      painter: _OverlayPainter(
                        selected: selected,
                        canvasSize: size,
                        showGuideX: _snappedX,
                        showGuideY: _snappedY,
                        guideY: selected?.yRatio ?? 0.5,
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  /// Whether [point] is close enough to any corner of [box] to count as
  /// grabbing that handle.
  bool _nearCorner(Offset point, Rect box) {
    for (final corner in [
      box.topLeft,
      box.topRight,
      box.bottomLeft,
      box.bottomRight,
    ]) {
      if ((point - corner).distance <= _handleHitRadius) return true;
    }
    return false;
  }

  double? _nearestGuide(double value, List<double> guides) {
    for (final guide in guides) {
      if ((value - guide).abs() < _snapThreshold) return guide;
    }
    return null;
  }
}

/// Selection frame, corner handles, and alignment guides.
class _OverlayPainter extends CustomPainter {
  const _OverlayPainter({
    required this.selected,
    required this.canvasSize,
    required this.showGuideX,
    required this.showGuideY,
    required this.guideY,
  });

  final ClockElement? selected;
  final Size canvasSize;
  final bool showGuideX;
  final bool showGuideY;
  final double guideY;

  @override
  void paint(Canvas canvas, Size size) {
    final guidePaint = Paint()
      ..color = Tokens.accent.withValues(alpha: 0.85)
      ..strokeWidth = 1;

    if (showGuideX) {
      _dashedLine(
        canvas,
        Offset(size.width / 2, 0),
        Offset(size.width / 2, size.height),
        guidePaint,
      );
    }
    if (showGuideY) {
      final y = guideY * size.height;
      _dashedLine(canvas, Offset(0, y), Offset(size.width, y), guidePaint);
    }

    final element = selected;
    if (element == null) return;

    final box = hitBoxOf(element, size);
    final framePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = Tokens.accent.withValues(alpha: 0.9);

    canvas.drawRRect(
      RRect.fromRectAndRadius(box, const Radius.circular(6)),
      framePaint,
    );

    // Corner handles. Drag one to scale the element — for text that means its
    // font size, for a dial its radius, for a rectangle both dimensions.
    final handlePaint = Paint()..color = Tokens.accent;
    const handle = 6.0;
    for (final corner in [
      box.topLeft,
      box.topRight,
      box.bottomLeft,
      box.bottomRight,
    ]) {
      canvas.drawCircle(corner, handle, handlePaint);
      canvas.drawCircle(corner, handle - 2.4, Paint()..color = Tokens.base);
    }
  }

  void _dashedLine(Canvas canvas, Offset from, Offset to, Paint paint) {
    const dash = 6.0;
    const gap = 5.0;
    final delta = to - from;
    final length = delta.distance;
    if (length == 0) return;
    final step = delta / length;

    var drawn = 0.0;
    while (drawn < length) {
      final end = (drawn + dash).clamp(0.0, length);
      canvas.drawLine(from + step * drawn, from + step * end, paint);
      drawn += dash + gap;
    }
  }

  @override
  bool shouldRepaint(_OverlayPainter old) =>
      old.selected != selected ||
      old.showGuideX != showGuideX ||
      old.showGuideY != showGuideY ||
      old.guideY != guideY;
}
