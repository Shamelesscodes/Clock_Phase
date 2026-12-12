import 'package:flutter_test/flutter_test.dart';
import 'package:openclock/data/face_codec.dart';
import 'package:openclock/domain/clock_element.dart';
import 'package:openclock/domain/clock_face.dart';
import 'package:openclock/features/editor/editor_controller.dart';

ClockFace faceWith(List<ClockElement> elements) => ClockFace(
  id: 'f',
  name: 'F',
  author: const Author(name: 'T'),
  elements: elements,
);

void main() {
  group('gradient fill', () {
    test('needs at least two stops to count as a gradient', () {
      expect(const TextElement(id: 't').hasGradient, isFalse);
      expect(
        const TextElement(id: 't', gradientColors: [0xFFFF0000]).hasGradient,
        isFalse,
      );
      expect(
        const TextElement(
          id: 't',
          gradientColors: [0xFFFF0000, 0xFF00FF00],
        ).hasGradient,
        isTrue,
      );
    });

    test('folds element opacity into every stop', () {
      const element = TextElement(
        id: 't',
        opacity: 0.5,
        gradientColors: [0xFFFF0000, 0xFF00FF00],
      );
      for (final color in element.resolvedGradient) {
        expect(color.a, closeTo(0.5, 0.01));
      }
    });

    test('survives copyBase and copyWith', () {
      const element = TimeElement(
        id: 't',
        gradientColors: [0xFFFF0000, 0xFF00FF00],
        gradientAngle: 45,
      );

      final moved = element.copyBase(xRatio: 0.2);
      expect(moved.gradientColors, [0xFFFF0000, 0xFF00FF00]);
      expect(moved.gradientAngle, 45);

      final restyled = element.copyWith(fontSizeSp: 90);
      expect(restyled.gradientColors, [0xFFFF0000, 0xFF00FF00]);
      expect(restyled.gradientAngle, 45);
    });

    test('round-trips through the codec and stays absent when unused', () {
      const plain = TextElement(id: 'plain', text: 'x');
      expect(plain.toJson().containsKey('gradientColors'), isFalse);
      expect(plain.toJson().containsKey('gradientAngle'), isFalse);

      const shaded = ShapeElement(
        id: 'shaded',
        gradientColors: [0xFF112233, 0xFF445566],
        gradientAngle: 90,
      );
      final decoded = FaceCodec.decode(
        FaceCodec.encode(faceWith(const [shaded])),
      );
      final element = decoded.elements.single;
      expect(element.gradientColors, [0xFF112233, 0xFF445566]);
      expect(element.gradientAngle, 90);
    });

    test('applies to every element kind', () {
      for (final kind in ElementKind.values) {
        final json = {
          'type': kindToken(kind),
          'id': 'e',
          'gradientColors': ['#FF0000', '#00FF00'],
        };
        final decoded = FaceCodec.fromMap({
          'id': 'a',
          'name': 'b',
          'elements': [json],
        });
        expect(
          decoded.elements.single.hasGradient,
          isTrue,
          reason: '$kind lost its gradient',
        );
      }
    });
  });

  group('scaleSelected', () {
    test('scales a text element by its font size', () {
      final controller = EditorController(
        faceWith(const [TimeElement(id: 't', fontSizeSp: 50)]),
      )..select('t');
      final reference = controller.selected!;

      controller.scaleSelected(2.0, reference);
      expect((controller.selected! as TimeElement).fontSizeSp, 100);

      // Always relative to the reference captured at gesture start, so the
      // scale does not compound across pointer moves.
      controller.scaleSelected(0.5, reference);
      expect((controller.selected! as TimeElement).fontSizeSp, 25);
    });

    test('scales a dial by its radius', () {
      final controller = EditorController(
        faceWith(const [AnalogHandsElement(id: 'a', radiusRatio: 0.2)]),
      )..select('a');

      controller.scaleSelected(1.5, controller.selected!);
      expect(
        (controller.selected! as AnalogHandsElement).radiusRatio,
        closeTo(0.3, 1e-9),
      );
    });

    test('scales a rectangle in both dimensions', () {
      final controller = EditorController(
        faceWith(const [
          ShapeElement(
            id: 's',
            shapeType: ShapeType.rectangle,
            widthRatio: 0.4,
            heightRatio: 0.2,
          ),
        ]),
      )..select('s');

      controller.scaleSelected(2.0, controller.selected!);
      final shape = controller.selected! as ShapeElement;
      expect(shape.widthRatio, closeTo(0.8, 1e-9));
      expect(shape.heightRatio, closeTo(0.4, 1e-9));
    });

    test('a line scales along its length only', () {
      final controller = EditorController(
        faceWith(const [
          ShapeElement(
            id: 's',
            shapeType: ShapeType.line,
            widthRatio: 0.3,
            heightRatio: 0.2,
          ),
        ]),
      )..select('s');

      controller.scaleSelected(2.0, controller.selected!);
      final shape = controller.selected! as ShapeElement;
      expect(shape.widthRatio, closeTo(0.6, 1e-9));
      expect(shape.heightRatio, closeTo(0.2, 1e-9));
    });

    test('clamps so a drag cannot make an element unusable', () {
      final controller = EditorController(
        faceWith(const [TimeElement(id: 't', fontSizeSp: 50)]),
      )..select('t');
      final reference = controller.selected!;

      controller.scaleSelected(500, reference);
      expect(
        (controller.selected! as TimeElement).fontSizeSp,
        lessThanOrEqualTo(220),
      );

      controller.scaleSelected(0.0001, reference);
      expect(
        (controller.selected! as TimeElement).fontSizeSp,
        greaterThanOrEqualTo(6),
      );
    });

    test('a whole resize gesture is one undo step', () {
      final controller = EditorController(
        faceWith(const [TimeElement(id: 't', fontSizeSp: 50)]),
      )..select('t');
      final reference = controller.selected!;

      controller.beginGesture();
      for (var i = 1; i <= 10; i++) {
        controller.scaleSelected(1 + i * 0.1, reference);
      }
      controller.endGesture();

      controller.undo();
      expect((controller.selected! as TimeElement).fontSizeSp, 50);
      expect(controller.canUndo, isFalse);
    });

    test('preserves subtype-specific properties while scaling', () {
      final controller = EditorController(
        faceWith(const [
          TimeElement(
            id: 't',
            fontSizeSp: 50,
            formatMode: TimeFormatMode.hour12,
            showAmPm: false,
            gradientColors: [0xFF000000, 0xFFFFFFFF],
          ),
        ]),
      )..select('t');

      controller.scaleSelected(1.4, controller.selected!);
      final element = controller.selected! as TimeElement;
      expect(element.formatMode, TimeFormatMode.hour12);
      expect(element.showAmPm, isFalse);
      expect(element.gradientColors, hasLength(2));
    });
  });
}
