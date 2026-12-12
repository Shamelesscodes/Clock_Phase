import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:openclock/data/local/builtin_faces.dart';
import 'package:openclock/domain/app_settings.dart';
import 'package:openclock/domain/clock_element.dart';
import 'package:openclock/domain/evaluation_context.dart';
import 'package:openclock/domain/expression_evaluator.dart';
import 'package:openclock/render/burn_in.dart';
import 'package:openclock/render/face_painter.dart';

void main() {
  // Reading bundled assets goes through rootBundle, which needs the binding.
  // Without this the loader's catch swallows the failure and every built-in
  // silently resolves to null.
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AmbientOrientation', () {
    test('defaults to landscape and round-trips through copyWith', () {
      const settings = AppSettings();
      expect(settings.orientation, AmbientOrientation.landscape);

      final portrait = settings.copyWith(
        orientation: AmbientOrientation.portrait,
      );
      expect(portrait.orientation, AmbientOrientation.portrait);
      expect(portrait, isNot(settings));
      // Unrelated fields survive.
      expect(portrait.refreshRateHz, settings.refreshRateHz);
    });

    test('every option is described for the settings list', () {
      for (final orientation in AmbientOrientation.values) {
        expect(orientation.title, isNotEmpty);
        expect(orientation.description, isNotEmpty);
      }
    });
  });

  group('custom time patterns', () {
    test('a hand-written pattern passes through untouched', () {
      // The flip face renders one field per element; synthesising a full time
      // string from the toggles would destroy that.
      const hour = TimeElement(
        id: 'h',
        format24h: 'HH',
        format12h: 'hh',
        formatMode: TimeFormatMode.hour24,
        showSeconds: false,
      );
      const minute = TimeElement(
        id: 'm',
        format24h: 'mm',
        format12h: 'mm',
        formatMode: TimeFormatMode.hour24,
      );
      const second = TimeElement(
        id: 's',
        format24h: 'ss',
        format12h: 'ss',
        formatMode: TimeFormatMode.hour24,
      );

      expect(hour.resolvePattern(systemIs24Hour: true), 'HH');
      expect(minute.resolvePattern(systemIs24Hour: true), 'mm');
      // 'ss' must survive even though showSeconds governs the stock patterns.
      expect(second.resolvePattern(systemIs24Hour: true), 'ss');
    });

    test('a custom pattern ignores the seconds and AM/PM toggles', () {
      const element = TimeElement(
        id: 'h',
        format24h: 'HH',
        formatMode: TimeFormatMode.hour24,
        showSeconds: true,
        showAmPm: true,
      );
      expect(element.resolvePattern(systemIs24Hour: true), 'HH');
    });

    test('stock patterns still respond to the toggles', () {
      const element = TimeElement(id: 't', showSeconds: false);
      expect(element.resolvePattern(systemIs24Hour: true), 'HH:mm');
      expect(element.resolvePattern(systemIs24Hour: false), 'hh:mm a');

      expect(const TimeElement(id: 't').usesStockPattern, isTrue);
      expect(
        const TimeElement(id: 't', format24h: 'HH').usesStockPattern,
        isFalse,
      );
    });

    test('the custom pattern of each side is chosen independently', () {
      const element = TimeElement(
        id: 't',
        format24h: 'HH',
        formatMode: TimeFormatMode.hour12,
        showSeconds: false,
      );
      // 12-hour side is stock, so the toggles govern it.
      expect(element.resolvePattern(systemIs24Hour: false), 'hh:mm a');
    });
  });

  group('flip deck face', () {
    test('parses with one field per card and ticks every second', () async {
      final face = await BuiltInFaces.byId('flip_deck');
      expect(face, isNotNull);

      final times = face!.elements.whereType<TimeElement>().toList();
      expect(times.map((e) => e.format24h), containsAll(['HH', 'mm', 'ss']));

      // A visible seconds field means the ambient screen must tick at 1 Hz.
      expect(face.needsSecondTicks, isTrue);
      // Not pinned to an orientation: the layout is written against
      // `canvas.isLandscape`, so the one design serves both.
      expect(face.metadata.containsKey('orientation'), isFalse);
    });

    /// [id]'s bound properties on [canvas], as the painter would resolve them.
    Future<Map<String, double>> resolve(
      String id,
      Size canvas, [
      double sizeScale = 1.0,
    ]) async {
      final face = (await BuiltInFaces.byId('flip_deck'))!;
      final element = face.elements.firstWhere((e) => e.id == id);
      final context = EvaluationContext(
        snapshot: ClockSnapshot.preview(),
        canvas: canvas,
        textScale: (canvas.shortestSide / 360.0) * sizeScale,
        variables: face.variables,
      );
      return {
        for (final entry in element.propertyBindings.entries)
          entry.key: ExpressionEvaluator.evaluate(entry.value, context)!,
      };
    }

    test('stacks upright and sits side by side on a wide screen', () async {
      final upright = await resolve('card_hour', const Size(592, 1280));
      expect(upright['x'], closeTo(0.5, 0.001));
      expect(upright['y']!, lessThan(0.5));

      final hourOnItsSide = await resolve('card_hour', const Size(760, 470));
      final minuteOnItsSide = await resolve(
        'card_minute',
        const Size(760, 470),
      );
      expect(hourOnItsSide['x']!, lessThan(0.5));
      expect(minuteOnItsSide['x']!, greaterThan(0.5));
      expect(hourOnItsSide['y'], closeTo(0.5, 0.001));
    });

    test('its cards are square and stay on the canvas', () async {
      for (final (label, canvas) in const [
        ('upright', Size(1080, 2340)),
        ('full bleed', Size(2340, 1080)),
        ('dock pane', Size(1357, 1080)),
        ('thumbnail', Size(230, 190)),
      ]) {
        for (final id in ['card_hour', 'card_minute']) {
          final card = await resolve(id, canvas, 1.28);
          final width = card['widthRatio']! * canvas.width;
          final height = card['heightRatio']! * canvas.height;
          final cx = card['x']! * canvas.width;
          final cy = card['y']! * canvas.height;
          final where = '$id, $label';
          expect(width, closeTo(height, 0.01), reason: '$where is not square');
          expect(cx - width / 2, greaterThanOrEqualTo(0), reason: where);
          expect(cx + width / 2, lessThanOrEqualTo(canvas.width), reason: where);
          expect(cy - height / 2, greaterThanOrEqualTo(0), reason: where);
          expect(
            cy + height / 2,
            lessThanOrEqualTo(canvas.height),
            reason: where,
          );
        }
      }
    });

    test('the figures fill the card without running past it', () async {
      final face = (await BuiltInFaces.byId('flip_deck'))!;
      final hour =
          face.elements.firstWhere((e) => e.id == 'time_hour') as TimeElement;
      const canvas = Size(1080, 2340);
      final card = await resolve('card_hour', canvas);
      final cell = await resolve('time_hour', canvas);
      final side = card['widthRatio']! * canvas.width;

      // Once the cell is narrowed with the figures, it clips at the card.
      expect(
        cell['cellWidthRatio']! * canvas.width * hour.scaleX,
        closeTo(side, 0.5),
      );
      // Fitted by height: Rubik's figures stand 0.7 em tall.
      final fontSize =
          hour.cellFill * cell['cellHeightRatio']! * canvas.height / 0.7;
      expect(0.7 * fontSize / side, closeTo(0.625, 0.01));
      // Rubik Bold's widest pair, "44", is 1.364 em. Narrowed, it still fits.
      expect(1.364 * fontSize * hour.scaleX, lessThan(side * 0.9));
    });

    test('its cards and seams are ordered behind the digits', () async {
      final face = (await BuiltInFaces.byId('flip_deck'))!;
      final ids = face.elements.map((e) => e.id).toList();
      // A card must be painted before the numeral that sits on it.
      expect(ids.indexOf('card_hour'), lessThan(ids.indexOf('time_hour')));
      expect(ids.indexOf('card_minute'), lessThan(ids.indexOf('time_minute')));
      // The seam is the flip line, so it sits on top of the numeral.
      expect(ids.indexOf('time_hour'), lessThan(ids.indexOf('seam_hour')));
    });
  });

  group('PixelDimmingPainter tiling', () {
    test('cell stays one physical pixel across densities', () {
      for (final ratio in [1.0, 2.0, 2.75, 3.0, 4.0]) {
        final painter = PixelDimmingPainter(
          gridPhase: 0,
          devicePixelRatio: ratio,
        );
        expect(painter.cellSize * ratio, closeTo(1.0, 1e-9));
      }
    });

    test('repaints only when something it draws changed', () {
      const base = PixelDimmingPainter(gridPhase: 0, devicePixelRatio: 3);
      expect(
        base.shouldRepaint(
          const PixelDimmingPainter(gridPhase: 0, devicePixelRatio: 3),
        ),
        isFalse,
      );
      expect(
        base.shouldRepaint(
          const PixelDimmingPainter(gridPhase: 1, devicePixelRatio: 3),
        ),
        isTrue,
      );
    });
  });
}
