import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openclock/app/providers.dart';
import 'package:openclock/data/image_store.dart';
import 'package:openclock/data/local/builtin_faces.dart';
import 'package:openclock/domain/app_settings.dart';
import 'package:openclock/domain/clock_face.dart';
import 'package:openclock/features/standby/widget_pane.dart';
import 'package:openclock/render/face_image_cache.dart';
import 'package:openclock/render/face_painter.dart';
import 'package:openclock/render/face_view.dart';

import 'package:openclock/core/now_playing.dart';

import 'preview_capture_test.dart' show capture, loadBundledFonts;

/// Renders the two faces whose layout is aspect-sensitive at the sizes they
/// actually get on a device, so a change to their geometry can be looked at
/// rather than reasoned about.
///
///     flutter test tool/layout_check_test.dart
///
/// Output: `build/preview/layout_*.png`. Not part of `flutter test` — it
/// asserts nothing and rasterizing is slow.
void main() {
  const outputDir = 'build/preview';

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadBundledFonts();
    Directory(outputDir).createSync(recursive: true);
  });

  testWidgets('renders the aspect-sensitive faces at device sizes', (
    tester,
  ) async {
    final faces = await BuiltInFaces.load();
    ClockFace byId(String id) => faces.firstWhere((f) => f.id == id);

    // 2340x1080 is the phone in the screenshots. 58% of the width is the
    // clock pane in the two-pane layout; full bleed gets all of it and a
    // further 1.15 boost. Portrait is the same panel stood up.
    const cases = <(String, Size, double)>[
      ('twopane', Size(1357, 1080), 1.28),
      ('fullbleed', Size(2340, 1080), 1.28 * 1.15),
      ('portrait', Size(1080, 2340), 1.0),
      ('thumb', Size(230, 190), 1.0),
    ];

    for (final face in [byId('flip_deck'), byId('seven_segment')]) {
      for (final (label, size, scale) in cases) {
        await capture(
          tester,
          FaceView(
            face: face,
            snapshot: ClockSnapshot.preview(),
            options: FaceRenderOptions(sizeScale: scale),
            animate: false,
          ),
          size: size,
          path: '$outputDir/layout_${face.id}_$label.png',
        );
      }
    }
  });

  testWidgets('renders a face over a photographic background', (tester) async {
    final store = Directory.systemTemp.createTempSync('openclock_preview');
    addTearDown(() {
      FaceImageStore.directoryOverride = null;
      store.deleteSync(recursive: true);
    });
    FaceImageStore.directoryOverride = store;

    // Stands in for a photograph: a gradient with a bright band across it, so
    // the scrim and the fit modes are both visible in the output.
    final name = await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      const rect = Rect.fromLTWH(0, 0, 1200, 800);
      canvas.drawRect(
        rect,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF1B3A6B), Color(0xFFB4643C), Color(0xFF120A18)],
          ).createShader(rect),
      );
      canvas.drawCircle(
        const Offset(320, 220),
        150,
        Paint()..color = const Color(0xFFFFF3C4),
      );
      final image = recorder.endRecording().toImageSync(1200, 800);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      return FaceImageStore.importBytes(data!.buffer.asUint8List());
    });

    // Decoded up front, on the real event loop. The widget resolves its own
    // backdrop asynchronously, and a test's fake clock never lets that future
    // land — so without warming the cache first, every capture here would be
    // a picture of the canvas colour.
    await tester.runAsync(() => FaceImageCache.load(name!));

    final base = (await BuiltInFaces.load()).firstWhere(
      (f) => f.id == 'large_typography',
    );

    for (final (label, background) in [
      ('cover', ImageBackground(image: name!)),
      ('no_scrim', ImageBackground(image: name, overlayOpacity: 0.0)),
      ('contain', ImageBackground(image: name, fit: ImageFitMode.contain)),
      (
        'dimmed',
        ImageBackground(image: name, opacity: 0.45, overlayOpacity: 0.5),
      ),
    ]) {
      await capture(
        tester,
        FaceView(
          face: base.copyWith(background: background),
          snapshot: ClockSnapshot.preview(),
          options: const FaceRenderOptions(sizeScale: 1.28),
          animate: false,
        ),
        size: const Size(1357, 1080),
        path: '$outputDir/imagebg_$label.png',
      );
    }
  });

  testWidgets('renders every widget tile at pane size', (tester) async {
    // No generated cover here: rasterizing one needs the real event loop, and
    // the tile's layout is what this is looking at.
    final track = NowPlaying(
      title: 'Everything In Its Right Place',
      artist: 'Radiohead',
      album: 'Kid A',
      isPlaying: true,
      durationMs: 251000,
      positionMs: 96000,
      speed: 1.0,
      canSeek: true,
      anchoredAt: DateTime.now(),
    );
    for (final widget in AmbientWidget.values) {
      await capture(
        tester,
        ProviderScope(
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
        size: const Size(983, 1080),
        path: '$outputDir/tile_${widget.name}.png',
      );
    }
  });
}
