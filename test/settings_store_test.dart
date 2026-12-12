import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:openclock/app/providers.dart';
import 'package:openclock/data/prefs/settings_store.dart';
import 'package:openclock/domain/app_settings.dart';
import 'package:openclock/domain/widget_preferences.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Preferences seeded with [initial], keyed the way the plugin stores them.
Future<SharedPreferences> preferences([
  Map<String, Object> initial = const {},
]) async {
  SharedPreferences.setMockInitialValues(initial);
  return SharedPreferences.getInstance();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'reset restores persisted defaults and cancels the daily Standby start',
    () async {
      final store = SettingsStore(await preferences());
      const defaults = AppSettings();
      final expected = defaults.copyWith(
        photos: ['library.jpg'],
        standby: defaults.standby.change({
          'albums': {
            'Travel': ['photo.jpg'],
          },
        }),
        widgetPreferences: const WidgetPreferences(
          tasks: [(title: 'Water plants', minute: 480, completedOn: null)],
        ),
      );
      await store.save(
        expected.copyWith(
          is24Hour: false,
          dockOnCharge: true,
          uiAccentColor: 0xff112233,
          standby: expected.standby.change({
            'dailyDock': true,
            'sensor': true,
            'album': 'Travel',
          }),
        ),
      );
      final container = ProviderContainer(
        overrides: [settingsStoreProvider.overrideWithValue(store)],
      );
      addTearDown(container.dispose);
      final calls = <MethodCall>[];
      const alarms = MethodChannel('org.openclock/alarms');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(alarms, (call) async {
        calls.add(call);
        return true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(alarms, null));
      await container.read(settingsProvider.notifier).resetToDefaults();
      expect(store.load(), expected);
      expect(container.read(settingsProvider), expected);
      expect(calls.single.method, 'standbySchedule');
      expect(calls.single.arguments, -1);
    },
  );

  test('widget order and configurations survive a relaunch', () async {
    final store = SettingsStore(await preferences());
    const settings = AppSettings(
      widgets: [
        AmbientWidget.worldClock,
        AmbientWidget.battery,
        AmbientWidget.tasks,
      ],
      widgetPreferences: WidgetPreferences(
        place: (name: 'Kolkata', latitude: 22.57, longitude: 88.36),
        fahrenheit: true,
        zones: ['Asia/Kolkata', 'America/New_York'],
        tasks: [
          (title: 'Water plants', minute: 480, completedOn: '2026-12-10'),
        ],
        paneFirst: true,
      ),
    );
    await store.save(settings);
    expect(store.load(), settings);

    await store.save(
      settings.copyWith(
        widgets: [],
        widgetPreferences: settings.widgetPreferences.copyWith(
          clearPlace: true,
        ),
      ),
    );
    expect(store.load().widgets, isEmpty);
    expect(store.load().widgetPreferences.place, isNull);
  });

  test('a saved setting is the one that comes back', () async {
    final prefs = await preferences();
    await SettingsStore(prefs).save(
      const AppSettings(photoIntervalMinutes: 25, showOverLockscreen: true),
    );

    // A second store over the same preferences: the round trip a relaunch
    // performs, which is where these two used to be silently dropped.
    final settings = SettingsStore(prefs).load();
    expect(settings.photoIntervalMinutes, 25);
    expect(settings.showOverLockscreen, isTrue);
  });

  test('the UI accent survives a relaunch, and clearing it sticks', () async {
    final prefs = await preferences();
    await SettingsStore(
      prefs,
    ).save(const AppSettings(uiAccentColor: 0xFFE05AF0));
    expect(SettingsStore(prefs).load().uiAccentColor, 0xFFE05AF0);

    // Null is the default teal, and has to come back as null rather than as
    // the last colour that was written.
    await SettingsStore(
      prefs,
    ).save(SettingsStore(prefs).load().copyWith(clearUiAccent: true));
    expect(SettingsStore(prefs).load().uiAccentColor, isNull);
  });

  test('an absent preference falls back to the default', () async {
    final settings = SettingsStore(await preferences()).load();
    expect(
      settings.photoIntervalMinutes,
      AppSettings.defaultPhotoIntervalMinutes,
    );
    expect(settings.showOverLockscreen, isFalse);
  });

  test('a stored interval outside the range is clamped, not trusted', () async {
    // Reachable from a build with a different range, and a zero would divide
    // by nothing in the tile.
    Future<int> intervalFrom(int stored) async => SettingsStore(
      await preferences({'flutter.widget_photo_interval_minutes': stored}),
    ).load().photoIntervalMinutes;

    expect(await intervalFrom(0), AppSettings.minPhotoIntervalMinutes);
    expect(await intervalFrom(-4), AppSettings.minPhotoIntervalMinutes);
    expect(await intervalFrom(9999), AppSettings.maxPhotoIntervalMinutes);
    expect(await intervalFrom(15), 15);
  });

  test('ambient brightness goes down to 10%, and no further', () async {
    Future<double> brightnessFrom(double stored) async => SettingsStore(
      await preferences({'flutter.ambient_brightness': stored}),
    ).load().ambientBrightness;

    expect(await brightnessFrom(0.1), 0.1);
    expect(await brightnessFrom(0.25), 0.25);
    // Zero would be a black screen with no visible way back.
    expect(await brightnessFrom(0.0), AppSettings.minAmbientBrightness);
    expect(await brightnessFrom(1.5), 1.0);
  });

  test(
    'the lock screen setting is written under the key native reads',
    () async {
      // MainActivity reads this before the first frame, to decide whether to
      // leave the manifest's showWhenLocked in place or switch it straight back
      // off. That makes the name a contract with Kotlin rather than a private
      // detail — the native side looks for it with the `flutter.` prefix the
      // plugin adds on the way in.
      final prefs = await preferences();
      await SettingsStore(
        prefs,
      ).save(const AppSettings(showOverLockscreen: true));

      expect(prefs.getBool('show_over_lockscreen'), isTrue);
    },
  );
}
