import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openclock/data/face_codec.dart';
import 'package:openclock/data/local/builtin_faces.dart';
import 'package:openclock/data/yaml_codec.dart';
import 'package:openclock/domain/app_settings.dart';
import 'package:openclock/domain/clock_element.dart';
import 'package:openclock/domain/clock_face.dart';
import 'package:openclock/render/face_painter.dart';
import 'package:openclock/render/face_view.dart';

/// Column Face, and the three things it added to the time element: one glyph
/// per element, a clipping cell the type is fitted to, and the drop
/// transition.
void main() {
  Future<ClockFace> columnFace() async =>
      (await BuiltInFaces.byId('column_face'))!;

  group('schema', () {
    test('selectGlyph picks one character, or none past the end', () {
      const all = TimeElement();
      const tens = TimeElement(glyphIndex: 0);
      const ones = TimeElement(glyphIndex: 1);
      const past = TimeElement(glyphIndex: 5);

      expect(all.selectGlyph('21'), '21');
      expect(tens.selectGlyph('21'), '2');
      expect(ones.selectGlyph('21'), '1');
      expect(past.selectGlyph('21'), '');
    });

    test('a face that uses none of it serializes exactly as before', () {
      final json = const TimeElement().toJson();
      for (final key in [
        'glyphIndex',
        'cellWidthRatio',
        'cellHeightRatio',
        'cellOverrun',
        'cellFill',
        'transition',
        'transitionMs',
      ]) {
        expect(json.containsKey(key), isFalse, reason: key);
      }
    });

    test('transition duration is clamped at the point of use', () {
      expect(const TimeElement(transitionMs: 1).transitionDurationMs, 120);
      expect(const TimeElement(transitionMs: 99999).transitionDurationMs, 2000);
    });

    test('copyWith keeps the bindings that place an element', () {
      const bound = TimeElement(propertyBindings: {'x': '0.25'});
      expect(bound.copyWith(fontSizeSp: 80).propertyBindings, {'x': '0.25'});
    });
  });

  group('the face', () {
    test('gives each digit its own element, cell and transition', () async {
      final digits = (await columnFace()).elements
          .whereType<TimeElement>()
          .toList();

      expect(digits, hasLength(4));
      expect(digits.map((e) => e.glyphIndex), [0, 1, 0, 1]);
      expect(digits.map((e) => e.format24h), ['HH', 'HH', 'mm', 'mm']);
      for (final digit in digits) {
        expect(digit.transition, TimeTransition.drop);
        expect(digit.declaresCell, isTrue);
        expect(digit.propertyBindings, contains('cellWidthRatio'));
        expect(digit.propertyBindings, contains('cellHeightRatio'));
      }
    });

    test('transitions without joining the every-frame path', () async {
      final face = await columnFace();
      expect(face.hasTransitions, isTrue);
      expect(face.hasSecondTransitions, isFalse);
      expect(face.hasAnimations, isFalse);
      expect(face.needsSecondTicks, isFalse);
      expect(face.longestTransitionMs, 640);
    });

    test('survives a round trip through both codecs', () async {
      final face = await columnFace();
      for (final decoded in [
        FaceCodec.decode(FaceCodec.encode(face)),
        YamlCodec.decode(YamlCodec.encode(face)),
      ]) {
        final before = face.elements.whereType<TimeElement>().toList();
        final after = decoded.elements.whereType<TimeElement>().toList();
        expect(after, hasLength(before.length));
        for (var i = 0; i < before.length; i++) {
          expect(after[i].glyphIndex, before[i].glyphIndex);
          expect(after[i].transition, before[i].transition);
          expect(after[i].transitionMs, before[i].transitionMs);
          expect(after[i].cellOverrun, before[i].cellOverrun);
          expect(after[i].cellFill, before[i].cellFill);
          expect(after[i].propertyBindings, before[i].propertyBindings);
        }
      }
    });
  });

  group('drop curve', () {
    test('starts one cell above and lands at rest', () {
      expect(dropOffset(0), -1.0);
      expect(dropOffset(1), 0.0);
    });

    test('overshoots below rest, then recoils', () {
      final samples = [for (var i = 0; i <= 100; i++) dropOffset(i / 100)];
      final lowest = samples.reduce((a, b) => a > b ? a : b);
      expect(lowest, greaterThan(0.0), reason: 'no landing overshoot');
      expect(
        lowest,
        lessThan(0.05),
        reason: 'overshoot is a nudge, not a bounce',
      );
    });

    test('never moves back up while falling', () {
      var last = dropOffset(0);
      for (var i = 1; i <= 70; i++) {
        final next = dropOffset(i / 100);
        expect(next, greaterThanOrEqualTo(last));
        last = next;
      }
    });
  });

  group('host', () {
    Widget host(
      ClockFace face,
      ClockSnapshot snapshot, {
      EffectsLevel? effects,
      bool reduceMotion = false,
    }) => MediaQuery(
      data: MediaQueryData(disableAnimations: reduceMotion),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 760,
          height: 420,
          child: FaceView(
            face: face,
            snapshot: snapshot,
            options: FaceRenderOptions(effects: effects ?? EffectsLevel.full),
          ),
        ),
      ),
    );

    final before = ClockSnapshot(now: DateTime(2026, 9, 10, 21, 39, 59, 990));
    final after = ClockSnapshot(now: DateTime(2026, 9, 10, 21, 40, 0, 4));

    testWidgets('runs frames for the drop, then stops', (tester) async {
      final face = await columnFace();
      await tester.pumpWidget(host(face, before));
      expect(tester.binding.hasScheduledFrame, isFalse);

      await tester.pumpWidget(host(face, after));
      expect(tester.binding.hasScheduledFrame, isTrue);

      // The drop's zero is the ticker's first frame, one after the change.
      await tester.pump();

      // Mid-flight: both figures on screen, still animating, nothing thrown.
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
      expect(tester.binding.hasScheduledFrame, isTrue);

      // Past the 640 ms drop.
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull);
      expect(
        tester.binding.hasScheduledFrame,
        isFalse,
        reason: 'the ticker must stop once the digits land',
      );
    });

    testWidgets('a new battery reading is not a new minute', (tester) async {
      final face = await columnFace();
      await tester.pumpWidget(host(face, after));
      await tester.pumpWidget(
        host(face, ClockSnapshot(now: after.now, batteryPercent: 42)),
      );
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('minimal effects swaps instantly', (tester) async {
      final face = await columnFace();
      await tester.pumpWidget(
        host(face, before, effects: EffectsLevel.minimal),
      );
      await tester.pumpWidget(host(face, after, effects: EffectsLevel.minimal));
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('reduce motion swaps instantly', (tester) async {
      final face = await columnFace();
      await tester.pumpWidget(host(face, before, reduceMotion: true));
      await tester.pumpWidget(host(face, after, reduceMotion: true));
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('renders upright as well as on a dock', (tester) async {
      final face = await columnFace();
      for (final size in const [
        Size(760, 420),
        Size(390, 844),
        Size(150, 96),
      ]) {
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(),
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: Center(
                child: SizedBox(
                  width: size.width,
                  height: size.height,
                  child: FaceView(face: face, snapshot: before),
                ),
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull, reason: '$size');
      }
    });
  });
}
