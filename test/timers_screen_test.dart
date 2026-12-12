import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:openclock/app/providers.dart';
import 'package:openclock/data/local/builtin_faces.dart';
import 'package:openclock/data/prefs/settings_store.dart';
import 'package:openclock/domain/clock_face.dart';
import 'package:openclock/features/timers/timer_face.dart';
import 'package:openclock/render/face_view.dart';
import 'package:openclock/features/timers/timers_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Library extends FaceLibrary {
  @override
  Future<List<ClockFace>> build() => BuiltInFaces.load();
}

class _Battery extends BatteryController {
  @override
  BatteryStatus build() => const BatteryStatus();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'session faces keep duration units across midnight and the hour boundary',
    () async {
      final faces = await BuiltInFaces.load();
      final digital = faces.firstWhere(
        (f) => !f.needsSecondTicks && f.id != 'minimal_analog',
      );
      final date = DateTime(2026, 12, 11);
      final short = sessionSnapshot(
        digital,
        date,
        const Duration(minutes: 48, seconds: 12),
      );
      expect(short.durationHour, 48);
      expect(short.now.minute, 12);
      expect(
        sessionSnapshot(digital, date, const Duration(hours: 25)).durationHour,
        25,
      );
      final analog = sessionSnapshot(
        faces.firstWhere((f) => f.id == 'minimal_analog'),
        date,
        const Duration(minutes: 48, seconds: 12),
      );
      expect(analog.now.minute, 48);
      expect(analog.now.second, 12);
    },
  );
  testWidgets('save a recurring alarm and delete it with enlarged text', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    SharedPreferences.setMockInitialValues({});
    const channel = MethodChannel('org.openclock/alarms');
    final rows = <String, String>{};
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'list':
          return rows.values.toList();
        case 'ready':
          return true;
        case 'save':
          final item = jsonDecode(call.arguments as String) as AlarmItem;
          item['at'] = DateTime.now()
              .add(const Duration(days: 1))
              .millisecondsSinceEpoch;
          rows[item['id']] = jsonEncode(item);
          return rows[item['id']];
        case 'remove':
          rows.remove(call.arguments);
          return null;
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsStoreProvider.overrideWithValue(await SettingsStore.open()),
          faceLibraryProvider.overrideWith(_Library.new),
          batteryProvider.overrideWith(_Battery.new),
        ],
        child: const MaterialApp(home: Scaffold(body: TimersScreen())),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add alarm'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'Morning walk');
    await tester.ensureVisible(find.text('Mon'));
    await tester.tap(find.text('Mon'));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(jsonDecode(rows.values.single)['days'], [1]);
    expect(find.byType(FaceView), findsOneWidget);
    final row = find.textContaining('Morning walk');
    await tester.drag(find.byType(ListView), const Offset(0, -400));
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(rows, isEmpty);
    expect(tester.takeException(), isNull);
  });
}
