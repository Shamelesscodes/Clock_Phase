import 'package:flutter_test/flutter_test.dart';
import 'package:openclock/render/burn_in.dart';

/// A fixed instant so every expectation below is deterministic.
DateTime at(int millis) => DateTime.fromMillisecondsSinceEpoch(millis);

void main() {
  group('BurnInStrength', () {
    test('scales travel linearly and clamps outside 0-1', () {
      expect(BurnInStrength.shiftDpFor(0), 0);
      expect(BurnInStrength.shiftDpFor(0.5), BurnInStrength.maxShiftDp / 2);
      expect(BurnInStrength.shiftDpFor(1), BurnInStrength.maxShiftDp);
      expect(BurnInStrength.shiftDpFor(9), BurnInStrength.maxShiftDp);
      expect(BurnInStrength.shiftDpFor(-3), 0);
    });

    test('moves more often as strength rises', () {
      final gentle = BurnInStrength.intervalFor(0.0);
      final mid = BurnInStrength.intervalFor(0.5);
      final strong = BurnInStrength.intervalFor(1.0);

      expect(gentle, BurnInStrength.slowestInterval);
      expect(strong, BurnInStrength.fastestInterval);
      expect(mid, greaterThan(strong));
      expect(mid, lessThan(gentle));
    });

    test('treats only a near-zero value as off', () {
      expect(BurnInStrength.isOff(0), isTrue);
      expect(BurnInStrength.isOff(0.0005), isTrue);
      expect(BurnInStrength.isOff(0.05), isFalse);
    });

    test('describes itself in terms a user can check', () {
      expect(BurnInStrength.describe(0), contains('Off'));
      expect(BurnInStrength.describe(1), contains('±20 dp'));
      expect(BurnInStrength.describe(1), contains('minute'));
      expect(BurnInStrength.label(0), 'Off');
      expect(BurnInStrength.label(1), 'Strong');
    });
  });

  group('BurnInEngine.stateAt', () {
    test('does nothing when protection is off', () {
      final state = BurnInEngine.stateAt(
        now: at(123456789),
        strength: 0,
        mode: BurnInMode.hybrid,
      );
      expect(state.offset, Offset.zero);
      expect(state.dimming, isFalse);
      expect(state.gridPhase, 0);
      expect(state.dimStrength, 0);
    });

    test('walks the four corners in order as time advances', () {
      const strength = 1.0;
      final period = BurnInStrength.intervalFor(strength).inMilliseconds;
      final shift = BurnInStrength.shiftDpFor(strength);

      Offset offsetAtStep(int step) => BurnInEngine.stateAt(
        now: at(step * period),
        strength: strength,
        mode: BurnInMode.positionShift,
      ).offset;

      expect(offsetAtStep(0), Offset(shift, shift));
      expect(offsetAtStep(1), Offset(-shift, shift));
      expect(offsetAtStep(2), Offset(-shift, -shift));
      expect(offsetAtStep(3), Offset(shift, -shift));
      // The cycle repeats, so no pixel is favored over a long session.
      expect(offsetAtStep(4), offsetAtStep(0));
    });

    test('holds a position for the whole interval', () {
      const strength = 0.5;
      final period = BurnInStrength.intervalFor(strength).inMilliseconds;

      final start = BurnInEngine.stateAt(
        now: at(period),
        strength: strength,
        mode: BurnInMode.positionShift,
      );
      final justBeforeNext = BurnInEngine.stateAt(
        now: at(period * 2 - 1),
        strength: strength,
        mode: BurnInMode.positionShift,
      );
      expect(start.offset, justBeforeNext.offset);
    });

    test('travel grows with strength', () {
      double travelAt(double strength) => BurnInEngine.stateAt(
        now: at(0),
        strength: strength,
        mode: BurnInMode.positionShift,
      ).offset.dx.abs();

      expect(travelAt(0.25), lessThan(travelAt(0.5)));
      expect(travelAt(0.5), lessThan(travelAt(1.0)));
    });

    test('hybrid halves the travel because dimming carries the load', () {
      final positionOnly = BurnInEngine.stateAt(
        now: at(0),
        strength: 1.0,
        mode: BurnInMode.positionShift,
      );
      final hybrid = BurnInEngine.stateAt(
        now: at(0),
        strength: 1.0,
        mode: BurnInMode.hybrid,
      );
      expect(hybrid.offset.dx.abs(), positionOnly.offset.dx.abs() / 2);
      expect(hybrid.dimming, isTrue);
    });

    test('pixel dimming does not move anything', () {
      final state = BurnInEngine.stateAt(
        now: at(999999),
        strength: 1.0,
        mode: BurnInMode.pixelDimming,
      );
      expect(state.offset, Offset.zero);
      expect(state.dimming, isTrue);
      expect(state.dimStrength, 1.0);
    });

    test('mask opacity follows the same strength dial', () {
      expect(
        BurnInEngine.stateAt(
          now: at(0),
          strength: 0.4,
          mode: BurnInMode.pixelDimming,
        ).dimStrength,
        closeTo(0.4, 1e-9),
      );
      // Modes without dimming never ask for a mask.
      expect(
        BurnInEngine.stateAt(
          now: at(0),
          strength: 1.0,
          mode: BurnInMode.positionShift,
        ).dimStrength,
        0.0,
      );
    });

    test('grid cycles all four phases at one-minute intervals', () {
      const minute = 60000;
      int phaseAt(int millis) => BurnInEngine.stateAt(
        now: at(millis),
        strength: 0.5,
        mode: BurnInMode.pixelDimming,
      ).gridPhase;

      expect(phaseAt(0), 0);
      expect(phaseAt(minute - 1), 0);
      expect(phaseAt(minute), 1);
      expect(phaseAt(minute * 2), 2);
      expect(phaseAt(minute * 3), 3);
      expect(phaseAt(minute * 4), 0);
    });
  });

  group('BurnInEngine.untilNextChange', () {
    test('is effectively never when protection is off', () {
      final wait = BurnInEngine.untilNextChange(
        now: at(0),
        strength: 0,
        mode: BurnInMode.hybrid,
      );
      expect(wait.inDays, greaterThan(100));
    });

    test('counts down to the next position shift', () {
      const strength = 0.5;
      final period = BurnInStrength.intervalFor(strength).inMilliseconds;
      final wait = BurnInEngine.untilNextChange(
        now: at(period + 1000),
        strength: strength,
        mode: BurnInMode.positionShift,
      );
      expect(wait.inMilliseconds, period - 1000);
    });

    test('hybrid wakes for whichever change comes first', () {
      // At full strength the shift period is 60 s and the grid flip is 60 s,
      // so the wake is a minute either way; at lower strength the grid flip is
      // always the nearer event.
      final wait = BurnInEngine.untilNextChange(
        now: at(0),
        strength: 0.5,
        mode: BurnInMode.hybrid,
      );
      expect(wait.inSeconds, 60);
    });

    test('never returns a non-positive delay', () {
      for (final millis in [0, 1, 59999, 60000, 120000]) {
        for (final strength in [0.1, 0.5, 1.0]) {
          final wait = BurnInEngine.untilNextChange(
            now: at(millis),
            strength: strength,
            mode: BurnInMode.hybrid,
          );
          expect(
            wait.inMilliseconds,
            greaterThan(0),
            reason: 'at t=$millis strength=$strength',
          );
        }
      }
    });
  });

  group('mode capabilities', () {
    test('report which defenses they apply', () {
      expect(BurnInMode.positionShift.shiftsPosition, isTrue);
      expect(BurnInMode.positionShift.dimsPixels, isFalse);

      expect(BurnInMode.pixelDimming.shiftsPosition, isFalse);
      expect(BurnInMode.pixelDimming.dimsPixels, isTrue);

      expect(BurnInMode.hybrid.shiftsPosition, isTrue);
      expect(BurnInMode.hybrid.dimsPixels, isTrue);
    });
  });

  group('PixelDimmingPainter', () {
    test('sizes a cell to one physical pixel', () {
      // The bug this guards: a cell sized in logical pixels covered 2-3 device
      // pixels, producing a visible screen door instead of resting alternate
      // sub-pixels.
      expect(
        const PixelDimmingPainter(gridPhase: 0, devicePixelRatio: 3.0).cellSize,
        closeTo(1 / 3, 1e-9),
      );
      expect(
        const PixelDimmingPainter(gridPhase: 0, devicePixelRatio: 1.0).cellSize,
        1.0,
      );
    });

    test('survives a nonsense pixel ratio rather than dividing by zero', () {
      expect(
        const PixelDimmingPainter(gridPhase: 0, devicePixelRatio: 0).cellSize,
        1.0,
      );
    });

    test('repaints when phase, density, or strength changes', () {
      const base = PixelDimmingPainter(gridPhase: 0, devicePixelRatio: 2);
      expect(
        base.shouldRepaint(
          const PixelDimmingPainter(gridPhase: 1, devicePixelRatio: 2),
        ),
        isTrue,
      );
      expect(
        base.shouldRepaint(
          const PixelDimmingPainter(gridPhase: 0, devicePixelRatio: 3),
        ),
        isTrue,
      );
      expect(
        base.shouldRepaint(
          const PixelDimmingPainter(
            gridPhase: 0,
            devicePixelRatio: 2,
            strength: 0.5,
          ),
        ),
        isTrue,
      );
      expect(
        base.shouldRepaint(
          const PixelDimmingPainter(gridPhase: 0, devicePixelRatio: 2),
        ),
        isFalse,
      );
    });
  });
}
