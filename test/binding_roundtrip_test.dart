import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:openclock/data/face_codec.dart';
import 'package:openclock/data/yaml_codec.dart';
import 'package:openclock/domain/clock_element.dart';
import 'package:openclock/domain/clock_face.dart';

/// Every property the decoder will accept an `=expression` for, paired with an
/// element that can carry it.
///
/// The decoder's list is the contract; this mirrors it deliberately rather
/// than importing it, so adding a bindable key without teaching the encoder to
/// write it back fails here instead of silently in a saved face.
const _shapeBindings = {
  'x': '=time.minute / 60',
  'y': '=time.hour / 24',
  'visible': '=(time.minuteOnes==3)+(time.minuteOnes==7)',
  'opacity': '=battery.level',
  'rotation': '=time.second * 6',
  'scaleX': '=1 + battery.level',
  'scaleY': '=1 + time.minute / 60',
  'widthRatio': '=time.minute / 120',
  'heightRatio': '=time.hour / 48',
  'strokeWidthDp': '=2 + time.second',
  'radiusRatio': '=battery.level / 4',
};

ClockFace _faceWith(List<ClockElement> elements) => ClockFace(
  id: 'bindings',
  name: 'Bindings',
  author: const Author(name: 'Tester'),
  elements: elements,
);

void main() {
  group('bound properties survive an encode', () {
    for (final entry in _shapeBindings.entries) {
      test('${entry.key} round trips', () {
        final source = _faceWith([
          ShapeElement(
            id: 'shape',
            shapeType: ShapeType.rectangle,
            propertyBindings: {entry.key: entry.value.substring(1).trim()},
          ),
        ]);

        final result = YamlCodec.decode(YamlCodec.encode(source));
        final bindings = result.elements.single.propertyBindings;

        expect(
          bindings.containsKey(entry.key),
          isTrue,
          reason:
              '${entry.key} was dropped by the encoder — it will vanish the '
              'first time the face is saved or the canvas is edited',
        );
        expect(bindings[entry.key], entry.value.substring(1).trim());
      });
    }

    test('activeDotIndex round trips on a dot scale', () {
      final source = _faceWith([
        const DotScaleElement(
          id: 'dots',
          propertyBindings: {'activeDotIndex': 'time.minute / 3'},
        ),
      ]);

      final result = YamlCodec.decode(YamlCodec.encode(source));
      expect(
        result.elements.single.propertyBindings['activeDotIndex'],
        'time.minute / 3',
      );
    });

    test('a hidden layer still encodes as a plain false', () {
      final source = _faceWith([
        const TextElement(id: 't', text: 'hi', visible: false),
      ]);

      final encoded = YamlCodec.encode(source);
      expect(encoded, contains('visible: false'));
      expect(YamlCodec.decode(encoded).elements.single.visible, isFalse);
    });

    test('an ordinary element gains no visible key at all', () {
      final encoded = YamlCodec.encode(
        _faceWith([const TextElement(id: 't', text: 'hi')]),
      );

      // Faces stay byte-identical to their originals unless something was
      // actually changed, which is what keeps a round trip from churning a
      // library of untouched designs.
      expect(encoded, isNot(contains('visible:')));
    });
  });

  test('the seven-segment face survives being saved and reloaded', () {
    // The face this bug was found through: 28 expressions, and losing them
    // turns the display into a solid 88:88 with every segment lit.
    final source = YamlCodec.decode(
      File('assets/faces/seven_segment.yaml').readAsStringSync(),
    );

    var face = source;
    // Twice, because the editor re-encodes on every canvas edit — a binding
    // that survives one pass but not the next is just a slower failure.
    for (var pass = 0; pass < 2; pass++) {
      face = YamlCodec.decode(YamlCodec.encode(face));
    }

    final bound = face.elements.where(
      (e) => e.propertyBindings.containsKey('visible'),
    );
    expect(bound, hasLength(28));

    // The geometry has to come back too, or the segments round trip as empty
    // polygons and the panel goes blank instead of over-lit.
    for (final element in face.elements.whereType<ShapeElement>()) {
      if (element.shapeType != ShapeType.polygon) continue;
      expect(element.points, hasLength(6));
    }
  });

  test('a JSON package keeps its bindings too', () {
    // The `.clock` import path shares this encoder, so it shares the bug.
    final face = YamlCodec.decode(
      File('assets/faces/seven_segment.yaml').readAsStringSync(),
    );

    final reloaded = FaceCodec.fromMap(face.toJson());
    expect(
      reloaded.elements
          .where((e) => e.propertyBindings.containsKey('visible'))
          .length,
      28,
    );
  });
}
