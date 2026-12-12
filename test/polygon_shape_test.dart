import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openclock/data/face_codec.dart';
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
  group('POLYGON shape support', () {
    test('round-trips shapeType: POLYGON in JSON', () {
      final element = ShapeElement(
        id: 'poly1',
        shapeType: ShapeType.polygon,
        polygonSides: 5,
        radiusRatio: 0.4,
      );
      final json = element.toJson();

      expect(json['shapeType'], 'POLYGON');
      expect(json['polygonSides'], 5);

      final decodedFace = FaceCodec.decode('''{
        "schemaVersion": 1,
        "id": "poly_test",
        "name": "Poly Test",
        "author": {"name": "T"},
        "background": {"type": "solid", "color": "#000000"},
        "elements": [${jsonEncode(element.toJson())}]
      }''');

      final decoded = decodedFace.elements.first as ShapeElement;
      expect(decoded.shapeType, ShapeType.polygon);
      expect(decoded.polygonSides, 5);
      expect(decoded.radiusRatio, 0.4);
    });

    test('parses shapeType: POLYGON from YAML string', () {
      const yaml = '''
schemaVersion: 1
id: poly_yaml
name: "Polygon YAML"
author:
  name: "T"

background:
  type: solid
  color: "#000000"

elements:
  - type: SHAPE
    id: hexagon
    shapeType: POLYGON
    polygonSides: 8
    radiusRatio: 0.3
''';

      final face = YamlCodec.decode(yaml);
      final element = face.elements.first as ShapeElement;

      expect(element.shapeType, ShapeType.polygon);
      expect(element.polygonSides, 8);
      expect(element.radiusRatio, 0.3);

      final reencoded = YamlCodec.encode(face);
      expect(reencoded, contains('shapeType: POLYGON'));
      expect(reencoded, contains('polygonSides: 8'));
    });

    testWidgets('renders POLYGON shape element without crashing', (
      tester,
    ) async {
      final face = ClockFace(
        id: 'poly_render',
        name: 'Polygon Render',
        author: const Author(name: 'T'),
        elements: [
          const ShapeElement(
            id: 'triangle',
            shapeType: ShapeType.polygon,
            polygonSides: 3,
            radiusRatio: 0.35,
          ),
          const ShapeElement(
            id: 'octagon',
            shapeType: ShapeType.polygon,
            polygonSides: 8,
            radiusRatio: 0.45,
          ),
        ],
      );

      await tester.pumpWidget(
        harness(FaceView(face: face, snapshot: ClockSnapshot.preview())),
      );
      await tester.pump();

      expect(tester.takeException(), isNull);
    });
  });
}
