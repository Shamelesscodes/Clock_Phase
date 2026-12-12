import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:openclock/data/face_validator.dart';
import 'package:openclock/domain/clock_element.dart';
import 'package:openclock/domain/clock_face.dart';

ClockFace faceWith(List<ClockElement> elements) => ClockFace(
  id: 'id',
  name: 'Name',
  author: const Author(name: 'Tester'),
  elements: elements,
);

void main() {
  group('FaceValidator.validate', () {
    test('accepts a well-formed face', () {
      final result = FaceValidator.validate(
        faceWith(const [TimeElement(id: 't'), DateElement(id: 'd')]),
      );
      expect(result.isValid, isTrue);
      expect(result.errors, isEmpty);
    });

    test('requires id, name, and author', () {
      expect(
        FaceValidator.validate(
          const ClockFace(
            id: '',
            name: 'n',
            author: Author(name: 'a'),
          ),
        ).isValid,
        isFalse,
      );
      expect(
        FaceValidator.validate(
          const ClockFace(
            id: 'i',
            name: '   ',
            author: Author(name: 'a'),
          ),
        ).isValid,
        isFalse,
      );
      expect(
        FaceValidator.validate(
          const ClockFace(
            id: 'i',
            name: 'n',
            author: Author(name: ''),
          ),
        ).isValid,
        isFalse,
      );
    });

    test('caps element count', () {
      final tooMany = List.generate(
        FaceValidator.maxElementCount + 1,
        (i) => TextElement(id: 't$i', text: 'x'),
      );
      final result = FaceValidator.validate(faceWith(tooMany));
      expect(result.isValid, isFalse);
      expect(result.errors.first, contains('exceeds'));
    });

    test('rejects out-of-range geometry', () {
      final result = FaceValidator.validate(
        faceWith(const [
          TimeElement(id: 't', xRatio: 1.4, yRatio: -0.2, opacity: 3),
        ]),
      );
      expect(result.isValid, isFalse);
      expect(result.errors, hasLength(3));
    });

    test('rejects NaN positions', () {
      final result = FaceValidator.validate(
        faceWith([TimeElement(id: 't', xRatio: double.nan)]),
      );
      expect(result.isValid, isFalse);
    });

    test('caps long strings on every text-bearing element', () {
      final long = 'x' * (FaceValidator.maxStringLength + 1);
      expect(
        FaceValidator.validate(
          faceWith([TextElement(id: 't', text: long)]),
        ).isValid,
        isFalse,
      );
      expect(
        FaceValidator.validate(
          faceWith([DateElement(id: 'd', dateFormat: long)]),
        ).isValid,
        isFalse,
      );
      expect(
        FaceValidator.validate(
          faceWith([TimeElement(id: 'm', format24h: long)]),
        ).isValid,
        isFalse,
      );
    });
  });

  group('FaceValidator.validateJson', () {
    test('rejects an empty payload', () {
      expect(FaceValidator.validateJson('   ').isValid, isFalse);
    });

    test('rejects an oversized payload before parsing it', () {
      // Deliberately not valid JSON: the size guard must trip first, proving
      // the decoder never sees an oversized document.
      final huge = 'x' * (FaceValidator.maxDesignBytes + 1);
      final result = FaceValidator.validateJson(huge);
      expect(result.isValid, isFalse);
      expect(result.errors.single, contains('safety limit'));
    });

    test('reports malformed JSON as a validation failure, not a crash', () {
      final result = FaceValidator.validateJson('{"id": ');
      expect(result.isValid, isFalse);
      expect(result.errors.single, contains('Malformed'));
    });

    test('accepts a valid serialized face', () {
      final json = jsonEncode(faceWith(const [TimeElement(id: 't')]).toJson());
      expect(FaceValidator.validateJson(json).isValid, isTrue);
    });
  });

  group('FaceValidator.sanitize', () {
    test('clamps geometry instead of discarding the face', () {
      final sanitized = FaceValidator.sanitize(
        faceWith(const [
          TimeElement(id: 't', xRatio: 5, yRatio: -3, opacity: 9),
        ]),
      );
      final element = sanitized.elements.single;
      expect(element.xRatio, 1.0);
      expect(element.yRatio, 0.0);
      expect(element.opacity, 1.0);
      expect(FaceValidator.validate(sanitized).isValid, isTrue);
    });

    test('truncates the element list and the name to their caps', () {
      final sanitized = FaceValidator.sanitize(
        ClockFace(
          id: 'i',
          name: 'n' * 900,
          author: const Author(name: 'a'),
          elements: List.generate(
            FaceValidator.maxElementCount + 30,
            (i) => TextElement(id: 't$i', text: 'x'),
          ),
        ),
      );
      expect(sanitized.elements, hasLength(FaceValidator.maxElementCount));
      expect(sanitized.name.length, FaceValidator.maxStringLength);
      expect(FaceValidator.validate(sanitized).isValid, isTrue);
    });

    test('preserves element subtypes and their properties', () {
      final sanitized = FaceValidator.sanitize(
        faceWith(const [
          AnalogHandsElement(id: 'a', xRatio: 2, secondHandColor: 0xFF00FF00),
        ]),
      );
      final element = sanitized.elements.single;
      expect(element, isA<AnalogHandsElement>());
      expect((element as AnalogHandsElement).secondHandColor, 0xFF00FF00);
    });
  });

  test('isValidHexColor matches only the schema forms', () {
    expect(FaceValidator.isValidHexColor('#4EECD5'), isTrue);
    expect(FaceValidator.isValidHexColor('#804EECD5'), isTrue);
    expect(FaceValidator.isValidHexColor('4EECD5'), isFalse);
    expect(FaceValidator.isValidHexColor('#FFF'), isFalse);
    expect(FaceValidator.isValidHexColor('#GGGGGG'), isFalse);
  });
}
