import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openclock/domain/app_settings.dart';
import 'package:openclock/domain/clock_element.dart';
import 'package:openclock/domain/clock_face.dart';
import 'package:openclock/render/element_animator.dart';
import 'package:openclock/render/face_painter.dart';
import 'package:openclock/render/face_view.dart';

Widget harness(Widget child, {Size size = const Size(640, 400)}) => MediaQuery(
  data: const MediaQueryData(),
  child: Directionality(
    textDirection: TextDirection.ltr,
    child: Center(
      child: SizedBox(width: size.width, height: size.height, child: child),
    ),
  ),
);

ClockFace faceWith(ElementAnimation? animation) => ClockFace(
  id: 'a',
  name: 'A',
  author: const Author(name: 'T'),
  elements: [
    TimeElement(id: 'time', animation: animation),
    const TextElement(id: 'label', text: 'static'),
  ],
);

void main() {
  group('sampling', () {
    test('a cycle starts and ends at `from`', () {
      final fade = ElementAnimation(
        type: ElementAnimationType.fade,
        durationMs: 1000,
        from: 0.2,
        to: 1.0,
      );

      expect(sampleAnimation(fade, 0.0).opacityFactor, closeTo(0.2, 1e-9));
      // Half a cycle out, the eased phase has reached 1.
      expect(sampleAnimation(fade, 0.5).opacityFactor, closeTo(1.0, 1e-9));
      // A full cycle is back where it began — no seam when it repeats.
      expect(sampleAnimation(fade, 1.0).opacityFactor, closeTo(0.2, 1e-9));
      expect(
        sampleAnimation(fade, 7.0).opacityFactor,
        closeTo(sampleAnimation(fade, 0.0).opacityFactor, 1e-9),
      );
    });

    test('rotation runs through and wraps rather than reversing', () {
      final spin = ElementAnimation(
        type: ElementAnimationType.rotate,
        durationMs: 1000,
      );

      expect(sampleAnimation(spin, 0.0).rotationTurns, closeTo(0.0, 1e-9));
      expect(sampleAnimation(spin, 0.25).rotationTurns, closeTo(0.25, 1e-9));
      // Ping-ponging would put this back at 0.5; wrapping puts it at 0.75.
      expect(sampleAnimation(spin, 0.75).rotationTurns, closeTo(0.75, 1e-9));
    });

    test('breathe moves opacity and size together', () {
      final breathe = ElementAnimation(
        type: ElementAnimationType.breathe,
        durationMs: 1000,
        from: 0.5,
        to: 1.0,
      );

      final dim = sampleAnimation(breathe, 0.0);
      final bright = sampleAnimation(breathe, 0.5);

      expect(dim.opacityFactor, lessThan(bright.opacityFactor));
      expect(dim.scale, lessThan(bright.scale));
      // Size moves less than opacity does, or it reads as a throb.
      expect(1.0 - dim.scale, lessThan(1.0 - dim.opacityFactor));
    });

    test('pulse glow supplies a floor for elements with no glow', () {
      final pulse = ElementAnimation(type: ElementAnimationType.pulseGlow);

      expect(sampleAnimation(pulse, 0.0).glowFloorDp, kPulseGlowFloorDp);
      expect(sampleAnimation(pulse, 0.0).opacityFactor, 1.0);
    });

    test('scale never inverts, even under an overshooting curve', () {
      final scale = ElementAnimation(
        type: ElementAnimationType.scale,
        curve: ElementAnimationCurve.elasticOut,
        durationMs: 1000,
        from: 1.0,
        to: 0.2,
      );

      for (var t = 0.0; t < 1.0; t += 0.02) {
        expect(sampleAnimation(scale, t).scale, greaterThanOrEqualTo(0.0));
      }
    });

    test('an unanimated element rests', () {
      expect(AnimationSample.rest.isRest, isTrue);
      expect(AnimationSample.rest.transformsGeometry, isFalse);
    });
  });

  group('the ticker only runs when it has to', () {
    testWidgets('a static face schedules no frames', (tester) async {
      await tester.pumpWidget(
        harness(
          FaceView(face: faceWith(null), snapshot: ClockSnapshot.preview()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));

      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('an animated face keeps scheduling frames', (tester) async {
      await tester.pumpWidget(
        harness(
          FaceView(
            face: faceWith(
              ElementAnimation(type: ElementAnimationType.breathe),
            ),
            snapshot: ClockSnapshot.preview(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));

      expect(tester.binding.hasScheduledFrame, isTrue);

      // Unmounting has to stop it; a live ticker fails the test on teardown.
      await tester.pumpWidget(harness(const SizedBox()));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('a thumbnail never animates', (tester) async {
      await tester.pumpWidget(
        harness(
          FaceThumbnail(
            face: faceWith(ElementAnimation(type: ElementAnimationType.rotate)),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));

      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('minimal effects refuse motion outright', (tester) async {
      await tester.pumpWidget(
        harness(
          FaceView(
            face: faceWith(ElementAnimation(type: ElementAnimationType.fade)),
            snapshot: ClockSnapshot.preview(),
            options: const FaceRenderOptions(effects: EffectsLevel.minimal),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));

      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('the battery guard stops a face whose motion opted in', (
      tester,
    ) async {
      Widget build({required bool paused}) => harness(
        FaceView(
          face: faceWith(
            ElementAnimation(
              type: ElementAnimationType.fade,
              pauseOnBattery: true,
            ),
          ),
          snapshot: ClockSnapshot.preview(),
          options: FaceRenderOptions(animationsPaused: paused),
        ),
      );

      await tester.pumpWidget(build(paused: false));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(tester.binding.hasScheduledFrame, isTrue);

      // Unplugging stops it without rebuilding the face.
      await tester.pumpWidget(build(paused: true));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('an animation that did not opt in keeps running on battery', (
      tester,
    ) async {
      await tester.pumpWidget(
        harness(
          FaceView(
            face: faceWith(ElementAnimation(type: ElementAnimationType.fade)),
            snapshot: ClockSnapshot.preview(),
            options: const FaceRenderOptions(animationsPaused: true),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));

      expect(tester.binding.hasScheduledFrame, isTrue);

      await tester.pumpWidget(harness(const SizedBox()));
      await tester.pump();
    });

    testWidgets(
      'updating snapshot while animating does not throw or restart ticker',
      (tester) async {
        final face = faceWith(
          ElementAnimation(type: ElementAnimationType.fade),
        );
        await tester.pumpWidget(
          harness(FaceView(face: face, snapshot: ClockSnapshot.preview())),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));

        // Updating snapshot (simulating live clock ticks in display mode)
        await tester.pumpWidget(
          harness(
            FaceView(
              face: face,
              snapshot: ClockSnapshot(
                now: DateTime.now().add(const Duration(seconds: 1)),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));

        expect(tester.takeException(), isNull);

        await tester.pumpWidget(harness(const SizedBox()));
        await tester.pump();
      },
    );
  });

  group('animating does not rebuild widgets', () {
    testWidgets('frames repaint the painter, not the tree', (tester) async {
      var builds = 0;

      await tester.pumpWidget(
        harness(
          Builder(
            builder: (context) {
              builds++;
              return FaceView(
                face: faceWith(
                  ElementAnimation(type: ElementAnimationType.pulseGlow),
                ),
                snapshot: ClockSnapshot.preview(),
              );
            },
          ),
        ),
      );

      final initial = builds;
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }

      // Ten frames of animation, zero rebuilds: the clock reaches the painter
      // through `CustomPainter.repaint`, so no element of the tree is dirtied.
      expect(builds, initial);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(harness(const SizedBox()));
      await tester.pump();
    });
  });

  group('animated faces paint', () {
    testWidgets('every animation type renders without crashing', (
      tester,
    ) async {
      for (final type in ElementAnimationType.values) {
        for (final curve in ElementAnimationCurve.values) {
          final face = faceWith(
            ElementAnimation(type: type, curve: curve, durationMs: 200),
          );

          await tester.pumpWidget(
            harness(FaceView(face: face, snapshot: ClockSnapshot.preview())),
          );
          // Land on several points of the cycle, including the wrap.
          for (var i = 0; i < 6; i++) {
            await tester.pump(const Duration(milliseconds: 40));
          }
          expect(tester.takeException(), isNull, reason: '$type / $curve');

          await tester.pumpWidget(harness(const SizedBox()));
          await tester.pump();
        }
      }
    });

    testWidgets('an animated shape and dial paint under a transform', (
      tester,
    ) async {
      final face = ClockFace(
        id: 'shapes',
        name: 'Shapes',
        author: const Author(name: 'T'),
        elements: [
          ShapeElement(
            id: 'ring',
            animation: ElementAnimation(
              type: ElementAnimationType.rotate,
              durationMs: 300,
            ),
          ),
          AnalogHandsElement(
            id: 'dial',
            animation: ElementAnimation(
              type: ElementAnimationType.scale,
              durationMs: 300,
            ),
          ),
        ],
      );

      await tester.pumpWidget(
        harness(FaceView(face: face, snapshot: ClockSnapshot.preview())),
      );
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(harness(const SizedBox()));
      await tester.pump();
    });
  });
}
