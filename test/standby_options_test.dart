import 'package:flutter_test/flutter_test.dart';
import 'package:openclock/data/prefs/settings_store.dart';
import 'package:openclock/domain/standby_options.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'the legacy slideshow and a named album survive switching and reload',
    () async {
      SharedPreferences.setMockInitialValues({
        'flutter.widget_photos': <String>['old.jpg'],
      });
      final store = await SettingsStore.open();
      final original = store.load();
      expect(original.albumPhotos, ['old.jpg']);
      await store.save(
        original.copyWith(
          standby: original.standby.change({
            'albums': {
              'Travel': ['new.jpg', '../bad.jpg'],
            },
            'album': 'Travel',
            'shuffle': true,
            'overlay': true,
          }),
        ),
      );
      final travel = store.load();
      expect(travel.albumPhotos, ['new.jpg']);
      expect(travel.standby.enabled('overlay'), isTrue);
      expect(travel.standby.enabled('shuffle'), isTrue);
      expect(
        travel
            .copyWith(standby: travel.standby.change({'album': ''}))
            .albumPhotos,
        ['old.jpg'],
      );
    },
  );

  test('work and sleep switch exactly on either side of midnight', () {
    const overnight = StandbyOptions({'workStart': 1320, 'sleepStart': 420});
    String at(int hour, int minute) =>
        overnight.profile(DateTime(2026, 12, 11, hour, minute));
    expect(at(21, 59), 'sleep');
    expect(at(22, 0), 'work');
    expect(at(0, 0), 'work');
    expect(at(6, 59), 'work');
    expect(at(7, 0), 'sleep');
  });
}
