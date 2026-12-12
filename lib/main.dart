import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/app.dart';
import 'app/providers.dart';
import 'core/display_rate.dart';
import 'data/local/face_dao.dart';
import 'data/prefs/settings_store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Opened up front so the first frame already has settings and the library,
  // rather than flashing an empty shell and then filling in.
  final settingsStore = await SettingsStore.open();
  final faceDao = await FaceDao.open();

  // Upright everywhere except ambient mode, which asks for what it needs and
  // puts this back on the way out. See [DisplayRate.appOrientations].
  await SystemChrome.setPreferredOrientations(DisplayRate.appOrientations);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );

  runApp(
    ProviderScope(
      overrides: [
        settingsStoreProvider.overrideWithValue(settingsStore),
        faceDaoProvider.overrideWithValue(faceDao),
      ],
      child: const ClockPhaseApp(),
    ),
  );
}
