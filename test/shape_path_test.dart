import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openclock/data/face_codec.dart';
import 'package:openclock/data/face_validator.dart';
import 'package:openclock/data/yaml_codec.dart';
import 'package:openclock/domain/clock_element.dart';
import 'package:openclock/domain/clock_face.dart';
import 'package:openclock/domain/evaluation_context.dart';
import 'package:openclock/domain/expression_evaluator.dart';
import 'package:openclock/domain/path_data.dart';
import 'package:openclock/render/face_painter.dart';

ClockFace faceWith({
  List<ClockElement> elements = const [],
  Map<String, String> variables = const {},
  Map<String, String> paths = const {},
}) => ClockFace(
  id: 'shapes',
  name: 'Shapes',
  author: const Author(name: 'T'),
  elements: elements,
  variables: variables,
  paths: paths,
);

void main() {
  group('path data', () {
    test('reads absolute and relative commands into absolute points', () {
      final commands = PathData.parse('M0.1 0.2 l0.3 0 V0.5 h-0.2 z m0.5 0.5');
      expect(commands, hasLength(6));
      expect((commands[1] as LineTo).x, closeTo(0.4, 1e-9));
      expect((commands[2] as LineTo).y, 0.5);
      expect((commands[3] as LineTo).x, closeTo(0.2, 1e-9));
      expect(commands[4], isA<ClosePath>());
      // After Z the current point is the subpath's start, as in SVG.
      final move = commands[5] as MoveTo;
      expect(move.x, closeTo(0.6, 1e-9));
      expect(move.y, closeTo(0.7, 1e-9));
    });

    test('repeats a command for extra arguments, as SVG does', () {
      final commands = PathData.parse('M0 0 1 0 1 1 L0 1 0.5 0.5');
      expect(commands.whereType<MoveTo>(), hasLength(1));
      expect(commands.whereType<LineTo>(), hasLength(4));
    });

    test('reads compact numbers and arc flags', () {
      final commands = PathData.parse('M.5.5a.25.25 0 01.5-.5');
      final arc = commands[1] as ArcTo;
      expect(arc.rx, 0.25);
      expect(arc.largeArc, isFalse);
      expect(arc.clockwise, isTrue);
      expect(arc.x, closeTo(1.0, 1e-9));
      expect(arc.y, closeTo(0.0, 1e-9));
    });

    test('reads curves and exponents', () {
      final commands = PathData.parse('M0 0 C0 1 1 1 1 0 Q0.5 -1e-1 0 0');
      expect(commands[1], isA<CubicTo>());
      expect((commands[2] as QuadTo).y1, closeTo(-0.1, 1e-12));
    });

    test('splices in named paths', () {
      final library = {
        'square': 'M0 0 H1 V1 H0 Z',
        'two': '@square M2 2 H3 V3 Z',
      };
      final commands = PathData.parse('@two', library: library);
      expect(commands.whereType<MoveTo>(), hasLength(2));
      expect(PathData.references('@two @square x'), {'two', 'square'});
    });

    for (final (source, library, reason) in [
      ('L1 1', const <String, String>{}, 'must begin with M'),
      ('M0 0 S1 1 2 2', const <String, String>{}, 'Unknown path command'),
      ('M0 0 L1', const <String, String>{}, 'Expected a number'),
      ('M0 0 A1 1 0 2 1 1 1', const <String, String>{}, 'arc flag'),
      ('@nope', const <String, String>{}, 'No path named'),
      ('@a', {'a': '@b', 'b': '@a'}, 'loop'),
    ]) {
      test('rejects "$source"', () {
        expect(
          PathData.validate(source, library: library),
          contains(reason),
        );
      });
    }

    test('caps the commands a path can expand to', () {
      // Each definition is short; it is the expansion that is too big.
      final lines = 'M0 0 ${List.filled(1000, 'L0 0').join(' ')}';
      expect(
        PathData.validate('@x @x @x @x @x', library: {'x': lines}),
        contains('more than'),
      );
    });
  });

  group('the face document', () {
    final face = faceWith(
      variables: {'cell': 'min(0.2*canvas.width, 0.4*canvas.height)'},
      paths: {'ring': 'M1 0.5 A0.5 0.5 0 1 1 0 0.5 A0.5 0.5 0 1 1 1 0.5 Z'},
      elements: const [
        ShapeElement(
          id: 'p',
          shapeType: ShapeType.path,
          pathData: '@ring',
          fillRule: ShapeFillRule.evenOdd,
          clipPath: 'M0 0 H0.5 V1 H0 Z',
          cutPath: 'M0.4 0 H0.6 V1 H0.4 Z',
          propertyBindings: {'radiusRatio': 'var.cell/canvas.shortestSide'},
        ),
      ],
    );

    test('survives a JSON round trip', () {
      final back = FaceCodec.decode(FaceCodec.encode(face));
      expect(back.variables, face.variables);
      expect(back.paths, face.paths);
      final shape = back.elements.single as ShapeElement;
      expect(shape.shapeType, ShapeType.path);
      expect(shape.pathData, '@ring');
      expect(shape.fillRule, ShapeFillRule.evenOdd);
      expect(shape.clipPath, 'M0 0 H0.5 V1 H0 Z');
      expect(shape.cutPath, 'M0.4 0 H0.6 V1 H0.4 Z');
    });

    test('survives a YAML round trip, as a fixed point', () {
      final once = YamlCodec.encode(face, withHeader: false);
      final back = YamlCodec.decode(once);
      expect(back.paths, face.paths);
      expect(back.variables, face.variables);
      expect(YamlCodec.encode(back, withHeader: false), once);
    });

    test('a face without them serializes as it always did', () {
      final plain = FaceCodec.encode(faceWith());
      expect(plain, isNot(contains('"variables"')));
      expect(plain, isNot(contains('"paths"')));
    });

    test('an expression may be written with = or as a number', () {
      final back = FaceCodec.decode('''{
        "id": "v", "name": "V", "author": {"name": "T"},
        "variables": {"a": "=1 + 1", "b": 0.5}
      }''');
      expect(back.variables, {'a': '1 + 1', 'b': '0.5'});
    });

    test('passes the validator', () {
      final result = FaceValidator.validate(face);
      expect(result.isValid, isTrue, reason: result.errors.join('\n'));
    });
  });

  group('the validator', () {
    List<String> errorsOf(ClockFace face) => FaceValidator.validate(face).errors;

    test('rejects a PATH shape with no outline', () {
      expect(
        errorsOf(
          faceWith(
            elements: const [ShapeElement(id: 'p', shapeType: ShapeType.path)],
          ),
        ),
        contains(contains('no path data')),
      );
    });

    test('rejects a malformed clip or cut, naming the property', () {
      final errors = errorsOf(
        faceWith(
          elements: const [
            ShapeElement(id: 'p', clipPath: 'M0 0 Q1', cutPath: '@missing'),
          ],
        ),
      );
      expect(errors, contains(contains('clipPath')));
      expect(errors, contains(contains('cutPath')));
    });

    test('rejects an unknown or looping variable', () {
      expect(
        errorsOf(
          faceWith(
            elements: const [
              ShapeElement(id: 's', propertyBindings: {'x': 'var.nope'}),
            ],
          ),
        ),
        contains(contains('Unknown variable')),
      );
      expect(
        errorsOf(faceWith(variables: {'a': 'var.b + 1', 'b': 'var.a'})),
        contains(contains('loop')),
      );
    });

    test('rejects badly named paths and variables', () {
      final errors = errorsOf(
        faceWith(variables: {'2x': '1'}, paths: {'my-path': 'M0 0 H1 Z'}),
      );
      expect(errors, contains(contains('Variable name "2x"')));
      expect(errors, contains(contains('Path name "my-path"')));
    });
  });

  group('expressions', () {
    EvaluationContext context(Map<String, String> variables, {int second = 0}) =>
        EvaluationContext(
          snapshot: ClockSnapshot(now: DateTime(2026, 1, 9, 9, 41, second)),
          canvas: const Size(1000, 500),
          variables: variables,
        );

    test('oneOf tests membership', () {
      final ctx = context(const {});
      expect(ExpressionEvaluator.evaluate('oneOf(time.minute, 1, 41)', ctx), 1);
      expect(ExpressionEvaluator.evaluate('oneOf(time.minute, 1, 2, 3)', ctx), 0);
      expect(ExpressionEvaluator.validate('oneOf(1)'), contains('expects 2'));
    });

    test('variables read other variables', () {
      final ctx = context({
        'cell': 'min(0.2*canvas.width, 0.4*canvas.height)',
        'twice': 'var.cell * 2',
      });
      expect(ExpressionEvaluator.evaluate('var.twice + 1', ctx), 401);
    });

    test('a looping variable has no value rather than hanging', () {
      final ctx = context({'a': 'var.b', 'b': 'var.a'});
      expect(ExpressionEvaluator.evaluate('var.a', ctx), isNull);
    });

    test('a variable on the seconds makes the face tick every second', () {
      final ticking = faceWith(
        variables: {'sweep': 'time.second * 6'},
        elements: const [
          ShapeElement(id: 's', propertyBindings: {'rotation': 'var.sweep'}),
        ],
      );
      expect(ticking.needsSecondTicks, isTrue);
      expect(faceWith(variables: {'sweep': 'time.second * 6'}).needsSecondTicks, isFalse);
    });
  });

  testWidgets('a path is drawn with its hole, clip and cut', (tester) async {
    const size = Size(200, 200);
    final face = faceWith(
      paths: {
        'ring':
            'M0.95 0.5 A0.45 0.45 0 1 1 0.05 0.5 A0.45 0.45 0 1 1 0.95 0.5 Z '
            'M0.75 0.5 A0.25 0.25 0 1 1 0.25 0.5 A0.25 0.25 0 1 1 0.75 0.5 Z',
      },
      elements: const [
        ShapeElement(
          id: 'ring',
          shapeType: ShapeType.path,
          widthRatio: 0,
          heightRatio: 0,
          radiusRatio: 0.5,
          pathData: '@ring',
          fillRule: ShapeFillRule.evenOdd,
          fill: 0xFFFFFFFF,
          // Only the left half, with a bar cut across the middle of it.
          clipPath: 'M0 0 H0.5 V1 H0 Z',
          cutPath: 'M0 0.45 H1 V0.55 H0 Z',
        ),
      ],
    );

    final recorder = ui.PictureRecorder();
    FaceElementsPainter(
      face: face,
      snapshot: ClockSnapshot.preview(),
      options: FaceRenderOptions.preview,
    ).paint(Canvas(recorder), size);
    final picture = recorder.endRecording();
    final image = picture.toImageSync(200, 200);
    picture.dispose();
    final bytes = (await tester.runAsync(image.toByteData))!;
    image.dispose();

    int alphaAt(int x, int y) => bytes.getUint8((y * 200 + x) * 4 + 3);

    expect(alphaAt(130, 30), 0, reason: 'the clip keeps only the left half');
    expect(alphaAt(30, 70), 255, reason: 'the ring, left of the clip line');
    expect(alphaAt(30, 100), 0, reason: 'the cut');
    expect(alphaAt(70, 70), 0, reason: 'the hole');
    expect(alphaAt(170, 70), 0, reason: 'the ring, right of the clip line');
  });

  test('a slice and its blend mode survive a round trip', () {
    final face = faceWith(
      elements: const [
        ShapeElement(
          id: 'pie',
          shapeType: ShapeType.circle,
          sweepAngle: 135,
          blendMode: ShapeBlendMode.difference,
          fill: 0xFFFEFEFC,
        ),
      ],
    );
    final json = FaceCodec.encode(face);
    expect(json, contains('"sweepAngle"'));
    expect(json, contains('"DIFFERENCE"'));
    final back = FaceCodec.decode(json).elements.single as ShapeElement;
    expect(back.sweepAngle, 135);
    expect(back.blendMode, ShapeBlendMode.difference);

    final whole = FaceCodec.encode(
      faceWith(elements: const [ShapeElement(id: 'pie')]),
    );
    expect(whole, isNot(contains('"sweepAngle"')));
    expect(whole, isNot(contains('"blendMode"')));
  });

  test('a blended shape is blended once, as a layer, not draw by draw', () {
    final canvas = _RecordingCanvas();
    FaceElementsPainter(
      face: faceWith(
        elements: const [
          ShapeElement(
            id: 'sweep',
            shapeType: ShapeType.circle,
            sweepAngle: 294,
            blendMode: ShapeBlendMode.difference,
            fill: 0xFFFEFEFC,
          ),
        ],
      ),
      snapshot: ClockSnapshot.preview(),
      options: FaceRenderOptions.preview,
    ).paint(canvas, const Size(1280, 590));

    // A GPU renderer tessellates a big fill into triangles whose edges overlap
    // by a pixel; blended per draw, those pixels invert twice and leave a
    // hairline across the screen.
    expect(canvas.layerModes, [BlendMode.difference]);
    expect(canvas.drawModes, isNotEmpty);
    expect(canvas.drawModes.every((m) => m == BlendMode.srcOver), isTrue);
  });

  testWidgets('a difference slice swaps the two colours under it', (
    tester,
  ) async {
    const size = Size(200, 200);
    final face = faceWith(
      elements: const [
        ShapeElement(
          id: 'paper',
          shapeType: ShapeType.rectangle,
          widthRatio: 1,
          heightRatio: 1,
          cornerRadiusRatio: 0,
          fill: 0xFFF4F4F2,
        ),
        ShapeElement(
          id: 'ink',
          shapeType: ShapeType.rectangle,
          yRatio: 0.25,
          widthRatio: 1,
          heightRatio: 0.1,
          cornerRadiusRatio: 0,
          fill: 0xFF0A0A0A,
        ),
        // A quarter, twelve to three: the top-right of the canvas.
        ShapeElement(
          id: 'sweep',
          shapeType: ShapeType.circle,
          widthRatio: 0,
          heightRatio: 0,
          radiusRatio: 1,
          sweepAngle: 90,
          blendMode: ShapeBlendMode.difference,
          fill: 0xFFFEFEFC,
        ),
      ],
    );

    final recorder = ui.PictureRecorder();
    FaceElementsPainter(
      face: face,
      snapshot: ClockSnapshot.preview(),
      options: FaceRenderOptions.preview,
    ).paint(Canvas(recorder), size);
    final picture = recorder.endRecording();
    final image = picture.toImageSync(200, 200);
    picture.dispose();
    final bytes = (await tester.runAsync(image.toByteData))!;
    image.dispose();

    int rgbAt(int x, int y) {
      final i = (y * 200 + x) * 4;
      return bytes.getUint8(i) << 16 |
          bytes.getUint8(i + 1) << 8 |
          bytes.getUint8(i + 2);
    }

    expect(rgbAt(40, 150), 0xF4F4F2, reason: 'paper outside the slice');
    expect(rgbAt(40, 50), 0x0A0A0A, reason: 'ink outside the slice');
    expect(rgbAt(160, 150), 0xF4F4F2, reason: 'below three o\'clock');
    expect(rgbAt(160, 20), 0x0A0A0A, reason: 'paper inverted to ink');
    expect(rgbAt(160, 50), 0xF4F4F2, reason: 'ink inverted to paper');
  });
}

/// Notes the blend of every layer and draw; ignores everything else.
class _RecordingCanvas implements Canvas {
  final layerModes = <BlendMode>[];
  final drawModes = <BlendMode>[];

  @override
  void saveLayer(Rect? bounds, Paint paint) => layerModes.add(paint.blendMode);

  @override
  void drawArc(Rect r, double start, double sweep, bool center, Paint paint) =>
      drawModes.add(paint.blendMode);

  @override
  void drawCircle(Offset c, double radius, Paint paint) =>
      drawModes.add(paint.blendMode);

  @override
  void drawPath(Path path, Paint paint) => drawModes.add(paint.blendMode);

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
