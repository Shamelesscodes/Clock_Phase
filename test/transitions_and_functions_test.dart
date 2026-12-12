import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openclock/data/face_codec.dart';
import 'package:openclock/data/local/builtin_faces.dart';
import 'package:openclock/domain/clock_element.dart';
import 'package:openclock/domain/clock_face.dart';
import 'package:openclock/domain/evaluation_context.dart';
import 'package:openclock/domain/expression_evaluator.dart';
import 'package:openclock/render/face_painter.dart';
import 'package:openclock/render/face_view.dart';

/// Change transitions on any time element, and the expression functions and
/// shape corners added alongside them.
void main() {
  group('expression functions', () {
    final ctx = EvaluationContext(
      snapshot: ClockSnapshot(now: DateTime(2026, 9, 11, 21, 39, 30)),
    );
    double? eval(String e) => ExpressionEvaluator.evaluate(e, ctx);

    test('if picks a branch on a condition', () {
      expect(eval('if(time.hour >= 12, 1, 2)'), 1);
      expect(eval('if(time.hour < 12, 1, 2)'), 2);
    });

    test('if never evaluates the branch it does not take', () {
      // An unknown variable throws when evaluated, so an eager `if` would
      // fail the whole expression here.
      expect(eval('if(1, 5, no.such.value)'), 5);
      expect(eval('if(0, no.such.value, 7)'), 7);
    });

    test('round and ceil', () {
      expect(eval('round(2.5)'), 3);
      expect(eval('round(time.second / 7)'), 4);
      expect(eval('ceil(2.1)'), 3);
    });

    test('validation names an unknown function instead of passing it', () {
      expect(
        ExpressionEvaluator.validate('rnd(time.second)'),
        'Unknown function: rnd',
      );
      expect(
        ExpressionEvaluator.validate('min(1, foo(2))'),
        'Unknown function: foo',
      );
      expect(
        ExpressionEvaluator.validate('clamp(1, 2)'),
        'clamp expects 3 arguments',
      );
      expect(ExpressionEvaluator.validate('if(time.hour > 12, 1, 0)'), isNull);
      expect(ExpressionEvaluator.validate('math.round(1.5)'), isNull);
    });
  });

  group('rectangle corners', () {
    test('default to the rounding rectangles always had', () {
      final shape = ShapeElement(shapeType: ShapeType.rectangle);
      expect(shape.cornerRadiusRatio, 0.12);
      expect(shape.toJson().containsKey('cornerRadiusRatio'), isFalse);
    });

    test('square corners are written and read back', () {
      final json = ShapeElement(
        shapeType: ShapeType.rectangle,
        cornerRadiusRatio: 0,
      ).toJson();
      expect(json['cornerRadiusRatio'], 0.0);
      final face = FaceCodec.fromMap({
        'id': 'f',
        'name': 'F',
        'elements': [json],
      });
      expect((face.elements.single as ShapeElement).cornerRadiusRatio, 0.0);
    });
  });

  group('transitions', () {
    const size = Size(320, 180);
    final before = ClockSnapshot(now: DateTime(2026, 9, 11, 21, 39));
    final after = ClockSnapshot(now: DateTime(2026, 9, 11, 21, 40));

    ClockFace faceWith(TimeElement element) => ClockFace(
      id: 't',
      name: 'T',
      author: const Author(name: 'Tester'),
      background: const SolidBackground(0xFF000000),
      elements: [element],
    );

    const free = TimeElement(
      id: 'free',
      format24h: 'mm',
      format12h: 'mm',
      fontSizeSp: 80,
      fontFamily: ClockFontFamily.sansSerif,
      fontWeight: ClockFontWeight.bold,
      color: 0xFFFFFFFF,
    );
    // Tests draw every glyph as a solid square, so a fitted figure would fill
    // its whole cell and a drop would slide white over white. A low fill
    // leaves the cell room to show the movement.
    final celled = free.copyWith(
      cellWidthRatio: 0.5,
      cellHeightRatio: 0.8,
      cellFill: 0.4,
    );

    Future<Uint8List> render(
      WidgetTester tester,
      ClockFace face,
      ClockSnapshot snapshot, {
      ClockSnapshot? previous,
      double? since,
    }) async {
      final recorder = ui.PictureRecorder();
      FaceElementsPainter(
        face: face,
        snapshot: snapshot,
        options: FaceRenderOptions.preview,
        previousSnapshot: previous,
        sinceChange: since == null ? null : ValueNotifier(since),
      ).paint(Canvas(recorder), size);
      final picture = recorder.endRecording();
      final image = picture.toImageSync(
        size.width.toInt(),
        size.height.toInt(),
      );
      picture.dispose();
      final bytes = await tester.runAsync(image.toByteData);
      image.dispose();
      return bytes!.buffer.asUint8List();
    }

    for (final kind in [
      TimeTransition.drop,
      TimeTransition.fade,
      TimeTransition.flip,
    ]) {
      for (final (label, base) in [
        ('free-standing', free),
        ('celled', celled),
      ]) {
        testWidgets('$kind on a $label readout moves, then settles', (
          tester,
        ) async {
          final face = faceWith(base.copyWith(transition: kind));
          final atRest = await render(tester, face, after);
          final midway = await render(
            tester,
            face,
            after,
            previous: before,
            since: 0.3 * base.transitionDurationMs,
          );
          final landed = await render(
            tester,
            face,
            after,
            previous: before,
            since: base.transitionDurationMs.toDouble(),
          );
          expect(
            listEquals(midway, atRest),
            isFalse,
            reason: 'nothing moved 30% of the way through',
          );
          expect(
            listEquals(landed, atRest),
            isTrue,
            reason: 'the element did not come to rest as its new reading',
          );
        });
      }
    }

    testWidgets('a drop starts exactly where the old reading rested', (
      tester,
    ) async {
      final face = faceWith(celled.copyWith(transition: TimeTransition.drop));
      final oldAtRest = await render(tester, face, before);
      final start = await render(
        tester,
        face,
        after,
        previous: before,
        since: 0,
      );
      expect(listEquals(start, oldAtRest), isTrue);
    });

    testWidgets('an unchanged reading does not move', (tester) async {
      // 21:39 -> 21:40 changes the minutes, not the hours.
      final face = faceWith(
        free.copyWith(
          format24h: 'HH',
          format12h: 'hh',
          transition: TimeTransition.flip,
        ),
      );
      final atRest = await render(tester, face, after);
      final midway = await render(
        tester,
        face,
        after,
        previous: before,
        since: 300,
      );
      expect(listEquals(midway, atRest), isTrue);
    });
  });

  group('Flip Deck', () {
    testWidgets('flips its hour and minute cards, not its seconds', (
      tester,
    ) async {
      final face = (await BuiltInFaces.byId('flip_deck'))!;
      final flipping = face.elements
          .whereType<TimeElement>()
          .where((e) => e.transition == TimeTransition.flip)
          .map((e) => e.id);
      expect(flipping, ['time_hour', 'time_minute']);
      expect(face.hasTransitions, isTrue);
      expect(face.hasSecondTransitions, isFalse);
    });

    testWidgets('runs frames for a minute change and stops', (tester) async {
      final face = (await BuiltInFaces.byId('flip_deck'))!;
      Widget host(DateTime now) => MediaQuery(
        data: const MediaQueryData(),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 760,
            height: 420,
            child: FaceView(
              face: face,
              snapshot: ClockSnapshot(now: now),
            ),
          ),
        ),
      );

      await tester.pumpWidget(host(DateTime(2026, 9, 11, 21, 39, 59)));
      // A new second is not a new minute: nothing to flip.
      await tester.pumpWidget(host(DateTime(2026, 9, 11, 21, 39, 59, 500)));
      expect(tester.binding.hasScheduledFrame, isFalse);

      await tester.pumpWidget(host(DateTime(2026, 9, 11, 21, 40, 0, 4)));
      expect(tester.binding.hasScheduledFrame, isTrue);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 320));
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.binding.hasScheduledFrame, isFalse);
    });
  });
}
