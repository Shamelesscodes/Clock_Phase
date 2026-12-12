import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:openclock/domain/app_settings.dart';
import 'package:openclock/domain/evaluation_context.dart';
import 'package:openclock/domain/expression_evaluator.dart';
import 'package:openclock/render/face_painter.dart';

void main() {
  group('dock on charge window', () {
    DateTime at(int hour) => DateTime(2026, 8, 13, hour, 30);

    test('is off unless asked for', () {
      const settings = AppSettings();
      expect(settings.dockOnCharge, isFalse);
      // Even at an hour squarely inside the default window.
      expect(settings.shouldDockAt(at(23)), isFalse);
    });

    test('a window that wraps past midnight covers the night', () {
      const settings = AppSettings(
        dockOnCharge: true,
        dockStartHour: 21,
        dockEndHour: 8,
      );

      // The whole point of the feature: plugging in at bedtime.
      expect(settings.shouldDockAt(at(21)), isTrue);
      expect(settings.shouldDockAt(at(23)), isTrue);
      expect(settings.shouldDockAt(at(0)), isTrue);
      expect(settings.shouldDockAt(at(7)), isTrue);

      // And not during the day, when plugging in means topping up at a desk.
      expect(settings.shouldDockAt(at(8)), isFalse);
      expect(settings.shouldDockAt(at(13)), isFalse);
      expect(settings.shouldDockAt(at(20)), isFalse);
    });

    test('a window inside one day does not wrap', () {
      const settings = AppSettings(
        dockOnCharge: true,
        dockStartHour: 9,
        dockEndHour: 17,
      );

      expect(settings.shouldDockAt(at(9)), isTrue);
      expect(settings.shouldDockAt(at(16)), isTrue);
      expect(settings.shouldDockAt(at(17)), isFalse);
      expect(settings.shouldDockAt(at(2)), isFalse);
    });

    test('equal hours mean always', () {
      const settings = AppSettings(
        dockOnCharge: true,
        dockStartHour: 0,
        dockEndHour: 0,
      );
      for (final hour in [0, 6, 12, 18, 23]) {
        expect(settings.shouldDockAt(at(hour)), isTrue);
      }
    });
  });

  group('dock delay', () {
    test('defaults to opening the moment the cable goes in', () {
      // The behaviour this feature always had, and the right one for a phone
      // going onto a nightstand stand.
      expect(const AppSettings().dockDelayMinutes, 0);
    });

    test('round-trips through copyWith without disturbing the window', () {
      const settings = AppSettings(dockStartHour: 21, dockEndHour: 8);
      final delayed = settings.copyWith(dockDelayMinutes: 15);

      expect(delayed.dockDelayMinutes, 15);
      expect(delayed.dockStartHour, 21);
      expect(delayed.dockEndHour, 8);
      expect(delayed, isNot(settings));
    });

    test('the wait is independent of the window', () {
      // Two separate questions: *whether* this is a docking hour, and *how
      // long* to wait once a cable arrives during one. A delay must not make a
      // plug-in outside the window suddenly qualify.
      const settings = AppSettings(
        dockOnCharge: true,
        dockDelayMinutes: 30,
        dockStartHour: 21,
        dockEndHour: 8,
      );
      expect(settings.shouldDockAt(DateTime(2024, 1, 9, 23)), isTrue);
      expect(settings.shouldDockAt(DateTime(2024, 1, 9, 14)), isFalse);
    });
  });

  group('canvas expression variables', () {
    double? evaluate(String expression, Size canvas) =>
        ExpressionEvaluator.evaluate(
          expression,
          EvaluationContext(snapshot: ClockSnapshot.preview(), canvas: canvas),
        );

    test('report the shape of the canvas being painted', () {
      const landscape = Size(760, 470);
      expect(evaluate('canvas.isLandscape', landscape), 1.0);
      expect(evaluate('canvas.isPortrait', landscape), 0.0);
      expect(evaluate('canvas.width', landscape), 760.0);
      expect(evaluate('canvas.shortestSide', landscape), 470.0);
      expect(evaluate('canvas.aspect', landscape)!, closeTo(1.617, 0.001));

      const portrait = Size(592, 1280);
      expect(evaluate('canvas.isLandscape', portrait), 0.0);
      expect(evaluate('canvas.isPortrait', portrait), 1.0);
      expect(evaluate('canvas.shortestSide', portrait), 592.0);
    });

    test('a square canvas counts as portrait, not both', () {
      const square = Size(500, 500);
      expect(evaluate('canvas.isLandscape', square), 0.0);
      expect(evaluate('canvas.isPortrait', square), 1.0);
    });

    test('they compose into the layout idiom faces use', () {
      // `a + b * canvas.isLandscape` reads as "a upright, a+b on its side",
      // which is how a face expresses two layouts in one document.
      const expression = '0.5 - 0.245 * canvas.isLandscape';
      expect(evaluate(expression, const Size(592, 1280)), closeTo(0.5, 1e-9));
      expect(evaluate(expression, const Size(760, 470)), closeTo(0.255, 1e-9));
    });

    test('a context with no canvas resolves them without throwing', () {
      // Thumbnails and tests build a context before any size is known; the
      // expression must still evaluate rather than blanking the element.
      final context = EvaluationContext(snapshot: ClockSnapshot.preview());
      expect(ExpressionEvaluator.evaluate('canvas.isLandscape', context), 0.0);
      expect(ExpressionEvaluator.evaluate('canvas.aspect', context), 1.0);
    });

    test('they are whitelisted, so a face may name them', () {
      for (final name in [
        'canvas.width',
        'canvas.height',
        'canvas.shortestSide',
        'canvas.aspect',
        'canvas.isLandscape',
        'canvas.isPortrait',
      ]) {
        expect(EvaluationContext.validIdentifiers, contains(name));
        expect(ExpressionEvaluator.validate(name), isNull);
      }
    });
  });
}
