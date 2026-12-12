import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openclock/app/providers.dart';
import 'package:openclock/core/now_playing.dart';
import 'package:openclock/core/widgets/glass_surface.dart';
import 'package:openclock/data/local/builtin_faces.dart';
import 'package:openclock/data/prefs/settings_store.dart';
import 'package:openclock/data/yaml_codec.dart';
import 'package:openclock/domain/app_settings.dart';
import 'package:openclock/domain/clock_face.dart';
import 'package:openclock/features/home/home_screen.dart';
import 'package:openclock/features/settings/settings_screen.dart';
import 'package:openclock/features/standby/widget_pane.dart';
import 'package:openclock/render/burn_in.dart';
import 'package:openclock/render/face_painter.dart';
import 'package:openclock/render/face_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Renders the app's surfaces to PNG files for visual inspection.
///
/// Not an assertion test — it is a way to actually *look* at the output
/// without a device attached. It lives outside `test/` so `flutter test`
/// does not pick it up; rasterizing every surface is slow and asserts
/// nothing. Run it deliberately:
///
///     flutter test tool/preview_capture_test.dart
///
/// Output: `build/preview/`.
void main() {
  const outputDir = 'build/preview';

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadBundledFonts();
    Directory(outputDir).createSync(recursive: true);
  });

  testWidgets('captures each built-in face at ambient pane size', (
    tester,
  ) async {
    final faces = await BuiltInFaces.load();
    for (final face in faces) {
      await capture(
        tester,
        FaceView(
          face: face,
          snapshot: ClockSnapshot.preview(),
          options: const FaceRenderOptions(sizeScale: 1.28),
        ),
        size: const Size(760, 470),
        path: '$outputDir/face_${face.id}.png',
      );
    }
  });

  testWidgets('captures the full two-pane StandBy layout', (tester) async {
    final faces = await BuiltInFaces.load();
    await capture(
      tester,
      buildStandbyLayout(faces.first, const FaceRenderOptions(sizeScale: 1.28)),
      size: const Size(1280, 720),
      path: '$outputDir/standby_two_pane.png',
    );

    await capture(
      tester,
      buildStandbyLayout(
        faces[1],
        const FaceRenderOptions(
          sizeScale: 1.28,
          nightTint: 1.0,
          luminance: 0.55,
        ),
      ),
      size: const Size(1280, 720),
      path: '$outputDir/standby_night_mode.png',
    );
  });

  /// The one face whose appearance is driven by expressions rather than by
  /// its own geometry, so a static look at one moment proves nothing. These
  /// four cover every digit shape between them.
  testWidgets('captures the seven-segment face across the day', (tester) async {
    final face = YamlCodec.decode(
      File('assets/faces/seven_segment.yaml').readAsStringSync(),
    );

    for (final (label, now) in [
      ('0123', DateTime(2026, 1, 9, 1, 23)),
      ('1048', DateTime(2026, 1, 9, 10, 48)),
      ('2359', DateTime(2026, 1, 9, 23, 59)),
      ('0800', DateTime(2026, 1, 9, 8, 0)),
    ]) {
      await capture(
        tester,
        FaceView(
          face: face,
          snapshot: ClockSnapshot(now: now, batteryPercent: 20),
          options: const FaceRenderOptions(sizeScale: 1.28),
          animate: false,
        ),
        size: const Size(760, 470),
        path: '$outputDir/seven_segment_$label.png',
      );
    }
  });

  testWidgets('captures every widget tile', (tester) async {
    final track = await sampleTrack();
    for (final widget in AmbientWidget.values) {
      await capture(
        tester,
        ProviderScope(
          // The now-playing tile reads a provider, so the pane needs a scope —
          // and a sample track, since there is no media session under test and
          // an empty tile shows nothing worth looking at.
          overrides: [
            nowPlayingProvider.overrideWith((ref) => Stream.value(track)),
          ],
          child: ColoredBox(
            color: const Color(0xFF000000),
            child: WidgetPane(
              controller: PageController(),
              snapshot: ClockSnapshot.preview(),
              options: const FaceRenderOptions(sizeScale: 1.28),
              settings: AppSettings(widgets: [widget]),
              accent: const Color(0xFF4EECD5),
              axis: Axis.vertical,
              currentPage: 0,
              onPageChanged: (_) {},
            ),
          ),
        ),
        size: const Size(520, 700),
        path: '$outputDir/widget_${widget.name}.png',
      );
    }
  });

  testWidgets('captures the effects levels side by side', (tester) async {
    final faces = await BuiltInFaces.load();
    for (final level in EffectsLevel.values) {
      await capture(
        tester,
        buildStandbyLayout(
          faces.first,
          FaceRenderOptions(sizeScale: 1.28, effects: level),
        ),
        size: const Size(1000, 620),
        path: '$outputDir/effects_${level.name}.png',
      );
    }
  });

  testWidgets('captures portrait faces upright', (tester) async {
    final faces = await BuiltInFaces.load();
    for (final face in faces.where(
      (f) => f.metadata['orientation'] == 'portrait',
    )) {
      await capture(
        tester,
        FaceView(
          face: face,
          snapshot: ClockSnapshot.preview(),
          options: const FaceRenderOptions(sizeScale: 1.0),
        ),
        size: const Size(592, 1280),
        path: '$outputDir/portrait_${face.id}.png',
      );
    }
  });

  testWidgets('captures the pixel-dimming mask over a face', (tester) async {
    final face = (await BuiltInFaces.load()).first;
    for (final (name, ratio) in [('1x', 1.0), ('3x', 3.0)]) {
      await capture(
        tester,
        Stack(
          fit: StackFit.expand,
          children: [
            FaceView(
              face: face,
              snapshot: ClockSnapshot.preview(),
              options: const FaceRenderOptions(sizeScale: 1.28),
            ),
            CustomPaint(
              painter: PixelDimmingPainter(
                gridPhase: 0,
                devicePixelRatio: ratio,
              ),
            ),
          ],
        ),
        size: const Size(760, 470),
        path: '$outputDir/dimming_$name.png',
      );
    }
  });

  testWidgets('captures the real home screen and settings screen', (
    tester,
  ) async {
    final faces = await BuiltInFaces.load();
    // This file sits outside `test/` so `flutter test` does not pick it up,
    // which also means the analyzer does not count it as a test — hence the
    // ignore. It is only ever run under `flutter test tool/…`.
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({});
    final store = SettingsStore(await SharedPreferences.getInstance());

    final overrides = [
      settingsStoreProvider.overrideWithValue(store),
      faceLibraryProvider.overrideWith(() => _StubLibrary(faces)),
      batteryProvider.overrideWith(_StubBattery.new),
    ];

    // Tall viewports so each screen captures in one image rather than needing
    // to be scrolled and stitched.
    for (final (name, screen, height) in [
      ('home', const HomeScreen(), 1500.0),
      ('settings', const SettingsScreen(), 2700.0),
    ]) {
      await capture(
        tester,
        ProviderScope(
          overrides: overrides,
          child: MaterialApp(
            theme: ThemeData.dark(),
            home: Scaffold(
              backgroundColor: const Color(0xFF07080B),
              body: screen,
            ),
          ),
        ),
        size: Size(430, height),
        path: '$outputDir/screen_$name.png',
      );
    }
  });

  testWidgets('captures a grid of face cards', (tester) async {
    final faces = await BuiltInFaces.load();
    await capture(
      tester,
      ColoredBox(
        color: const Color(0xFF07080B),
        child: AmbientBackdrop(
          tint: Color(faces.first.background.accentColor),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: GridView.count(
              crossAxisCount: 3,
              mainAxisSpacing: 16,
              crossAxisSpacing: 16,
              childAspectRatio: 0.82,
              physics: const NeverScrollableScrollPhysics(),
              children: [
                for (final face in faces)
                  GlassSurface(
                    tint: Color(face.background.accentColor),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.all(10),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(18),
                              child: FaceThumbnail(face: face),
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                face.name,
                                style: const TextStyle(
                                  fontFamily: 'Figtree',
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  fontVariations: [FontVariation('wght', 600)],
                                  color: Color(0xFFF2F4F8),
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                face.category,
                                style: const TextStyle(
                                  fontFamily: 'Figtree',
                                  fontSize: 12,
                                  color: Color(0xFF9BA3B4),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      size: const Size(900, 640),
      path: '$outputDir/home_grid.png',
    );
  });
}

/// Serves a fixed face list, so the capture does not need a real database.
class _StubLibrary extends FaceLibrary {
  _StubLibrary(this.faces);

  final List<ClockFace> faces;

  @override
  Future<List<ClockFace>> build() async => faces;
}

/// A plausible charge level without the platform channel behind it.
class _StubBattery extends BatteryController {
  @override
  BatteryStatus build() => const BatteryStatus(percent: 87);
}

Widget buildStandbyLayout(ClockFace face, FaceRenderOptions options) {
  final snapshot = ClockSnapshot.preview();
  return ColoredBox(
    color: const Color(0xFF000000),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          flex: 58,
          child: FaceView(face: face, snapshot: snapshot, options: options),
        ),
        Expanded(
          flex: 42,
          child: EffectsScope(
            level: options.effects,
            child: WidgetPane(
              controller: PageController(),
              snapshot: snapshot,
              options: options,
              settings: const AppSettings(),
              accent: Color(face.background.accentColor),
              axis: Axis.vertical,
              currentPage: 0,
              onPageChanged: (_) {},
            ),
          ),
        ),
      ],
    ),
  );
}

/// Pumps [child] at [size] and writes the rasterized result to [path].
Future<void> capture(
  WidgetTester tester,
  Widget child, {
  required Size size,
  required String path,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final key = GlobalKey();
  await tester.pumpWidget(
    MediaQuery(
      data: MediaQueryData(size: size),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: RepaintBoundary(
          key: key,
          child: SizedBox(width: size.width, height: size.height, child: child),
        ),
      ),
    ),
  );
  // Two explicit pumps rather than pumpAndSettle: these surfaces have no
  // animation to settle, and pumpAndSettle would wait out its full timeout
  // on anything that does (a progress spinner, for instance).
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));

  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;

  // Rasterization completes on the raster thread against the real clock.
  // Awaiting it under the test's FakeAsync clock deadlocks — the future
  // simply never completes — so it has to run inside runAsync.
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 1.0);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File(path).writeAsBytesSync(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

/// Widget tests ship no fonts, so text would otherwise render as blank boxes.
Future<void> loadBundledFonts() async {
  const families = {
    'Figtree': ['assets/fonts/Figtree-Variable.ttf'],
    'InstrumentSerif': ['assets/fonts/InstrumentSerif-Regular.ttf'],
    'JetBrainsMono': [
      'assets/fonts/JetBrainsMono-ExtraLight.ttf',
      'assets/fonts/JetBrainsMono-Light.ttf',
      'assets/fonts/JetBrainsMono-Regular.ttf',
      'assets/fonts/JetBrainsMono-Medium.ttf',
      'assets/fonts/JetBrainsMono-Bold.ttf',
    ],
    'Fredoka': ['assets/fonts/Fredoka-Variable.ttf'],
    'Nunito': ['assets/fonts/Nunito-Variable.ttf'],
    'Outfit': ['assets/fonts/Outfit-Variable.ttf'],
    'BebasNeue': ['assets/fonts/BebasNeue-Regular.ttf'],
    'Rubik': ['assets/fonts/Rubik-Variable.ttf'],
  };

  for (final entry in families.entries) {
    final loader = FontLoader(entry.key);
    for (final asset in entry.value) {
      loader.addFont(
        File(asset).readAsBytes().then((b) => ByteData.view(b.buffer)),
      );
    }
    await loader.load();
  }
}

/// A stand-in track, with a generated cover, for the widget-tile capture.
Future<NowPlaying> sampleTrack() async => NowPlaying(
  title: 'Everything In Its Right Place',
  artist: 'Radiohead',
  album: 'Kid A',
  isPlaying: true,
  durationMs: 251000,
  positionMs: 96000,
  artwork: await _sampleCover(),
);

/// A plausible square cover, drawn rather than bundled so the repository does
/// not carry someone else's album art.
Future<Uint8List> _sampleCover() async {
  const size = 256.0;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  const rect = Rect.fromLTWH(0, 0, size, size);

  canvas.drawRect(
    rect,
    Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFFE8452C), Color(0xFF2B1055)],
      ).createShader(rect),
  );
  canvas.drawCircle(
    const Offset(size * 0.62, size * 0.38),
    size * 0.22,
    Paint()..color = const Color(0xFFFFD166),
  );

  final image = recorder.endRecording().toImageSync(size.toInt(), size.toInt());
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  return bytes!.buffer.asUint8List();
}
