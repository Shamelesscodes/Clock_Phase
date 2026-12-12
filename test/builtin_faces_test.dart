import 'dart:io';

import 'package:flutter/widgets.dart' show Offset, Size;
import 'package:flutter_test/flutter_test.dart';
import 'package:openclock/data/face_codec.dart';
import 'package:openclock/domain/evaluation_context.dart';
import 'package:openclock/domain/expression_evaluator.dart';
import 'package:openclock/render/face_painter.dart';
import 'package:openclock/data/yaml_codec.dart';
import 'package:openclock/data/face_validator.dart';
import 'package:openclock/data/local/builtin_faces.dart';
import 'package:openclock/domain/clock_element.dart';

/// Guards the bundled designs the way an import is guarded.
///
/// `BuiltInFaces.load` swallows a malformed asset so one bad file cannot take
/// the app down with it — which is right at runtime and useless at build time,
/// because a typo would simply make the face quietly disappear from the grid.
/// This is where that would be noticed.
void main() {
  final directory = Directory('assets/faces');
  // Both forms the loader accepts. Restricting this to `.json` would let a
  // YAML face ship unregistered and untested, which is exactly how one sat in
  // the bundle unreachable for a while.
  final files = directory
      .listSync()
      .whereType<File>()
      .where((f) => BuiltInFaces.extensions.any(f.path.endsWith))
      .toList();

  String idOf(File file) {
    var name = file.uri.pathSegments.last;
    for (final extension in BuiltInFaces.extensions) {
      name = name.replaceAll(extension, '');
    }
    return name;
  }

  test('every bundled face is registered, and every registration exists', () {
    final onDisk = {for (final file in files) idOf(file)};

    expect(
      BuiltInFaces.ids.toSet(),
      onDisk,
      reason:
          'A face asset that is not in `ids` never loads, and an id with '
          'no asset is silently skipped.',
    );
  });

  for (final file in files) {
    final name = file.uri.pathSegments.last;

    test('$name decodes and passes validation', () {
      final source = file.readAsStringSync();

      // YamlCodec reads both forms, JSON being a subset of YAML.
      final face = YamlCodec.decode(source);
      expect(
        FaceValidator.validate(face).errors,
        isEmpty,
        reason: '$name failed validation',
      );
      expect(face.id, idOf(file));
      expect(face.elements, isNotEmpty);

      // Ids have to be unique or the editor cannot address an element, and
      // the layer panel shows two rows that select each other.
      final ids = face.elements.map((e) => e.id).toList();
      expect(
        ids.toSet(),
        hasLength(ids.length),
        reason: 'duplicate id in $name',
      );
    });
  }

  group('the new designs render what they claim', () {
    test('Split Fiction sweeps the hour and inverts what it covers', () {
      final face = FaceCodec.decode(
        File('assets/faces/split_fiction.json').readAsStringSync(),
      );

      final sweep = face.elements.whereType<ShapeElement>().firstWhere(
        (e) => e.id == 'sweep',
      );
      // Last, so it inverts everything beneath it.
      expect(face.elements.last, same(sweep));
      expect(sweep.blendMode, ShapeBlendMode.difference);

      // A difference fill of the two colours' sum swaps them exactly.
      const paper = 0xF4F4F2;
      const ink = 0x0A0A0A;
      expect(sweep.fill! & 0xFFFFFF, paper + ink);
      final times = face.elements.whereType<TimeElement>().toList();
      expect(times, hasLength(2));
      expect(times.every((t) => t.color & 0xFFFFFF == ink), isTrue);

      // Seconds move the edge, so the face ticks once a second — not at
      // the frame rate that `time.progressThroughHour` would ask for.
      expect(face.needsSecondTicks, isTrue);
      final snapshot = ClockSnapshot.preview();
      final context = EvaluationContext(
        snapshot: snapshot,
        canvas: const Size(2340, 1080),
        textScale: 3,
        variables: face.variables,
      );
      final binding = sweep.propertyBindings['sweepAngle']!;
      expect(binding, isNot(contains('progressThrough')));
      final now = snapshot.now;
      expect(
        ExpressionEvaluator.evaluate(binding, context),
        closeTo((now.minute * 60 + now.second) / 10, 1e-9),
      );

      // The slice reaches past every corner of the canvas.
      final radius =
          ExpressionEvaluator.evaluate(
            sweep.propertyBindings['radiusRatio']!,
            context,
          )! *
          1080;
      expect(radius, greaterThan(const Offset(1170, 540).distance));
    });

    test('Ghost Segments lines its phantom up with the live digits', () {
      final face = FaceCodec.decode(
        File('assets/faces/ghost_segments.json').readAsStringSync(),
      );

      final ghost = face.elements.whereType<TextElement>().firstWhere(
        (e) => e.id == 'ghost_digits',
      );
      final live = face.elements.whereType<TimeElement>().firstWhere(
        (e) => e.id == 'time_main',
      );

      // The illusion is a monospaced overlay: same box, same metrics, only
      // the opacity differs. Any drift and the phantom stops reading as the
      // unlit segments of the same panel.
      expect(ghost.text, '88:88');
      expect(ghost.xRatio, live.xRatio);
      expect(ghost.yRatio, live.yRatio);
      expect(ghost.fontSizeSp, live.fontSizeSp);
      expect(ghost.fontFamily, live.fontFamily);
      expect(ghost.fontWeight, live.fontWeight);
      expect(ghost.align, live.align);
      expect(ghost.fontFamily, ClockFontFamily.monospace);
      expect(ghost.opacity, lessThan(live.opacity));
    });

    test('Overprint keeps its discs behind the time', () {
      final face = FaceCodec.decode(
        File('assets/faces/overprint_red.json').readAsStringSync(),
      );

      final timeIndex = face.elements.indexWhere((e) => e.id == 'time_main');
      final discs = [
        for (var i = 0; i < face.elements.length; i++)
          if (face.elements[i] is ShapeElement) i,
      ];

      expect(discs, isNotEmpty);
      // Elements paint in list order, so every decorative shape has to come
      // before the time or it would print over it.
      expect(discs.every((i) => i < timeIndex), isTrue);
    });
  });

  testWidgets('every bundled face loads inside a widget test', (tester) async {
    // The regression this guards is a nasty one, because it fails silently.
    //
    // `rootBundle.loadString` hands anything over 50 KB to `compute()`, and a
    // background isolate never completes inside the fake-async zone a widget
    // test runs in. The first generated face to cross that threshold — 61 KB of
    // arc polygons — hung every test that rendered a face, with no exception
    // and no output to say why. The loader decodes the bytes itself now.
    //
    // A plain `test()` would not catch it: outside fake async the isolate
    // completes and everything looks fine. It has to be `testWidgets`.
    final faces = await BuiltInFaces.load().timeout(
      const Duration(seconds: 10),
      onTimeout: () => throw StateError('a bundled face blocked on an isolate'),
    );

    expect(faces, hasLength(BuiltInFaces.ids.length));
  });
}
