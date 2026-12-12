import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:openclock/app/providers.dart';
import 'package:openclock/data/prefs/settings_store.dart';
import 'package:openclock/domain/app_settings.dart';
import 'package:openclock/domain/widget_preferences.dart';
import 'package:openclock/features/standby/checklist_tiles.dart';
import 'package:openclock/render/face_painter.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _tile(AmbientWidget kind, DateTime now, AppSettings settings) =>
    MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 220,
            height: 160,
            child: ChecklistTile(
              kind: kind,
              now: now,
              options: const FaceRenderOptions(is24Hour: true),
              settings: settings,
              tint: Colors.white,
            ),
          ),
        ),
      ),
    );

void main() {
  testWidgets('weather, forecast and sun can share saved data', (tester) async {
    final now = DateTime.now().toUtc();
    final date = DateFormat('yyyy-MM-dd').format(now);
    const settings = AppSettings(
      widgetPreferences: WidgetPreferences(
        place: (name: 'London', latitude: 51.5, longitude: -0.12),
      ),
    );
    SharedPreferences.setMockInitialValues({
      'flutter.widget_weather_cache': jsonEncode({
        'lat': 51.5,
        'lon': -0.12,
        'updated': now.millisecondsSinceEpoch,
        'report': {
          'utc_offset_seconds': 0,
          'current': {'temperature_2m': 14, 'weather_code': 2},
          'daily': {
            'time': [date],
            'weather_code': [3],
            'temperature_2m_max': [17],
            'temperature_2m_min': [8],
            'sunrise': ['${date}T06:13'],
            'sunset': ['${date}T18:28'],
          },
        },
      }),
    });
    for (final (kind, label) in [
      (AmbientWidget.weather, '14°C'),
      (AmbientWidget.forecast, '17°C / 8°C'),
      (AmbientWidget.sun, '06:13'),
    ]) {
      await tester.pumpWidget(
        ProviderScope(key: ValueKey(kind), child: _tile(kind, now, settings)),
      );
      await tester.pumpAndSettle();
      expect(find.text(label), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('completing a due task lasts only for its local date', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final store = SettingsStore(await SharedPreferences.getInstance());
    await store.save(
      const AppSettings(
        widgetPreferences: WidgetPreferences(
          tasks: [(title: 'Water plants', minute: 480, completedOn: null)],
        ),
      ),
    );
    final now = DateTime(2026, 12, 10, 9);
    Future<void> show(DateTime date) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [settingsStoreProvider.overrideWithValue(store)],
          child: Consumer(
            builder: (context, ref, _) =>
                _tile(AmbientWidget.tasks, date, ref.watch(settingsProvider)),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await show(now);
    expect(find.text('Due'), findsOneWidget);
    await tester.tap(find.text('Water plants'));
    await tester.pumpAndSettle();
    expect(find.text('Done'), findsOneWidget);
    expect(
      store.load().widgetPreferences.tasks.single.completedOn,
      taskDay(now),
    );

    await show(DateTime(2026, 12, 11, 9));
    expect(find.text('Due'), findsOneWidget);
    expect(find.text('Done'), findsNothing);
  });
}
