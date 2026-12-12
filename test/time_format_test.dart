import 'package:flutter_test/flutter_test.dart';
import 'package:openclock/data/face_codec.dart';
import 'package:openclock/domain/clock_element.dart';

void main() {
  group('TimeElement.resolvePattern', () {
    test('system mode follows the app-wide preference', () {
      const element = TimeElement(id: 't', showSeconds: false);

      expect(element.resolvePattern(systemIs24Hour: true), 'HH:mm');
      expect(element.resolvePattern(systemIs24Hour: false), 'hh:mm a');
    });

    test('an explicit mode overrides the app-wide preference', () {
      const twelve = TimeElement(
        id: 't',
        formatMode: TimeFormatMode.hour12,
        showSeconds: false,
      );
      const twentyFour = TimeElement(
        id: 't',
        formatMode: TimeFormatMode.hour24,
        showSeconds: false,
      );

      // The whole point: a 12-hour face stays 12-hour even when the app is
      // set to 24-hour, which the old two-pattern arrangement could not do.
      expect(twelve.resolvePattern(systemIs24Hour: true), 'hh:mm a');
      expect(twentyFour.resolvePattern(systemIs24Hour: false), 'HH:mm');
    });

    test('AM/PM can be turned off in 12-hour mode', () {
      const element = TimeElement(
        id: 't',
        formatMode: TimeFormatMode.hour12,
        showAmPm: false,
        showSeconds: false,
      );
      expect(element.resolvePattern(systemIs24Hour: false), 'hh:mm');
    });

    test('AM/PM is present by default', () {
      const element = TimeElement(id: 't', formatMode: TimeFormatMode.hour12);
      expect(element.resolvePattern(systemIs24Hour: false), contains('a'));
    });

    test('the AM/PM toggle is inert in 24-hour mode', () {
      const withAmPm = TimeElement(
        id: 't',
        formatMode: TimeFormatMode.hour24,
        showAmPm: true,
        showSeconds: false,
      );
      expect(withAmPm.resolvePattern(systemIs24Hour: false), 'HH:mm');
    });

    test('seconds are added and removed by the toggle', () {
      const withSeconds = TimeElement(
        id: 't',
        formatMode: TimeFormatMode.hour24,
      );
      const without = TimeElement(
        id: 't',
        formatMode: TimeFormatMode.hour24,
        showSeconds: false,
      );

      expect(withSeconds.resolvePattern(systemIs24Hour: true), 'HH:mm:ss');
      expect(without.resolvePattern(systemIs24Hour: true), 'HH:mm');
    });

    test('an unpadded hour pattern survives the round trip', () {
      const element = TimeElement(
        id: 't',
        format12h: 'h:mm:ss a',
        formatMode: TimeFormatMode.hour12,
        showSeconds: false,
      );
      expect(element.resolvePattern(systemIs24Hour: false), 'h:mm a');
    });
  });

  group('serialization', () {
    test('format mode and AM/PM round-trip', () {
      const original = TimeElement(
        id: 't',
        formatMode: TimeFormatMode.hour12,
        showAmPm: false,
      );
      final json = original.toJson();
      expect(json['formatMode'], 'HOUR_12');
      expect(json['showAmPm'], false);

      final decoded =
          FaceCodec.decode(
                '{"id":"a","name":"b","elements":[${_encode(json)}]}',
              ).elements.single
              as TimeElement;
      expect(decoded.formatMode, TimeFormatMode.hour12);
      expect(decoded.showAmPm, isFalse);
    });

    test('a face without the field defaults to following the system', () {
      final decoded =
          FaceCodec.decode(
                '{"id":"a","name":"b","elements":[{"type":"TIME","id":"t"}]}',
              ).elements.single
              as TimeElement;
      expect(decoded.formatMode, TimeFormatMode.system);
      expect(decoded.showAmPm, isTrue);
    });
  });

  group('font tokens', () {
    test('the added families round-trip', () {
      for (final family in ClockFontFamily.values) {
        expect(familyFromToken(familyToken(family)), family);
      }
    });

    test('the added weights round-trip', () {
      for (final weight in ClockFontWeight.values) {
        expect(weightFromToken(weightToken(weight)), weight);
      }
    });

    test('an unknown family falls back rather than throwing', () {
      expect(familyFromToken('HOLOGRAPHIC'), ClockFontFamily.sansSerif);
      expect(weightFromToken('ULTRA'), ClockFontWeight.normal);
      expect(timeModeFromToken('SUNDIAL'), TimeFormatMode.system);
    });

    test('every family has a picker label', () {
      for (final family in ClockFontFamily.values) {
        expect(familyLabels[family], isNotNull, reason: '$family');
      }
    });
  });
}

/// Minimal JSON encoder for the single-element fixtures above.
String _encode(Map<String, Object?> map) {
  final parts = map.entries.map((e) {
    final v = e.value;
    final encoded = switch (v) {
      String() => '"$v"',
      bool() || num() => '$v',
      List() => '[${v.map((i) => '"$i"').join(',')}]',
      _ => 'null',
    };
    return '"${e.key}":$encoded';
  });
  return '{${parts.join(',')}}';
}
