import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openclock/data/face_codec.dart';
import 'package:openclock/data/face_validator.dart';
import 'package:openclock/data/yaml_codec.dart';
import 'package:openclock/domain/clock_element.dart';
import 'package:openclock/domain/clock_face.dart';
import 'package:openclock/render/face_painter.dart';
import 'package:openclock/render/face_view.dart';

Widget harness(Widget child) => MediaQuery(
  data: const MediaQueryData(),
  child: Directionality(
    textDirection: TextDirection.ltr,
    child: SizedBox(width: 400, height: 400, child: child),
  ),
);

void main() {
  group('2D Polygon & Declarative Graphics Engine', () {
    test('1. Parse regular polygon', () {
      final face = FaceCodec.decode('''{
        "schemaVersion": 1,
        "id": "reg_poly",
        "name": "Regular Poly",
        "author": {"name": "T"},
        "background": {"type": "solid", "color": "#000000"},
        "elements": [{
          "type": "SHAPE",
          "id": "hex",
          "shapeType": "POLYGON",
          "polygonSides": 6
        }]
      }''');
      final el = face.elements.first as ShapeElement;
      expect(el.shapeType, ShapeType.polygon);
      expect(el.polygonSides, 6);
      expect(el.points, isEmpty);
    });

    test('2. Parse custom polygon points', () {
      final face = FaceCodec.decode('''{
        "schemaVersion": 1,
        "id": "custom_poly",
        "name": "Custom Poly",
        "author": {"name": "T"},
        "background": {"type": "solid", "color": "#000000"},
        "elements": [{
          "type": "SHAPE",
          "id": "star",
          "shapeType": "POLYGON",
          "points": [
            [0.5, 0.0],
            [0.8, 1.0],
            [0.0, 0.3],
            [1.0, 0.3],
            [0.2, 1.0]
          ]
        }]
      }''');
      final el = face.elements.first as ShapeElement;
      expect(el.shapeType, ShapeType.polygon);
      expect(el.points.length, 5);
      expect(el.points[0], (0.5, 0.0));
      expect(el.points[1], (0.8, 1.0));
    });

    test('3. Default polygonSides = 6', () {
      const el = ShapeElement(shapeType: ShapeType.polygon);
      expect(el.polygonSides, 6);
    });

    test('4 & 5. polygonSides range 3 to 12', () {
      const triangle = ShapeElement(
        shapeType: ShapeType.polygon,
        polygonSides: 3,
      );
      const dodecagon = ShapeElement(
        shapeType: ShapeType.polygon,
        polygonSides: 12,
      );
      expect(triangle.polygonSides, 3);
      expect(dodecagon.polygonSides, 12);
    });

    test(
      '6. Invalid polygonSides validation error / sanitization clamping',
      () {
        final face = ClockFace(
          id: 'bad_sides',
          name: 'Bad Sides',
          author: const Author(name: 'T'),
          elements: [
            const ShapeElement(
              id: 'p1',
              shapeType: ShapeType.polygon,
              polygonSides: 2, // invalid < 3
            ),
          ],
        );
        final validation = FaceValidator.validate(face);
        expect(validation.isValid, isFalse);
        expect(validation.errors.first, contains('polygonSides'));

        final sanitized = FaceValidator.sanitize(face);
        final sEl = sanitized.elements.first as ShapeElement;
        expect(sEl.polygonSides, 3);
      },
    );

    test('7 & 8. Empty or too few points fall back gracefully', () {
      final face = FaceCodec.decode('''{
        "schemaVersion": 1,
        "id": "few_pts",
        "name": "Few Points",
        "author": {"name": "T"},
        "background": {"type": "solid", "color": "#000000"},
        "elements": [{
          "type": "SHAPE",
          "id": "p1",
          "shapeType": "POLYGON",
          "points": [[0.1, 0.1], [0.9, 0.9]]
        }]
      }''');
      final el = face.elements.first as ShapeElement;
      expect(el.points.length, 2);

      final val = FaceValidator.validate(face);
      expect(val.isValid, isFalse);
      expect(val.errors.first, contains('at least 3 points'));
    });

    test('9 & 10. Malformed and non-finite point validation safety', () {
      final face = ClockFace(
        id: 'nan_pts',
        name: 'NaN Points',
        author: const Author(name: 'T'),
        elements: [
          const ShapeElement(
            id: 'p1',
            shapeType: ShapeType.polygon,
            points: [(double.nan, 0.5), (0.1, 0.1), (0.9, 0.9)],
          ),
        ],
      );
      final val = FaceValidator.validate(face);
      expect(val.isValid, isFalse);
      expect(val.errors.first, contains('non-finite'));
    });

    test('11. YAML serialization round trip', () {
      const yaml = '''
schemaVersion: 1
id: yaml_poly_test
name: "YAML Poly"
author:
  name: "T"

background:
  type: solid
  color: "#000000"

elements:
  - type: SHAPE
    id: chamfer_segment
    shapeType: POLYGON
    x: 0.5
    y: 0.3
    widthRatio: 0.3
    heightRatio: 0.05
    points:
      - [0.08, 0.0]
      - [0.92, 0.0]
      - [1.0, 0.5]
      - [0.92, 1.0]
      - [0.08, 1.0]
      - [0.0, 0.5]
    fill: "#050505"
    stroke: "#FF007F"
    strokeWidthDp: 3
    rotation: 45
    scaleX: 1.2
    scaleY: 0.8
    opacity: 0.9
''';

      final face = YamlCodec.decode(yaml);
      final el = face.elements.first as ShapeElement;

      expect(el.shapeType, ShapeType.polygon);
      expect(el.points.length, 6);
      expect(el.fill, parseColorHex('#050505'));
      expect(el.stroke, parseColorHex('#FF007F'));
      expect(el.strokeWidthDp, 3.0);
      expect(el.rotation, 45.0);
      expect(el.scaleX, 1.2);
      expect(el.scaleY, 0.8);
      expect(el.opacity, 0.9);

      final encoded = YamlCodec.encode(face);
      expect(encoded, contains('shapeType: POLYGON'));
      expect(encoded, contains('rotation: 45'));
      expect(encoded, contains('scaleX: 1.2'));
    });

    test('12. JSON serialization round trip', () {
      final element = ShapeElement(
        id: 'json_poly',
        shapeType: ShapeType.polygon,
        points: const [(0.0, 0.0), (1.0, 0.0), (0.5, 1.0)],
        rotation: 90,
        scaleX: 1.5,
        scaleY: 1.5,
        fill: 0xFF123456,
        stroke: 0xFF654321,
      );

      final json = element.toJson();
      expect(json['shapeType'], 'POLYGON');
      expect(json['rotation'], 90.0);
      expect(json['scaleX'], 1.5);
      expect(json['fill'], '#123456');
      expect(json['stroke'], '#654321');

      final faceString =
          '''{
        "schemaVersion": 1,
        "id": "json_test",
        "name": "JSON Test",
        "author": {"name": "T"},
        "background": {"type": "solid", "color": "#000000"},
        "elements": [${jsonEncode(json)}]
      }''';

      final decodedFace = FaceCodec.decode(faceString);
      final decoded = decodedFace.elements.first as ShapeElement;
      expect(decoded.shapeType, ShapeType.polygon);
      expect(decoded.points.length, 3);
      expect(decoded.rotation, 90.0);
      expect(decoded.fill, 0xFF123456);
      expect(decoded.stroke, 0xFF654321);
    });

    testWidgets(
      '13, 14, 15, 16, 17, 18, 19. Polygon transforms, fill/stroke, and concave rendering without crash',
      (tester) async {
        final face = ClockFace(
          id: 'render_poly',
          name: 'Render Poly',
          author: const Author(name: 'T'),
          elements: [
            // Concave star polygon with fill, stroke, rotation, scaling
            const ShapeElement(
              id: 'star',
              shapeType: ShapeType.polygon,
              points: [
                (0.50, 0.00),
                (0.62, 0.35),
                (1.00, 0.35),
                (0.69, 0.57),
                (0.81, 1.00),
                (0.50, 0.73),
                (0.19, 1.00),
                (0.31, 0.57),
                (0.00, 0.35),
                (0.38, 0.35),
              ],
              fill: 0xFF00F5FF,
              stroke: 0xFFFF007F,
              strokeWidthDp: 4.0,
              rotation: 30.0,
              scaleX: 1.2,
              scaleY: 0.9,
              opacity: 0.85,
            ),
            // Custom 7-segment chamfered polygon
            const ShapeElement(
              id: 'seg_a',
              shapeType: ShapeType.polygon,
              widthRatio: 0.30,
              heightRatio: 0.05,
              points: [
                (0.08, 0.0),
                (0.92, 0.0),
                (1.00, 0.5),
                (0.92, 1.0),
                (0.08, 1.0),
                (0.00, 0.5),
              ],
              fill: 0xFF050505,
              stroke: 0xFF333333,
              strokeWidthDp: 2.0,
            ),
          ],
        );

        await tester.pumpWidget(
          harness(FaceView(face: face, snapshot: ClockSnapshot.preview())),
        );
        await tester.pump();

        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '20. Regression test: RECTANGLE, CIRCLE, RING, LINE, TEXT, TIME, BATTERY all render unchanged',
      (tester) async {
        final face = ClockFace(
          id: 'regression_test',
          name: 'Regression Test',
          author: const Author(name: 'T'),
          elements: [
            const ShapeElement(id: 's_circle', shapeType: ShapeType.circle),
            const ShapeElement(id: 's_ring', shapeType: ShapeType.ring),
            const ShapeElement(id: 's_rect', shapeType: ShapeType.rectangle),
            const ShapeElement(id: 's_line', shapeType: ShapeType.line),
            const TextElement(id: 'txt', text: 'Test'),
            const TimeElement(id: 'time'),
            const BatteryElement(id: 'bat'),
            const AnalogHandsElement(id: 'hands'),
          ],
        );

        await tester.pumpWidget(
          harness(FaceView(face: face, snapshot: ClockSnapshot.preview())),
        );
        await tester.pump();

        expect(tester.takeException(), isNull);
      },
    );
  });
}
