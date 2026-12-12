import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:openclock/data/face_validator.dart';
import 'package:openclock/data/local/builtin_faces.dart';
import 'package:openclock/domain/clock_element.dart';
import 'package:openclock/domain/clock_face.dart';
import 'package:openclock/domain/evaluation_context.dart';
import 'package:openclock/domain/expression_evaluator.dart';
import 'package:openclock/domain/path_data.dart';
import 'package:openclock/render/face_painter.dart';

const _segments = ['a', 'b', 'c', 'd', 'e', 'f', 'g'];

/// The lit set for each digit, in the conventional naming. Written out rather
/// than derived, so this is a reference to check the generator against rather
/// than a restatement of it.
const _expected = {
  0: 'abcdef',
  1: 'bc',
  2: 'abdeg',
  3: 'abcdg',
  4: 'bcfg',
  5: 'acdfg',
  6: 'acdefg',
  7: 'abc',
  8: 'abcdefg',
  9: 'abcdfg',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ClockFace face;

  setUpAll(() async {
    face = (await BuiltInFaces.byId('bubble_segment'))!;
  });

  ClockElement element(String id) =>
      face.elements.firstWhere((e) => e.id == id);

  EvaluationContext contextAt({
    required int hour,
    int minute = 41,
    required bool is24Hour,
    int battery = 87,
    bool charging = false,
    Size canvas = const Size(1357, 1080),
  }) => EvaluationContext(
    snapshot: ClockSnapshot(
      now: DateTime(2026, 1, 9, hour, minute),
      batteryPercent: battery,
      isCharging: charging,
    ),
    canvas: canvas,
    is24Hour: is24Hour,
    variables: face.variables,
  );

  double? evaluate(String id, String property, EvaluationContext context) {
    final expression = element(id).propertyBindings[property];
    return expression == null
        ? null
        : ExpressionEvaluator.evaluate(expression, context);
  }

  /// Whether [id] is drawn at [hour]:[minute], as the painter decides it.
  bool shown(
    String id, {
    required int hour,
    int minute = 41,
    required bool is24Hour,
    int battery = 87,
    bool charging = false,
  }) {
    final visible = evaluate(
      id,
      'visible',
      contextAt(
        hour: hour,
        minute: minute,
        is24Hour: is24Hour,
        battery: battery,
        charging: charging,
      ),
    );
    return visible == null ? element(id).visible : visible > 0.0;
  }

  /// The segments lit on digit [cell] at the given time.
  String litOn(
    String cell, {
    required int hour,
    int minute = 41,
    required bool is24Hour,
  }) => [
    for (final segment in _segments)
      if (shown(
        'lit_${cell}_$segment',
        hour: hour,
        minute: minute,
        is24Hour: is24Hour,
      ))
        segment,
  ].join();

  test('it ships, is a built-in, and passes the validator', () {
    expect(face.name, 'Bubble Segment');
    expect(face.metadata['builtIn'], 'true');
    // Once a minute is enough: nothing on this face moves between minutes.
    expect(face.needsSecondTicks, isFalse);

    final result = FaceValidator.validate(face);
    expect(result.isValid, isTrue, reason: result.errors.join('\n'));
    expect(result.warnings, isEmpty);
  });

  test('every binding evaluates', () {
    final context = contextAt(hour: 9, is24Hour: false);
    final names = face.variables.keys.toSet();
    for (final e in face.elements) {
      for (final MapEntry(:key, :value) in e.propertyBindings.entries) {
        expect(
          ExpressionEvaluator.validate(value, variables: names),
          isNull,
          reason: '${e.id}.$key',
        );
        expect(
          ExpressionEvaluator.evaluate(value, context),
          isNotNull,
          reason: '${e.id}.$key',
        );
      }
    }
  });

  test('every outline, clip and cut parses', () {
    for (final shape in face.elements.whereType<ShapeElement>()) {
      for (final source in [shape.pathData, shape.clipPath, shape.cutPath]) {
        if (source.isEmpty) continue;
        expect(
          PathData.validate(source, library: face.paths),
          isNull,
          reason: shape.id,
        );
      }
    }
  });

  test('each digit is a ghost and seven segments, all cut by the rules', () {
    for (final digit in ['h1', 'h2', 'm1', 'm2']) {
      final ghost = element('ghost_$digit') as ShapeElement;
      expect(ghost.shapeType, ShapeType.path);
      expect(ghost.pathData, '@rings');
      expect(ghost.cutPath, '@rules');
      expect(ghost.opacity, 0.17);

      for (final segment in _segments) {
        final lit = element('lit_${digit}_$segment') as ShapeElement;
        expect(lit.shapeType, ShapeType.path);
        expect(lit.clipPath, isNotEmpty);
        // Every piece is cut by the same rules, so a join between two
        // segments is always a gap.
        expect(
          PathData.parse(lit.cutPath, library: face.paths).length,
          greaterThanOrEqualTo(
            PathData.parse('@rules', library: face.paths).length,
          ),
          reason: lit.id,
        );
        expect(lit.propertyBindings, contains('visible'));
        // Zero on both selects square, aspect-stable bounds.
        expect(lit.widthRatio, 0.0);
        expect(lit.heightRatio, 0.0);
      }
    }
    // Only the first digit's ghost ever goes away.
    for (final digit in ['h2', 'm1', 'm2']) {
      expect(
        element('ghost_$digit').propertyBindings,
        isNot(contains('visible')),
      );
    }
  });

  test('the digits shrink to fit whichever axis runs out first', () {
    // Mirrors tool/gen_bubble_segment.py. Two overlapping rings are 2 * R_OUT
    // of a full cell wide.
    const inkWidth = 1.1163; // of a half-cell
    const inkHeight = 1.92; // of a half-cell: INK_H of a full cell
    const outermost = 2.10; // half-cells from centre

    for (final canvas in [
      const Size(1357, 1080),
      const Size(2340, 1080),
      const Size(1080, 2340),
      const Size(760, 470),
    ]) {
      final context = contextAt(hour: 9, is24Hour: true, canvas: canvas);
      final halfCell =
          evaluate('lit_h1_a', 'radiusRatio', context)! * canvas.shortestSide;

      expect(
        2 * outermost * halfCell + inkWidth * halfCell,
        lessThan(canvas.width * 0.92),
        reason: 'four digits run off a ${canvas.width}x${canvas.height} canvas',
      );
      expect(
        inkHeight * halfCell,
        lessThan(canvas.height * 0.98),
        reason: 'digits are too tall on ${canvas.width}x${canvas.height}',
      );

      final pitch =
          (evaluate('lit_h2_a', 'x', context)! -
              evaluate('lit_h1_a', 'x', context)!) *
          canvas.width;
      expect(
        pitch,
        greaterThan(inkWidth * halfCell * 1.05),
        reason: 'digits collide on ${canvas.width}x${canvas.height}',
      );
    }
  });

  group('the bound expressions light the right segments', () {
    for (final entry in _expected.entries) {
      test('digit ${entry.key} lights ${entry.value}', () {
        expect(
          litOn('m2', hour: 9, minute: entry.key, is24Hour: true),
          entry.value,
        );
        // The tens of the minute only runs to 5; the hour covers the rest.
        if (entry.key <= 5) {
          expect(
            litOn('m1', hour: 9, minute: entry.key * 10, is24Hour: true),
            entry.value,
          );
        }
      });
    }
  });

  group('the hour follows the 12/24-hour setting', () {
    test('a 24-hour clock keeps its leading zero', () {
      expect(shown('ghost_h1', hour: 9, is24Hour: true), isTrue);
      expect(litOn('h1', hour: 9, is24Hour: true), _expected[0]);
      expect(litOn('h2', hour: 9, is24Hour: true), _expected[9]);
      expect(litOn('h1', hour: 0, is24Hour: true), _expected[0]);
      expect(litOn('h2', hour: 0, is24Hour: true), _expected[0]);
    });

    test('a 24-hour clock reads the whole hour', () {
      expect(litOn('h1', hour: 21, is24Hour: true), _expected[2]);
      expect(litOn('h2', hour: 21, is24Hour: true), _expected[1]);
    });

    test('a 12-hour clock drops the first digit, ghost and all', () {
      for (final hour in [1, 9, 13, 21]) {
        expect(shown('ghost_h1', hour: hour, is24Hour: false), isFalse);
        expect(litOn('h1', hour: hour, is24Hour: false), '', reason: '$hour');
      }
      expect(litOn('h2', hour: 21, is24Hour: false), _expected[9]);
      expect(litOn('h2', hour: 13, is24Hour: false), _expected[1]);
    });

    test('a 12-hour clock shows a two-figure hour in full', () {
      for (final hour in [0, 10, 11, 12, 22, 23]) {
        expect(shown('ghost_h1', hour: hour, is24Hour: false), isTrue);
        expect(
          litOn('h1', hour: hour, is24Hour: false),
          _expected[1],
          reason: '$hour',
        );
      }
      expect(litOn('h2', hour: 0, is24Hour: false), _expected[2]); // 12 AM
      expect(litOn('h2', hour: 23, is24Hour: false), _expected[1]); // 11 PM
    });

    test('AM/PM shows only on a 12-hour clock', () {
      expect(shown('meridiem_a', hour: 9, is24Hour: false), isTrue);
      expect(shown('meridiem_p', hour: 9, is24Hour: false), isFalse);
      expect(shown('meridiem_p', hour: 21, is24Hour: false), isTrue);
      expect(shown('meridiem_m', hour: 21, is24Hour: false), isTrue);

      for (final id in ['meridiem_a', 'meridiem_p', 'meridiem_m']) {
        expect(shown(id, hour: 9, is24Hour: true), isFalse, reason: id);
        expect(shown(id, hour: 21, is24Hour: true), isFalse, reason: id);
      }
    });
  });

  group('the charge reads in figures', () {
    String figures(int battery) {
      final out = StringBuffer();
      for (final slot in ['hundreds', 'tens', 'ones']) {
        final on = [
          for (final segment in _segments)
            if (shown(
              'charge_${slot}_$segment',
              hour: 9,
              is24Hour: true,
              battery: battery,
            ))
              segment,
        ].join();
        if (on.isEmpty) continue;
        out.write(_expected.entries.firstWhere((e) => e.value == on).key);
      }
      return out.toString();
    }

    test('one, two and three figures', () {
      expect(figures(5), '5');
      expect(figures(87), '87');
      expect(figures(100), '100');
    });

    test('the bolt shows only while charging', () {
      expect(shown('battery_bolt', hour: 9, is24Hour: true), isFalse);
      expect(
        shown('battery_bolt', hour: 9, is24Hour: true, charging: true),
        isTrue,
      );
    });
  });
}
