import 'package:flutter_test/flutter_test.dart';
import 'package:openclock/core/time/clock_ticker.dart';
import 'package:openclock/domain/app_settings.dart';

void main() {
  group('ClockTicker boundary scheduling', () {
    test('minute resolution waits out the rest of the minute', () {
      final wait = ClockTicker.untilNextBoundary(
        DateTime(2026, 1, 1, 10, 30, 20, 500),
        TickResolution.minute,
      );
      // 39.5s remain, plus the small overshoot that guarantees the callback
      // observes the new minute rather than the old one.
      expect(wait.inMilliseconds, inInclusiveRange(39500, 39510));
    });

    test('second resolution waits out the rest of the second', () {
      final wait = ClockTicker.untilNextBoundary(
        DateTime(2026, 1, 1, 10, 30, 20, 250),
        TickResolution.second,
      );
      expect(wait.inMilliseconds, inInclusiveRange(750, 760));
    });

    test('never schedules a zero or negative delay', () {
      for (final resolution in TickResolution.values) {
        for (final ms in [0, 1, 999]) {
          final wait = ClockTicker.untilNextBoundary(
            DateTime(2026, 1, 1, 0, 0, 0, ms),
            resolution,
          );
          expect(wait.inMilliseconds, greaterThan(0));
        }
      }
    });

    test('a full minute of wakeups costs 60 ticks, not 3600', () {
      // Walking the schedule forward proves the minute ticker really does
      // wake once per minute rather than polling.
      var now = DateTime(2026, 1, 1, 0, 0, 0, 0);
      var ticks = 0;
      final end = now.add(const Duration(hours: 1));

      while (now.isBefore(end)) {
        now = now.add(
          ClockTicker.untilNextBoundary(now, TickResolution.minute),
        );
        ticks++;
      }
      expect(ticks, 60);
    });
  });

  group('AppSettings night window', () {
    const settings = AppSettings(nightStartHour: 22, nightEndHour: 7);

    test('covers a window that wraps past midnight', () {
      expect(settings.isNightModeActive(DateTime(2026, 1, 1, 23)), isTrue);
      expect(settings.isNightModeActive(DateTime(2026, 1, 1, 2)), isTrue);
      expect(settings.isNightModeActive(DateTime(2026, 1, 1, 6, 59)), isTrue);
    });

    test('is inactive during the day', () {
      expect(settings.isNightModeActive(DateTime(2026, 1, 1, 7)), isFalse);
      expect(settings.isNightModeActive(DateTime(2026, 1, 1, 12)), isFalse);
      expect(settings.isNightModeActive(DateTime(2026, 1, 1, 21, 59)), isFalse);
    });

    test('handles a window that does not wrap', () {
      const daytime = AppSettings(nightStartHour: 9, nightEndHour: 17);
      expect(daytime.isNightModeActive(DateTime(2026, 1, 1, 12)), isTrue);
      expect(daytime.isNightModeActive(DateTime(2026, 1, 1, 20)), isFalse);
    });

    test('respects the always and off triggers', () {
      const always = AppSettings(nightModeTrigger: NightModeTrigger.always);
      const off = AppSettings(nightModeTrigger: NightModeTrigger.off);
      final noon = DateTime(2026, 1, 1, 12);

      expect(always.isNightModeActive(noon), isTrue);
      expect(off.isNightModeActive(DateTime(2026, 1, 1, 3)), isFalse);
    });

    test('an empty window is never active', () {
      const empty = AppSettings(nightStartHour: 5, nightEndHour: 5);
      for (var hour = 0; hour < 24; hour++) {
        expect(empty.isNightModeActive(DateTime(2026, 1, 1, hour)), isFalse);
      }
    });
  });

  group('night mode manual override', () {
    // 23:00 with the default 22:00–07:00 schedule: the schedule alone says
    // "on", which is exactly the situation the ambient toggle used to be
    // unable to escape.
    final lateEvening = DateTime(2026, 1, 1, 23);

    test(
      'turning it off during the scheduled window actually turns it off',
      () {
        const scheduled = AppSettings();
        expect(scheduled.isNightModeActive(lateEvening), isTrue);

        final off = scheduled.copyWith(nightOverride: false);
        expect(off.isNightModeActive(lateEvening), isFalse);
      },
    );

    test('turning it on outside the window actually turns it on', () {
      const scheduled = AppSettings();
      final noon = DateTime(2026, 1, 1, 12);
      expect(scheduled.isNightModeActive(noon), isFalse);

      expect(
        scheduled.copyWith(nightOverride: true).isNightModeActive(noon),
        isTrue,
      );
    });

    test('the toggle flips on every press, not every other one', () {
      var settings = const AppSettings();
      final states = <bool>[];

      // What the control bar does: read the state, write its negation.
      for (var press = 0; press < 4; press++) {
        final on = settings.isNightModeActive(lateEvening);
        settings = settings.copyWith(nightOverride: !on);
        states.add(settings.isNightModeActive(lateEvening));
      }

      expect(states, [false, true, false, true]);
    });

    test('an override outranks every trigger', () {
      const always = AppSettings(nightModeTrigger: NightModeTrigger.always);
      const never = AppSettings(nightModeTrigger: NightModeTrigger.off);

      expect(
        always.copyWith(nightOverride: false).isNightModeActive(lateEvening),
        isFalse,
      );
      expect(
        never.copyWith(nightOverride: true).isNightModeActive(lateEvening),
        isTrue,
      );
    });

    test('clearing it hands the schedule back', () {
      final overridden = const AppSettings().copyWith(nightOverride: false);
      expect(overridden.isNightOverridden, isTrue);
      expect(overridden.isNightModeActive(lateEvening), isFalse);

      final released = overridden.copyWith(clearNightOverride: true);
      expect(released.isNightOverridden, isFalse);
      expect(released.isNightModeActive(lateEvening), isTrue);
    });

    test('an unset override does not disturb the schedule', () {
      const settings = AppSettings();
      expect(settings.isNightOverridden, isFalse);
      expect(settings.copyWith(is24Hour: false).isNightOverridden, isFalse);
    });
  });

  group('ambient widgets', () {
    test('only the seconds tile costs a second-resolution tick', () {
      const withSeconds = AppSettings(widgets: [AmbientWidget.seconds]);
      const withoutSeconds = AppSettings(
        widgets: [AmbientWidget.calendar, AmbientWidget.yearProgress],
      );

      expect(withSeconds.widgetsNeedSecondTicks, isTrue);
      expect(withoutSeconds.widgetsNeedSecondTicks, isFalse);
      expect(const AppSettings(widgets: []).widgetsNeedSecondTicks, isFalse);
    });

    test('the default arrangement is the three original tiles', () {
      expect(const AppSettings().widgets, AppSettings.defaultWidgets);
      expect(const AppSettings().widgets, hasLength(3));
    });

    test('the widget list participates in equality', () {
      const a = AppSettings();
      expect(a.copyWith(widgets: const [AmbientWidget.battery]), isNot(a));
      // A list with the same contents is the same setting, even though it is
      // a different instance.
      expect(a.copyWith(widgets: [...a.widgets]), a);
    });
  });

  group('AppSettings.copyWith', () {
    test('carries values forward', () {
      const original = AppSettings(activeFaceId: 'face_a');
      final updated = original.copyWith(is24Hour: false);

      expect(updated.is24Hour, isFalse);
      expect(updated.activeFaceId, 'face_a');
    });

    test('clears the active face only when asked explicitly', () {
      const original = AppSettings(activeFaceId: 'face_a');

      expect(original.copyWith().activeFaceId, 'face_a');
      expect(original.copyWith(clearActiveFace: true).activeFaceId, isNull);
    });

    test('equality covers every field', () {
      const a = AppSettings();
      expect(a.copyWith(), a);
      expect(a.copyWith(burnInStrength: 0.9), isNot(a));
      expect(a.copyWith(effectsLevel: EffectsLevel.minimal), isNot(a));
      expect(a.copyWith(photoIntervalMinutes: 15), isNot(a));
      expect(a.copyWith(showOverLockscreen: true), isNot(a));
    });
  });

  group('lock screen and slideshow settings', () {
    test('both are off, or at their old value, by default', () {
      const settings = AppSettings();
      // Showing over the keyguard is a "put something on my lock screen"
      // decision, so it is never made on the user's behalf.
      expect(settings.showOverLockscreen, isFalse);
      // The interval the slideshow always ran at before it was configurable,
      // so an existing install sees no change.
      expect(settings.photoIntervalMinutes, 2);
      expect(
        settings.photoIntervalMinutes,
        AppSettings.defaultPhotoIntervalMinutes,
      );
    });

    test('the interval range is whole minutes up to an hour', () {
      // Minutes because that is when the ambient screen wakes, and capped at
      // an hour because past that a slideshow is a wallpaper.
      expect(AppSettings.minPhotoIntervalMinutes, 1);
      expect(AppSettings.maxPhotoIntervalMinutes, 60);
      expect(
        AppSettings.defaultPhotoIntervalMinutes,
        inInclusiveRange(
          AppSettings.minPhotoIntervalMinutes,
          AppSettings.maxPhotoIntervalMinutes,
        ),
      );
    });

    test('both carry forward through an unrelated change', () {
      const original = AppSettings(
        photoIntervalMinutes: 20,
        showOverLockscreen: true,
      );
      final updated = original.copyWith(is24Hour: false);

      expect(updated.photoIntervalMinutes, 20);
      expect(updated.showOverLockscreen, isTrue);
    });
  });

  group('EffectsLevel', () {
    test('each step removes a category of cost', () {
      expect(EffectsLevel.full.allowsGlow, isTrue);
      expect(EffectsLevel.full.allowsGlass, isTrue);
      expect(EffectsLevel.full.allowsGradients, isTrue);

      expect(EffectsLevel.reduced.allowsGlow, isFalse);
      expect(EffectsLevel.reduced.allowsGlass, isFalse);
      expect(EffectsLevel.reduced.allowsGradients, isTrue);

      expect(EffectsLevel.minimal.allowsGlow, isFalse);
      expect(EffectsLevel.minimal.allowsGradients, isFalse);
    });
  });
}
