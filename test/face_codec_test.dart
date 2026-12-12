import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:openclock/data/face_codec.dart';
import 'package:openclock/data/yaml_codec.dart';
import 'package:openclock/data/local/builtin_faces.dart';
import 'package:openclock/domain/clock_element.dart';
import 'package:openclock/domain/clock_face.dart';

void main() {
  group('parseColorHex', () {
    test('reads the schema forms', () {
      expect(parseColorHex('#4EECD5'), 0xFF4EECD5);
      expect(parseColorHex('4EECD5'), 0xFF4EECD5);
      expect(parseColorHex('#804EECD5'), 0x804EECD5);
      expect(parseColorHex('#F0A'), 0xFFFF00AA);
    });

    test('falls back rather than throwing on garbage', () {
      expect(parseColorHex('not-a-color'), kDefaultAccent);
      expect(parseColorHex(null), kDefaultAccent);
      expect(parseColorHex('#12345'), kDefaultAccent);
      expect(parseColorHex('#ZZZZZZ', fallback: 0xFF000000), 0xFF000000);
    });

    test('round-trips through colorToHex', () {
      expect(colorToHex(0xFF4EECD5), '#4EECD5');
      expect(colorToHex(0x804EECD5), '#804EECD5');
      expect(parseColorHex(colorToHex(0xFF123456)), 0xFF123456);
    });
  });

  group('FaceCodec', () {
    test('decodes every element type with its schema tokens', () {
      final face = FaceCodec.decode(
        jsonEncode({
          'schemaVersion': 1,
          'id': 'sample',
          'name': 'Sample',
          'author': {'name': 'Tester', 'id': 't1'},
          'background': {
            'type': 'radial_glow',
            'canvasColor': '#010203',
            'surfaceColor': '#040506',
            'accentGlow': '#070809',
          },
          'elements': [
            {
              'type': 'TIME',
              'id': 'a',
              'x': 0.1,
              'y': 0.2,
              'showSeconds': false,
            },
            {'type': 'DATE', 'id': 'b', 'dateFormat': 'yyyy-MM-dd'},
            {'type': 'TEXT', 'id': 'c', 'text': 'hi', 'letterSpacing': 2.5},
            {'type': 'SHAPE', 'id': 'd', 'shapeType': 'LINE'},
            {'type': 'BATTERY', 'id': 'e', 'showIcon': false},
            {'type': 'ANALOG_HANDS', 'id': 'f', 'secondHandColor': '#FF0000'},
          ],
        }),
      );

      expect(face.elements, hasLength(6));
      expect(face.elements.map((e) => e.kind), [
        ElementKind.time,
        ElementKind.date,
        ElementKind.text,
        ElementKind.shape,
        ElementKind.battery,
        ElementKind.analogHands,
      ]);

      final time = face.elements[0] as TimeElement;
      expect(time.showSeconds, isFalse);
      expect(time.xRatio, closeTo(0.1, 1e-9));

      expect((face.elements[3] as ShapeElement).shapeType, ShapeType.line);
      expect((face.elements[4] as BatteryElement).showIcon, isFalse);
      expect(
        (face.elements[5] as AnalogHandsElement).secondHandColor,
        0xFFFF0000,
      );

      final background = face.background as RadialGlowBackground;
      expect(background.canvasColor, 0xFF010203);
      expect(background.accentGlow, 0xFF070809);
    });

    test('skips unknown element types instead of failing the whole face', () {
      final face = FaceCodec.decode(
        jsonEncode({
          'id': 'x',
          'name': 'X',
          'elements': [
            {'type': 'HOLOGRAM', 'id': 'future'},
            {'type': 'TIME', 'id': 'known'},
          ],
        }),
      );
      expect(face.elements, hasLength(1));
      expect(face.elements.single.id, 'known');
    });

    test('rejects missing required fields and malformed JSON', () {
      expect(
        () => FaceCodec.decode('{"name":"No id"}'),
        throwsA(isA<FaceFormatException>()),
      );
      expect(
        () => FaceCodec.decode('{"id":"a"}'),
        throwsA(isA<FaceFormatException>()),
      );
      expect(
        () => FaceCodec.decode('not json'),
        throwsA(isA<FaceFormatException>()),
      );
      expect(() => FaceCodec.decode('[]'), throwsA(isA<FaceFormatException>()));
    });

    test('rejects a schema version it cannot read', () {
      expect(
        () => FaceCodec.decode('{"schemaVersion":99,"id":"a","name":"b"}'),
        throwsA(isA<FaceFormatException>()),
      );
    });

    test('accepts the legacy bare-string author form', () {
      final face = FaceCodec.decode(
        '{"id":"a","name":"b","author":"Legacy Name"}',
      );
      expect(face.author.name, 'Legacy Name');
    });

    test('encode then decode preserves the design', () {
      const original = ClockFace(
        id: 'rt',
        name: 'Round Trip',
        author: Author(name: 'Tester', id: 'x'),
        background: LinearGradientBackground([0xFF111111, 0xFF222222]),
        elements: [
          TimeElement(id: 't', glowRadius: 12, digitColors: [0xFFAABBCC]),
          TextElement(id: 'x', text: 'hello', letterSpacing: 3),
          ShapeElement(
            id: 's',
            shapeType: ShapeType.rectangle,
            widthRatio: 0.4,
          ),
        ],
        metadata: {'category': 'Test'},
      );

      final decoded = FaceCodec.decode(FaceCodec.encode(original));

      expect(decoded.id, original.id);
      expect(decoded.name, original.name);
      expect(decoded.author.name, 'Tester');
      expect(decoded.metadata['category'], 'Test');
      expect((decoded.background as LinearGradientBackground).colors, [
        0xFF111111,
        0xFF222222,
      ]);

      final time = decoded.elements[0] as TimeElement;
      expect(time.glowRadius, 12);
      expect(time.digitColors, [0xFFAABBCC]);
      expect((decoded.elements[1] as TextElement).letterSpacing, 3);
      expect(
        (decoded.elements[2] as ShapeElement).widthRatio,
        closeTo(0.4, 1e-9),
      );
    });

    test('preserves layer flags only when they are non-default', () {
      const visible = TextElement(id: 'v', text: 'a');
      const hidden = TextElement(
        id: 'h',
        text: 'a',
        visible: false,
        locked: true,
      );

      expect(visible.toJson().containsKey('visible'), isFalse);
      expect(hidden.toJson()['visible'], false);
      expect(hidden.toJson()['locked'], true);

      final decoded = FaceCodec.decode(
        jsonEncode({
          'id': 'a',
          'name': 'b',
          'elements': [hidden.toJson()],
        }),
      );
      expect(decoded.elements.single.visible, isFalse);
      expect(decoded.elements.single.locked, isTrue);
    });
  });

  group('bundled faces', () {
    test('every declared built-in parses and is well formed', () {
      for (final id in BuiltInFaces.ids) {
        // Either bundled form: the loader reads both, so the test has to too.
        final file = BuiltInFaces.extensions
            .map((e) => File('assets/faces/$id$e'))
            .firstWhere(
              (f) => f.existsSync(),
              orElse: () => File('assets/faces/$id.json'),
            );
        expect(file.existsSync(), isTrue, reason: 'missing asset for $id');

        final face = YamlCodec.decode(file.readAsStringSync());
        expect(face.id, id, reason: '$id declares a mismatched id');
        expect(face.name, isNotEmpty);
        expect(face.elements, isNotEmpty, reason: '$id has no elements');
        expect(
          face.metadata['builtIn'],
          'true',
          reason: '$id is not flagged built-in',
        );

        for (final element in face.elements) {
          expect(element.xRatio, inInclusiveRange(0.0, 1.0));
          expect(element.yRatio, inInclusiveRange(0.0, 1.0));
          expect(element.opacity, inInclusiveRange(0.0, 1.0));
        }
      }
    });

    test('the asset list matches what is on disk', () {
      final onDisk = Directory('assets/faces')
          .listSync()
          .whereType<File>()
          .where((f) => BuiltInFaces.extensions.any(f.path.endsWith))
          .map((f) {
            var name = f.uri.pathSegments.last;
            for (final extension in BuiltInFaces.extensions) {
              name = name.replaceAll(extension, '');
            }
            return name;
          })
          .toSet();
      expect(onDisk, BuiltInFaces.ids.toSet());
    });
  });

  group('needsSecondTicks', () {
    test('is false when nothing on the face moves per second', () {
      const face = ClockFace(
        id: 'a',
        name: 'b',
        author: Author(name: 'c'),
        elements: [TimeElement(id: 't', showSeconds: false)],
      );
      expect(face.needsSecondTicks, isFalse);
    });

    test('is true for a seconds readout or a second hand', () {
      const digital = ClockFace(
        id: 'a',
        name: 'b',
        author: Author(name: 'c'),
        elements: [TimeElement(id: 't', showSeconds: true)],
      );
      const analog = ClockFace(
        id: 'a',
        name: 'b',
        author: Author(name: 'c'),
        elements: [AnalogHandsElement(id: 'h', showSeconds: true)],
      );
      expect(digital.needsSecondTicks, isTrue);
      expect(analog.needsSecondTicks, isTrue);
    });

    test('ignores hidden elements', () {
      const face = ClockFace(
        id: 'a',
        name: 'b',
        author: Author(name: 'c'),
        elements: [TimeElement(id: 't', showSeconds: true, visible: false)],
      );
      expect(face.needsSecondTicks, isFalse);
    });
  });
}
