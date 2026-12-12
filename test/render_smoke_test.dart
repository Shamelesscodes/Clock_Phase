import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openclock/core/widgets/glass_surface.dart';
import 'package:openclock/data/local/builtin_faces.dart';
import 'package:openclock/domain/app_settings.dart';
import 'package:openclock/domain/clock_element.dart';
import 'package:openclock/domain/clock_face.dart';
import 'package:openclock/domain/face_templates.dart';
import 'package:openclock/render/burn_in.dart';
import 'package:openclock/render/face_painter.dart';
import 'package:openclock/render/face_view.dart';

/// Wraps a face at a fixed size so the painters run for real.
Widget harness(Widget child, {Size size = const Size(640, 400)}) => MediaQuery(
  data: const MediaQueryData(),
  child: Directionality(
    textDirection: TextDirection.ltr,
    child: Center(
      child: SizedBox(width: size.width, height: size.height, child: child),
    ),
  ),
);

void main() {
  group('every built-in face renders', () {
    testWidgets('at ambient, card, and thumbnail sizes', (tester) async {
      final faces = await BuiltInFaces.load();
      expect(faces, hasLength(BuiltInFaces.ids.length));

      const sizes = [
        Size(760, 420), // ambient clock pane
        Size(320, 180), // home hero
        Size(150, 96), // library thumbnail
      ];

      for (final face in faces) {
        for (final size in sizes) {
          await tester.pumpWidget(
            harness(FaceThumbnail(face: face), size: size),
          );
          await tester.pump();
          expect(
            tester.takeException(),
            isNull,
            reason: '${face.id} failed to paint at $size',
          );
        }
      }
    });

    testWidgets('at every effects level', (tester) async {
      final faces = await BuiltInFaces.load();

      for (final level in EffectsLevel.values) {
        for (final face in faces) {
          await tester.pumpWidget(
            harness(
              FaceThumbnail(
                face: face,
                options: FaceRenderOptions(effects: level),
              ),
            ),
          );
          await tester.pump();
          expect(
            tester.takeException(),
            isNull,
            reason: '${face.id} failed to paint at $level',
          );
        }
      }
    });

    testWidgets('in 12-hour, dimmed, and night-tinted variants', (
      tester,
    ) async {
      final faces = await BuiltInFaces.load();
      const variants = [
        FaceRenderOptions(is24Hour: false),
        FaceRenderOptions(luminance: 0.4),
        FaceRenderOptions(nightTint: 1.0),
        FaceRenderOptions(sizeScale: 1.6, luminance: 0.5, nightTint: 0.8),
      ];

      for (final options in variants) {
        for (final face in faces) {
          await tester.pumpWidget(
            harness(FaceThumbnail(face: face, options: options)),
          );
          await tester.pump();
          expect(
            tester.takeException(),
            isNull,
            reason: '${face.id} / $options',
          );
        }
      }
    });
  });

  group('renderer edge cases', () {
    testWidgets('an empty face paints its background without crashing', (
      tester,
    ) async {
      const face = ClockFace(
        id: 'empty',
        name: 'Empty',
        author: Author(name: 'T'),
        elements: [],
      );
      await tester.pumpWidget(harness(const FaceThumbnail(face: face)));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('every element type paints, including degenerate values', (
      tester,
    ) async {
      final face = ClockFace(
        id: 'kitchen_sink',
        name: 'Kitchen Sink',
        author: const Author(name: 'T'),
        elements: [
          for (final kind in ElementKind.values)
            newElementOf(kind, seed: kind.index),
          // Values a user could actually reach with the sliders.
          const ShapeElement(id: 'zero_radius', radiusRatio: 0.0),
          const AnalogHandsElement(id: 'zero_dial', radiusRatio: 0.0),
          const TextElement(id: 'empty_text', text: ''),
          const TimeElement(
            id: 'glow',
            glowRadius: 40,
            digitColors: [0xFFFF0000],
          ),
          const TimeElement(id: 'bad_pattern', format24h: '%%%invalid%%%'),
          const DateElement(id: 'bad_date', dateFormat: '@@@'),
        ],
      );

      await tester.pumpWidget(harness(FaceThumbnail(face: face)));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('a face survives a one-pixel canvas', (tester) async {
      final faces = await BuiltInFaces.load();
      await tester.pumpWidget(
        harness(FaceThumbnail(face: faces.first), size: const Size(1, 1)),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('a live face ticks without leaking its timer', (tester) async {
      final faces = await BuiltInFaces.load();
      await tester.pumpWidget(harness(LiveFaceView(face: faces.first)));
      await tester.pump();
      expect(tester.takeException(), isNull);

      // Unmounting must cancel the ticker; a pending timer would fail the test.
      await tester.pumpWidget(harness(const SizedBox()));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('an opaque route stops the covered preview clock', (
    tester,
  ) async {
    final navigator = GlobalKey<NavigatorState>();
    const face = ClockFace(
      id: 'seconds',
      name: 'Seconds',
      author: Author(name: 'T'),
      elements: [TimeElement(id: 'time', format24h: 'HH:mm:ss')],
    );
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        home: const LiveFaceView(face: face),
      ),
    );

    final preview = find.byType(FaceView, skipOffstage: false);
    navigator.currentState!.push(
      MaterialPageRoute<void>(builder: (_) => const Scaffold()),
    );
    await tester.pumpAndSettle();

    final covered = tester.widget<FaceView>(preview);
    expect(covered.animate, isFalse);
    await tester.pump(const Duration(minutes: 2));
    expect(tester.widget<FaceView>(preview).snapshot.now, covered.snapshot.now);

    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(tester.widget<FaceView>(preview).animate, isTrue);
  });

  group('burn-in overlay', () {
    test('blacks out more cells and rotates them across the tile', () async {
      addTearDown(PixelDimmingPainter.evictCache);

      Future<List<int>> sampleTile(int phase, double strength) async {
        final recorder = ui.PictureRecorder();
        PixelDimmingPainter(
          gridPhase: phase,
          devicePixelRatio: 3,
          strength: strength,
        ).paint(Canvas(recorder)..scale(3), const Size(2 / 3, 2 / 3));
        final picture = recorder.endRecording();
        final image = await picture.toImage(2, 2);
        try {
          final pixels = (await image.toByteData())!;
          return List.generate(4, (index) => pixels.getUint8(index * 4 + 3));
        } finally {
          image.dispose();
          picture.dispose();
        }
      }

      final standard = await sampleTile(0, 0.5);
      expect(standard.where((alpha) => alpha == 255), hasLength(2));
      expect(standard.where((alpha) => alpha > 0), hasLength(3));

      final transparentCells = <int>{};
      for (var phase = 0; phase < BurnInEngine.gridPhaseCount; phase++) {
        final full = await sampleTile(phase, 1);
        expect(full.where((alpha) => alpha == 255), hasLength(3));
        transparentCells.add(full.indexOf(0));
      }
      expect(transparentCells, {0, 1, 2, 3});
    });

    testWidgets('paints in all four grid phases', (tester) async {
      for (var phase = 0; phase < BurnInEngine.gridPhaseCount; phase++) {
        await tester.pumpWidget(
          harness(
            CustomPaint(
              painter: PixelDimmingPainter(
                gridPhase: phase,
                devicePixelRatio: 3.0,
              ),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull, reason: 'phase $phase');
      }
      PixelDimmingPainter.evictCache();
    });
  });

  group('glass surfaces', () {
    testWidgets('render at every effects level', (tester) async {
      for (final level in EffectsLevel.values) {
        await tester.pumpWidget(
          harness(
            EffectsScope(
              level: level,
              child: const AmbientBackdrop(
                child: GlassSurface(
                  tint: Color(0xFF4EECD5),
                  padding: EdgeInsets.all(12),
                  child: SizedBox(width: 80, height: 40),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull, reason: '$level');
      }
    });
  });
}
