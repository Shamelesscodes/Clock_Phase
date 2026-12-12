import 'package:flutter_test/flutter_test.dart';
import 'package:openclock/data/face_codec.dart';
import 'package:openclock/data/face_validator.dart';
import 'package:openclock/data/yaml_codec.dart';
import 'package:openclock/domain/clock_element.dart';
import 'package:openclock/domain/evaluation_context.dart';
import 'package:openclock/domain/expression_evaluator.dart';
import 'package:openclock/render/face_painter.dart';

void main() {
  group('Extended Clock Schema & Expression Tests', () {
    test('1. DOT_SCALE element parsing, binding & serialization', () {
      const yaml = '''
id: dot_scale_face
name: Dot Scale Face
schemaVersion: 1
author:
  name: Test
version: 1.0.0
description: ''
license: MIT
previewStyle: DIGITAL
background:
  type: solid
  color: '#12B7C6'
elements:
  - type: DOT_SCALE
    id: side_dot_scale
    x: 0.985
    y: 0.50
    dotCount: 19
    dotSpacing: 0.05
    dotRadius: 0.006
    orientation: VERTICAL
    color: '#8FD9E0'
    activeColor: '#F4A9A0'
    activeDotIndex: '=Math.floor(time.progressThroughMinute * 19)'
    align: CENTER
''';

      final face = YamlCodec.decode(yaml);
      expect(face.elements.length, 1);
      final dotScale = face.elements.first as DotScaleElement;
      expect(dotScale.dotCount, 19);
      expect(dotScale.dotSpacing, 0.05);
      expect(dotScale.dotRadius, 0.006);
      expect(dotScale.orientation, DotScaleOrientation.vertical);
      expect(
        dotScale.propertyBindings['activeDotIndex'],
        'Math.floor(time.progressThroughMinute * 19)',
      );

      final validation = FaceValidator.validate(face);
      expect(validation.isValid, isTrue);

      final encoded = FaceCodec.encode(face);
      expect(encoded, contains('"type": "DOT_SCALE"'));
      expect(
        encoded,
        contains(
          '"activeDotIndex": "=Math.floor(time.progressThroughMinute * 19)"',
        ),
      );
    });

    test('2. Comparison operators (==, !=, <, <=, >, >=) evaluation', () {
      final now = DateTime(2026, 8, 13, 10, 30, 0);
      final ctx = EvaluationContext(snapshot: ClockSnapshot(now: now));

      expect(ExpressionEvaluator.evaluate('time.hourDigit == 0', ctx), 1.0);
      expect(ExpressionEvaluator.evaluate('time.hourDigit == 5', ctx), 0.0);
      expect(ExpressionEvaluator.evaluate('time.minuteTens != 0', ctx), 1.0);
      expect(ExpressionEvaluator.evaluate('time.minuteTens == 3', ctx), 1.0);

      expect(ExpressionEvaluator.evaluate('time.minuteOnes < 5', ctx), 1.0);
      expect(ExpressionEvaluator.evaluate('time.minuteOnes <= 0', ctx), 1.0);
      expect(ExpressionEvaluator.evaluate('time.minuteOnes > 0', ctx), 0.0);
      expect(ExpressionEvaluator.evaluate('time.minuteOnes >= 0', ctx), 1.0);
    });

    test('2b. A comparison survives being parenthesised', () {
      final ctx = EvaluationContext(
        snapshot: ClockSnapshot(now: DateTime(2026, 8, 13, 10, 30, 0)),
      );

      // With no `if`, multiplying by a predicate is how a face author writes a
      // condition — so the parentheses around one have to parse.
      expect(
        ExpressionEvaluator.evaluate('(time.minuteTens == 3) * 0.5', ctx),
        0.5,
      );
      expect(
        ExpressionEvaluator.evaluate('(time.minuteTens == 9) * 0.5', ctx),
        0.0,
      );
      expect(
        ExpressionEvaluator.evaluate('((time.hour > 6) + 1) * 2', ctx),
        4.0,
      );
    });

    test('2c. A comparison survives being a function argument', () {
      final ctx = EvaluationContext(
        snapshot: ClockSnapshot(now: DateTime(2026, 8, 13, 10, 30, 0)),
      );

      expect(ExpressionEvaluator.evaluate('max(time.hour > 6, 0)', ctx), 1.0);
      expect(
        ExpressionEvaluator.evaluate('clamp(time.minute < 40, 0, 1)', ctx),
        1.0,
      );
    });

    test('2d. Compiled expressions are cached but bounded', () {
      final ctx = EvaluationContext(
        snapshot: ClockSnapshot(now: DateTime(2026, 8, 13, 10, 30, 0)),
      );

      // Far more distinct expressions than the cache holds: the editor
      // produces one of these per keystroke, and the map must not grow with
      // the length of the session.
      for (var i = 0; i < ExpressionEvaluator.maxCachedExpressions * 3; i++) {
        expect(ExpressionEvaluator.evaluate('time.minute + $i', ctx), 30.0 + i);
      }
      // Still correct after the churn.
      expect(ExpressionEvaluator.evaluate('time.minute + 1', ctx), 31.0);
    });

    test('3. Math.floor and floor function evaluation', () {
      final ctx = EvaluationContext(
        snapshot: ClockSnapshot(now: DateTime(2026, 8, 13, 12, 30, 0)),
      );

      final val1 = ExpressionEvaluator.evaluate('Math.floor(0.5 * 19)', ctx);
      expect(val1, 9.0);

      final val2 = ExpressionEvaluator.evaluate('floor(3.99)', ctx);
      expect(val2, 3.0);
    });

    test('4. Transparent color hex parsing', () {
      expect(parseColorHex('transparent'), 0x00000000);
      expect(parseColorHex('TRANSPARENT'), 0x00000000);
      expect(parseColorHex('#12B7C6'), 0xFF12B7C6);
    });

    test(
      '5. Shape property aliases (strokeColor -> stroke, strokeWidth -> strokeWidthDp)',
      () {
        const json = '''
{
  "schemaVersion": 1,
  "id": "aliased_shape_face",
  "name": "Aliased Shape",
  "author": {"name": "Test"},
  "elements": [
    {
      "type": "SHAPE",
      "id": "battery_outline",
      "x": 0.575,
      "y": 0.05,
      "widthRatio": 0.05,
      "heightRatio": 0.028,
      "shapeType": "RECTANGLE",
      "color": "transparent",
      "strokeColor": "#FFFFFF",
      "strokeWidth": 0.004
    }
  ]
}
''';

        final face = FaceCodec.decode(json);
        expect(face.elements.length, 1);
        final shape = face.elements.first as ShapeElement;
        expect(shape.color, 0x00000000); // transparent
        expect(shape.stroke, 0xFFFFFFFF);
        expect(shape.strokeWidthDp, 0.004);
      },
    );

    test('6. Dynamic visible binding evaluation', () {
      const shape0 = ShapeElement(
        id: 'digit_0',
        propertyBindings: {'visible': 'time.hourDigit == 0'},
      );

      const shape1 = ShapeElement(
        id: 'digit_1',
        propertyBindings: {'visible': 'time.hourDigit == 1'},
      );

      final now0 = DateTime(2026, 8, 13, 10, 0, 0); // hourDigit = 0
      final ctx0 = EvaluationContext(snapshot: ClockSnapshot(now: now0));

      expect(
        ExpressionEvaluator.evaluate(shape0.propertyBindings['visible']!, ctx0),
        1.0,
      );
      expect(
        ExpressionEvaluator.evaluate(shape1.propertyBindings['visible']!, ctx0),
        0.0,
      );
    });

    test(
      '7. Teal Shard Clock schema YAML parses & validates with up to 200 elements cap',
      () {
        const tealShardYaml = '''
schemaVersion: 1

id: teal_shard_clock
name: "Teal Shard Clock"
author:
  name: "OpenClock"
  id: "openclock-custom"
version: "2.0.0"

description: >
  Teal clock with an extruded/3D hour digit and glitch-shard minute
  digits.

license: "MIT"
previewStyle: "MINIMAL_TYPO"

background:
  type: solid
  color: "#12B7C6"

elements:
  - type: TEXT
    id: label_am
    x: 0.475
    y: 0.055
    text: "AM"
    font: "DSEG7 Classic, monospace"
    fontSize: 0.045
    color: "#FFFFFF"
    align: CENTER

  - type: SHAPE
    id: battery_outline
    x: 0.575
    y: 0.05
    widthRatio: 0.05
    heightRatio: 0.028
    shapeType: RECTANGLE
    color: "transparent"
    strokeColor: "#FFFFFF"
    strokeWidth: 0.004
    opacity: 1.0
    align: CENTER

  - type: SHAPE
    id: hour_d0_a
    visible: "=time.hourDigit == 0"
    x: 0.19
    y: 0.50
    widthRatio: 0.20
    heightRatio: 0.62
    shapeType: POLYGON
    points: &seg_a
      - [0.18, 0.02]
      - [0.82, 0.02]
      - [0.92, 0.09]
      - [0.82, 0.16]
      - [0.18, 0.16]
      - [0.08, 0.09]
    fill: "#FFFFFF"
    opacity: 1.0
    align: CENTER

  - type: SHAPE
    id: hour_d1_a
    visible: "=time.hourDigit == 1"
    x: 0.19
    y: 0.50
    widthRatio: 0.20
    heightRatio: 0.62
    shapeType: POLYGON
    points: *seg_a
    fill: "#FFFFFF"
    opacity: 1.0
    align: CENTER

  - type: DOT_SCALE
    id: side_dot_scale
    x: 0.985
    y: 0.50
    dotCount: 19
    dotSpacing: 0.05
    dotRadius: 0.006
    orientation: VERTICAL
    color: "#8FD9E0"
    activeColor: "#F4A9A0"
    activeDotIndex: "=Math.floor(time.progressThroughMinute * 19)"
    align: CENTER
''';

        final face = YamlCodec.decode(tealShardYaml);
        expect(face.elements.length, 5);

        final validation = FaceValidator.validate(face);
        expect(validation.isValid, isTrue);
      },
    );
  });
}
