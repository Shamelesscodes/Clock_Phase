import 'package:flutter_test/flutter_test.dart';
import 'package:openclock/data/face_codec.dart';
import 'package:openclock/data/face_validator.dart';
import 'package:openclock/data/yaml_codec.dart';
import 'package:openclock/domain/clock_element.dart';
import 'package:openclock/domain/clock_face.dart';
import 'package:openclock/domain/evaluation_context.dart';
import 'package:openclock/domain/expression_evaluator.dart';
import 'package:openclock/render/face_painter.dart';

void main() {
  group('Dynamic Property Binding & Expression Evaluator Tests', () {
    test('1. Static property still works', () {
      const shape = ShapeElement(xRatio: 0.7, yRatio: 0.3);
      expect(shape.xRatio, 0.7);
      expect(shape.yRatio, 0.3);
      expect(shape.propertyBindings, isEmpty);
    });

    test('2. Numeric binding parses', () {
      const exprStr = '=0.25 + 0.5';
      final ast = ExpressionEvaluator.compile(exprStr);
      expect(ast, isNotNull);

      final snapshot = ClockSnapshot.preview();
      final context = EvaluationContext(snapshot: snapshot);
      final val = ExpressionEvaluator.evaluate(exprStr, context);
      expect(val, 0.75);
    });

    test('3. time.minute resolves correctly', () {
      final now = DateTime(2026, 8, 13, 14, 45, 30);
      final context = EvaluationContext(snapshot: ClockSnapshot(now: now));
      final val = ExpressionEvaluator.evaluate('time.minute / 60', context);
      expect(val, 45.0 / 60.0);
      expect(context.lookup('time.minute'), 45.0);
    });

    test('4. time.second resolves correctly', () {
      final now = DateTime(2026, 8, 13, 14, 45, 30);
      final context = EvaluationContext(snapshot: ClockSnapshot(now: now));
      final val = ExpressionEvaluator.evaluate('time.second * 6', context);
      expect(val, 180.0);
      expect(context.lookup('time.second'), 30.0);
    });

    test('5. battery.level resolves correctly', () {
      final context = EvaluationContext(
        snapshot: ClockSnapshot(now: DateTime.now(), batteryPercent: 85),
      );
      final val = ExpressionEvaluator.evaluate('battery.level', context);
      expect(val, 0.85);
      expect(context.lookup('battery.percentage'), 85.0);
    });

    test('6. Arithmetic works', () {
      final context = EvaluationContext(
        snapshot: ClockSnapshot(now: DateTime(2026, 1, 1, 10, 20, 30)),
      );
      final val = ExpressionEvaluator.evaluate(
        '(time.hour + time.minute) * 2 - 10 % 3',
        context,
      );
      // (10 + 20) * 2 - (10 % 3) = 60 - 1 = 59
      expect(val, 59.0);
    });

    test('7. Clamp works', () {
      final context = EvaluationContext(
        snapshot: ClockSnapshot(now: DateTime(2026, 1, 1, 10, 50, 0)),
      );
      final val = ExpressionEvaluator.evaluate(
        'clamp(time.minute / 60, 0.1, 0.5)',
        context,
      );
      // 50/60 = 0.8333, clamped between 0.1 and 0.5 -> 0.5
      expect(val, 0.5);
    });

    test('8. Min/max work', () {
      final context = EvaluationContext(
        snapshot: ClockSnapshot(now: DateTime(2026, 1, 1, 10, 15, 0)),
      );
      final minVal = ExpressionEvaluator.evaluate(
        'min(time.minute, 20)',
        context,
      );
      final maxVal = ExpressionEvaluator.evaluate(
        'max(time.minute, 20)',
        context,
      );
      expect(minVal, 15.0);
      expect(maxVal, 20.0);
    });

    test('9. Invalid expression is handled safely', () {
      final context = EvaluationContext(snapshot: ClockSnapshot.preview());
      final val = ExpressionEvaluator.evaluate('time.minute /', context);
      expect(val, isNull);
    });

    test('10. Unknown data source is handled safely', () {
      final context = EvaluationContext(snapshot: ClockSnapshot.preview());
      final val = ExpressionEvaluator.evaluate('unknown.value + 10', context);
      expect(val, isNull);
    });

    test('11. Division by zero is handled safely', () {
      final context = EvaluationContext(snapshot: ClockSnapshot.preview());
      final val = ExpressionEvaluator.evaluate('10 / 0', context);
      expect(val, 0.0);
    });

    test('12. YAML round trip preserves expression', () {
      const yamlInput = '''
id: test_dynamic_face
name: Dynamic Test
schemaVersion: 1
author:
  name: Test
version: 1.0.0
description: ''
license: MIT
previewStyle: DIGITAL
background:
  type: solid
  color: '#000000'
elements:
  - type: SHAPE
    id: dynamic_bar
    x: '=time.minute / 60'
    y: 0.5
    widthRatio: 0.2
    heightRatio: 0.1
    shapeType: RECTANGLE
    rotation: '=time.second * 6'
''';

      final face = YamlCodec.decode(yamlInput);
      expect(face.elements.length, 1);
      final shape = face.elements.first as ShapeElement;
      expect(shape.propertyBindings['x'], 'time.minute / 60');
      expect(shape.propertyBindings['rotation'], 'time.second * 6');

      final reEncodedYaml = YamlCodec.encode(face);
      expect(reEncodedYaml, contains("x: '=time.minute / 60'"));
      expect(reEncodedYaml, contains("rotation: '=time.second * 6'"));

      final roundTripFace = YamlCodec.decode(reEncodedYaml);
      final roundTripShape = roundTripFace.elements.first as ShapeElement;
      expect(roundTripShape.propertyBindings['x'], 'time.minute / 60');
      expect(roundTripShape.propertyBindings['rotation'], 'time.second * 6');
    });

    test('13. JSON round trip preserves expression', () {
      const jsonInput = '''
{
  "schemaVersion": 1,
  "id": "json_dynamic_face",
  "name": "JSON Dynamic Test",
  "author": {"name": "Test", "id": ""},
  "version": "1.0.0",
  "description": "",
  "license": "MIT",
  "previewStyle": "DIGITAL",
  "background": {"type": "solid", "color": "#000000"},
  "elements": [
    {
      "type": "SHAPE",
      "id": "battery_indicator",
      "x": "=0.1 + battery.level * 0.8",
      "y": 0.9,
      "widthRatio": 0.05,
      "heightRatio": 0.05,
      "shapeType": "CIRCLE",
      "color": "#000000"
    }
  ]
}
''';

      final face = FaceCodec.decode(jsonInput);
      expect(face.elements.length, 1);
      final shape = face.elements.first as ShapeElement;
      expect(shape.propertyBindings['x'], '0.1 + battery.level * 0.8');

      final encodedJson = FaceCodec.encode(face);
      expect(encodedJson, contains('"x": "=0.1 + battery.level * 0.8"'));

      final roundTripFace = FaceCodec.decode(encodedJson);
      final roundTripShape = roundTripFace.elements.first as ShapeElement;
      expect(roundTripShape.propertyBindings['x'], '0.1 + battery.level * 0.8');
    });

    test(
      '14-18. Dynamic property rendering evaluations (x, y, rotation, scale, opacity)',
      () {
        const shape = ShapeElement(
          id: 'test_shape',
          xRatio: 0.5,
          yRatio: 0.5,
          propertyBindings: {
            'x': 'time.minute / 60',
            'y': 'time.hour / 24',
            'rotation': 'time.second * 6',
            'scaleX': 'battery.level * 2',
            'opacity': 'time.second / 60',
          },
        );

        final now = DateTime(2026, 8, 13, 12, 30, 15);
        final snapshot = ClockSnapshot(now: now, batteryPercent: 50);
        final context = EvaluationContext(snapshot: snapshot);

        expect(
          ExpressionEvaluator.evaluate(shape.propertyBindings['x']!, context),
          0.5,
        );
        expect(
          ExpressionEvaluator.evaluate(shape.propertyBindings['y']!, context),
          0.5,
        );
        expect(
          ExpressionEvaluator.evaluate(
            shape.propertyBindings['rotation']!,
            context,
          ),
          90.0,
        );
        expect(
          ExpressionEvaluator.evaluate(
            shape.propertyBindings['scaleX']!,
            context,
          ),
          1.0,
        );
        expect(
          ExpressionEvaluator.evaluate(
            shape.propertyBindings['opacity']!,
            context,
          ),
          0.25,
        );
      },
    );

    test('19. Static elements do not require continuous or second updates', () {
      const face = ClockFace(
        id: 'static_face',
        name: 'Static Face',
        author: Author(name: 'Test'),
        elements: [
          ShapeElement(id: 's1', propertyBindings: {'x': 'time.minute / 60'}),
        ],
      );

      expect(face.needsSecondTicks, isFalse);
      expect(face.hasAnimations, isFalse);
    });

    test('20. Continuous / second elements update flags correctly', () {
      const faceWithSeconds = ClockFace(
        id: 'second_face',
        name: 'Second Face',
        author: Author(name: 'Test'),
        elements: [
          ShapeElement(
            id: 's1',
            propertyBindings: {'rotation': 'time.second * 6'},
          ),
        ],
      );

      expect(faceWithSeconds.needsSecondTicks, isTrue);

      const faceWithContinuous = ClockFace(
        id: 'continuous_face',
        name: 'Continuous Face',
        author: Author(name: 'Test'),
        elements: [
          ShapeElement(
            id: 's1',
            propertyBindings: {'x': 'time.millisecond / 1000'},
          ),
        ],
      );

      expect(faceWithContinuous.hasAnimations, isTrue);
    });

    test(
      '23. Dynamic background split boundary created using generic SHAPE elements',
      () {
        const yaml = '''
id: split_background_clock
name: Dynamic Split Background
schemaVersion: 1
author:
  name: Design Team
version: 1.0.0
description: ''
license: MIT
previewStyle: DIGITAL
background:
  type: solid
  color: '#FFFFFF'
elements:
  - type: SHAPE
    id: dynamic_black_area
    x: '=0.5 + time.minute / 60 * 0.5'
    y: 0.5
    widthRatio: '=1.0 - (time.minute / 60 * 0.5)'
    heightRatio: 1.0
    shapeType: RECTANGLE
    color: '#000000'
''';

        final face = YamlCodec.decode(yaml);
        final validation = FaceValidator.validate(face);
        expect(validation.isValid, isTrue);
        final shape = face.elements.first as ShapeElement;
        expect(shape.propertyBindings['x'], '0.5 + time.minute / 60 * 0.5');
        expect(
          shape.propertyBindings['widthRatio'],
          '1.0 - (time.minute / 60 * 0.5)',
        );
      },
    );

    test('24. Dynamic polygon geometry transform test', () {
      const shape = ShapeElement(
        id: 'poly_element',
        shapeType: ShapeType.polygon,
        polygonSides: 5,
        propertyBindings: {
          'rotation': 'time.second * 6',
          'scaleX': '1.0 + time.minute / 60',
          'opacity': 'battery.level',
        },
      );

      final validation = FaceValidator.validate(
        ClockFace(
          id: 'poly_face',
          name: 'Poly Face',
          author: const Author(name: 'Test'),
          elements: [shape],
        ),
      );
      expect(validation.isValid, isTrue);
    });

    test(
      '25. High-resolution frameTime evaluates continuous progress variables smoothly',
      () {
        final snapshotTime = DateTime(
          2026,
          8,
          13,
          12,
          34,
          15,
          0,
        ); // 12:34:15.000
        final snapshot = ClockSnapshot(now: snapshotTime);

        // Frame 1: at 12:34:15.000
        final ctx1 = EvaluationContext(
          snapshot: snapshot,
          frameTime: DateTime(2026, 8, 13, 12, 34, 15, 0),
        );
        expect(
          ExpressionEvaluator.evaluate(
            'time.progressThroughMinute * 360',
            ctx1,
          ),
          closeTo(90.0, 0.001),
        );
        expect(ExpressionEvaluator.evaluate('time.second', ctx1), 15.0);

        // Frame 2: halfway through the second at 12:34:15.500 without modifying snapshot
        final ctx2 = EvaluationContext(
          snapshot: snapshot,
          frameTime: DateTime(2026, 8, 13, 12, 34, 15, 500),
        );
        expect(
          ExpressionEvaluator.evaluate(
            'time.progressThroughMinute * 360',
            ctx2,
          ),
          closeTo(93.0, 0.001),
        );
        expect(
          ExpressionEvaluator.evaluate('time.second', ctx2),
          15.0,
        ); // snapshot.now stays discrete 15!

        // Frame 3: at 12:34:16.000
        final ctx3 = EvaluationContext(
          snapshot: snapshot,
          frameTime: DateTime(2026, 8, 13, 12, 34, 16, 0),
        );
        expect(
          ExpressionEvaluator.evaluate(
            'time.progressThroughMinute * 360',
            ctx3,
          ),
          closeTo(96.0, 0.001),
        );
        expect(ExpressionEvaluator.evaluate('time.second', ctx3), 15.0);
      },
    );

    test('26. Discrete vs Continuous binding classification', () {
      const discreteFace = ClockFace(
        id: 'discrete',
        name: 'Discrete',
        author: Author(name: 'Test'),
        elements: [
          ShapeElement(
            id: 's1',
            propertyBindings: {'rotation': 'time.second * 6'},
          ),
        ],
      );
      expect(discreteFace.needsSecondTicks, isTrue);
      expect(
        discreteFace.hasAnimations,
        isFalse,
      ); // Does NOT trigger continuous vsync ticker

      const continuousFace = ClockFace(
        id: 'continuous',
        name: 'Continuous',
        author: Author(name: 'Test'),
        elements: [
          ShapeElement(
            id: 's1',
            propertyBindings: {'rotation': 'time.progressThroughMinute * 360'},
          ),
        ],
      );
      expect(continuousFace.needsSecondTicks, isFalse);
      expect(
        continuousFace.hasAnimations,
        isTrue,
      ); // Triggers continuous vsync ticker
    });
  });
}
