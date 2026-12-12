import 'dart:io';
import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:openclock/data/face_validator.dart';
import 'package:openclock/data/yaml_codec.dart';
import 'package:openclock/domain/clock_element.dart';
import 'package:openclock/domain/evaluation_context.dart';
import 'package:openclock/domain/expression_evaluator.dart';
import 'package:openclock/render/face_painter.dart';

/// Which segments a 7-segment display lights for each digit.
///
/// Written out independently of the generator that produced the face, on
/// purpose: this is the reference the design has to agree with, and a table
/// copied from the thing under test would agree with itself no matter how
/// wrong it was.
const Map<int, String> _expected = {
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

const _segments = ['a', 'b', 'c', 'd', 'e', 'f', 'g'];

void main() {
  final source = File('assets/faces/seven_segment.yaml').readAsStringSync();
  final face = YamlCodec.decode(source);

  test('the document parses and passes the same checks as an import', () {
    expect(FaceValidator.validate(face).errors, isEmpty);
    expect(face.id, 'seven_segment');
  });

  test('every digit has an unlit and a bound layer', () {
    for (final digit in ['h1', 'h2', 'm1', 'm2']) {
      for (final segment in _segments) {
        final ghost = face.elements.where(
          (e) => e.id == 'ghost_${digit}_$segment',
        );
        final lit = face.elements.where((e) => e.id == 'lit_${digit}_$segment');

        expect(ghost, hasLength(1), reason: 'missing ghost_${digit}_$segment');
        expect(lit, hasLength(1), reason: 'missing lit_${digit}_$segment');

        // The unlit layer is always painted — it is what makes the panel read
        // as a panel — and it must never carry a visibility expression.
        expect(ghost.single.propertyBindings.containsKey('visible'), isFalse);
        expect(lit.single.propertyBindings.containsKey('visible'), isTrue);
        expect(ghost.single.opacity, lessThan(lit.single.opacity));
      }
    }
  });

  test('ghost and lit segments occupy exactly the same geometry', () {
    for (final segment in _segments) {
      final ghost =
          face.elements.firstWhere((e) => e.id == 'ghost_m2_$segment')
              as ShapeElement;
      final lit =
          face.elements.firstWhere((e) => e.id == 'lit_m2_$segment')
              as ShapeElement;

      // Any drift and a lit segment would not sit over the unlit one it is
      // meant to replace, which is visible immediately as a double image.
      expect(lit.points, ghost.points);
      expect(lit.xRatio, ghost.xRatio);
      expect(lit.yRatio, ghost.yRatio);
      expect(lit.radiusRatio, ghost.radiusRatio);
      // Position and cell size are expressions now, so agreeing on the static
      // fallbacks is only half the check: the two layers have to resolve to
      // the same place on every canvas as well.
      expect(lit.propertyBindings['x'], ghost.propertyBindings['x']);
      expect(
        lit.propertyBindings['radiusRatio'],
        ghost.propertyBindings['radiusRatio'],
      );
      // Zero on both is what selects square, aspect-stable bounds rather than
      // bounds that stretch with the canvas.
      expect(lit.widthRatio, 0.0);
      expect(lit.heightRatio, 0.0);
    }
  });

  test('the digits shrink to fit whichever axis runs out first', () {
    // The bug this guards: cells sized off the shorter side alone, but spaced
    // across the width. On a dock pane — full height, 58% of the width — four
    // digits sized for the height did not fit and overlapped each other.
    const inkWidth = 0.88; // of a half-cell
    // Mirrors OUTER in tool/gen_seven_segment.py, which is the real source.
    const outermost = 1.7484; // half-cells from centre

    for (final canvas in [
      const Size(1357, 1080), // clock pane beside the widget column
      const Size(2340, 1080), // full bleed
      const Size(1080, 2340), // upright
      const Size(760, 470), // preview card
    ]) {
      final context = EvaluationContext(
        snapshot: ClockSnapshot.preview(),
        canvas: canvas,
      );

      double resolve(String id, String property) =>
          ExpressionEvaluator.evaluate(
            face.elements
                .firstWhere((e) => e.id == id)
                .propertyBindings[property]!,
            context,
          )!;

      final halfCell = resolve('lit_h1_a', 'radiusRatio') * canvas.shortestSide;
      final spanPx = 2 * outermost * halfCell + inkWidth * halfCell;
      final inkHeightPx = 0.94 * 2 * halfCell;

      expect(
        spanPx,
        lessThan(canvas.width * 0.92),
        reason: 'four digits run off a ${canvas.width}x${canvas.height} canvas',
      );
      expect(
        inkHeightPx,
        lessThan(canvas.height * 0.78),
        reason: 'digits are too tall on ${canvas.width}x${canvas.height}',
      );

      // Neighbouring cells must not overlap: the gap between two digit
      // centres has to exceed one digit's ink width.
      final pitch =
          (resolve('lit_h2_a', 'x') - resolve('lit_h1_a', 'x')) * canvas.width;
      expect(pitch, greaterThan(inkWidth * halfCell * 1.15));
    }
  });

  group('the bound expressions light the right segments', () {
    /// Evaluates the minute-ones digit's seven bindings at [value].
    String litAt(int value) {
      // 09:0X — the minute-ones digit reads `value`.
      final context = EvaluationContext(
        snapshot: ClockSnapshot(now: DateTime(2026, 1, 9, 9, value)),
      );

      final on = StringBuffer();
      for (final segment in _segments) {
        final element = face.elements.firstWhere(
          (e) => e.id == 'lit_m2_$segment',
        );
        final result = ExpressionEvaluator.evaluate(
          element.propertyBindings['visible']!,
          context,
        );
        expect(result, isNotNull, reason: 'segment $segment did not evaluate');
        if (result! > 0.0) on.write(segment);
      }
      return on.toString();
    }

    for (final entry in _expected.entries) {
      test('digit ${entry.key} lights ${entry.value}', () {
        expect(litAt(entry.key), entry.value);
      });
    }
  });

  test('each digit cell reads its own field of the clock', () {
    const wanted = {
      'h1': 'time.hourTens',
      'h2': 'time.hourOnes',
      'm1': 'time.minuteTens',
      'm2': 'time.minuteOnes',
    };

    for (final entry in wanted.entries) {
      final element = face.elements.firstWhere(
        (e) => e.id == 'lit_${entry.key}_a',
      );
      final expression = element.propertyBindings['visible']!;
      expect(expression, contains(entry.value));
      // The four cells are otherwise identical, so reading the wrong field is
      // the mistake that would survive every other check here.
      for (final other in wanted.values.where((v) => v != entry.value)) {
        expect(expression, isNot(contains(other)));
      }
    }
  });
}
