import 'package:flutter_test/flutter_test.dart';
import 'package:openclock/data/face_codec.dart';
import 'package:openclock/data/yaml_codec.dart';
import 'package:openclock/domain/clock_element.dart';
import 'package:openclock/domain/clock_face.dart';

ClockFace sampleFace() => const ClockFace(
  id: 'sample',
  name: 'Sample Face',
  author: Author(name: 'Tester', id: 'tester'),
  description: 'A face: with a colon',
  background: SolidBackground(0xFF101018),
  elements: [
    TimeElement(id: 'time', xRatio: 0.5, yRatio: 0.4, color: 0xFF4EECD5),
    TextElement(id: 'label', text: 'no', color: 0xFFFFFFFF),
  ],
  metadata: {'category': 'Minimal'},
);

void main() {
  group('encode', () {
    test('round-trips a face through YAML', () {
      final face = sampleFace();
      final decoded = YamlCodec.decode(YamlCodec.encode(face));

      // The JSON form is the schema, so matching it means nothing was lost or
      // invented on the way through YAML.
      expect(FaceCodec.encode(decoded), FaceCodec.encode(face));
    });

    test('quotes colours so they are not read as comments', () {
      final yaml = YamlCodec.encode(sampleFace());

      expect(yaml, contains("color: '#4EECD5'"));
      expect(YamlCodec.decode(yaml).elements.first.color, 0xFF4EECD5);
    });

    test('quotes values that would otherwise parse as another type', () {
      final yaml = YamlCodec.encode(sampleFace());

      // "no" is a YAML 1.1 boolean, and the description contains ": ".
      expect(yaml, contains("text: 'no'"));
      expect(yaml, contains("description: 'A face: with a colon'"));

      final decoded = YamlCodec.decode(yaml);
      expect(decoded.elements.whereType<TextElement>().single.text, 'no');
      expect(decoded.description, 'A face: with a colon');
    });

    test('emits a header that survives a round trip', () {
      final yaml = YamlCodec.encode(sampleFace());

      expect(yaml, startsWith('# OpenClock face'));
      expect(YamlCodec.decode(yaml).id, 'sample');
    });

    test('omits the header on request', () {
      expect(
        YamlCodec.encode(sampleFace(), withHeader: false),
        isNot(startsWith('#')),
      );
    });

    test('canonical form is stable across a round trip', () {
      final once = YamlCodec.encode(sampleFace(), withHeader: false);
      final twice = YamlCodec.encode(YamlCodec.decode(once), withHeader: false);

      // The code editor decides whether a typed edit changed anything by
      // comparing these two strings, so a re-encode has to be a fixed point.
      expect(twice, once);
    });
  });

  group('decode', () {
    test('reads JSON, because JSON is valid YAML', () {
      final json = FaceCodec.encode(sampleFace());
      final decoded = YamlCodec.decode(json);

      expect(FaceCodec.encode(decoded), FaceCodec.encode(sampleFace()));
    });

    test('reads hand-written YAML without quotes or braces', () {
      const source = '''
id: handwritten
name: Handwritten
author:
  name: Someone
elements:
  - type: TIME
    id: t
    x: 0.5
    y: 0.45
    color: '#FF0000'
''';
      final face = YamlCodec.decode(source);

      expect(face.id, 'handwritten');
      expect(face.author.name, 'Someone');
      expect(face.elements.single.color, 0xFFFF0000);
    });

    test('reports the line and column of a syntax error', () {
      const broken = '''
id: broken
name: Broken
elements:
  - type: TIME
   id: bad
''';
      expect(
        () => YamlCodec.decode(broken),
        throwsA(
          isA<YamlFormatException>()
              .having((e) => e.line, 'line', isNotNull)
              .having((e) => e.hasPosition, 'hasPosition', isTrue),
        ),
      );
    });

    test('rejects an unquoted colour as a missing value, not a crash', () {
      // `color: ###` is a key with a comment for a value, so the colour reads
      // as null and falls back rather than taking the document down.
      const source = '''
id: hash
name: Hash
elements:
  - type: TEXT
    id: t
    color: ###
    text: hi
''';
      expect(YamlCodec.decode(source).elements.single.color, kDefaultAccent);
    });

    test('reports a missing required field without a position', () {
      expect(
        () => YamlCodec.decode('name: No Id\n'),
        throwsA(
          isA<YamlFormatException>()
              .having((e) => e.message, 'message', contains('id'))
              .having((e) => e.hasPosition, 'hasPosition', isFalse),
        ),
      );
    });

    test('rejects an empty document', () {
      expect(
        () => YamlCodec.decode('   \n'),
        throwsA(isA<YamlFormatException>()),
      );
    });

    test('rejects a document that is not a mapping', () {
      expect(
        () => YamlCodec.decode('- one\n- two\n'),
        throwsA(
          isA<YamlFormatException>().having(
            (e) => e.message,
            'message',
            contains('mapping'),
          ),
        ),
      );
    });

    test('rejects an oversized document before parsing it', () {
      final huge = 'id: x\nname: y\ndescription: ${'a' * 600 * 1024}\n';
      expect(
        () => YamlCodec.decode(huge),
        throwsA(
          isA<YamlFormatException>().having(
            (e) => e.message,
            'message',
            contains('limit'),
          ),
        ),
      );
    });
  });

  group('animation', () {
    test('round-trips an animation block', () {
      const source = '''
id: animated
name: Animated
elements:
  - type: TEXT
    id: t
    text: hi
    animation:
      type: PULSE_GLOW
      durationMs: 1500
      curve: EASE_IN_OUT
      from: 0.2
      to: 1.4
      pauseOnBattery: true
''';
      final animation = YamlCodec.decode(source).elements.single.animation;

      expect(animation, isNotNull);
      expect(animation!.type, ElementAnimationType.pulseGlow);
      expect(animation.durationMs, 1500);
      expect(animation.curve, ElementAnimationCurve.easeInOut);
      expect(animation.from, 0.2);
      expect(animation.to, 1.4);
      expect(animation.pauseOnBattery, isTrue);

      final again = YamlCodec.decode(
        YamlCodec.encode(YamlCodec.decode(source)),
      );
      expect(again.elements.single.animation, animation);
    });

    test('accepts camelCase curve names as well as schema tokens', () {
      ElementAnimationCurve curveOf(String written) => YamlCodec.decode('''
id: a
name: A
elements:
  - type: TEXT
    id: t
    animation:
      type: FADE
      curve: $written
''').elements.single.animation!.curve;

      expect(curveOf('EASE_IN_OUT'), ElementAnimationCurve.easeInOut);
      expect(curveOf('easeInOut'), ElementAnimationCurve.easeInOut);
      expect(curveOf('ease-in-out'), ElementAnimationCurve.easeInOut);
      // Unknown curves fall back rather than failing the face.
      expect(curveOf('somethingElse'), ElementAnimationCurve.easeInOut);
    });

    test('leaves an element static when the animation type is unknown', () {
      const source = '''
id: a
name: A
elements:
  - type: TEXT
    id: t
    animation:
      type: TELEPORT
''';
      expect(YamlCodec.decode(source).elements.single.animation, isNull);
    });

    test('clamps a runaway duration rather than honouring it', () {
      final fast = ElementAnimation(
        type: ElementAnimationType.fade,
        durationMs: 1,
      );
      final slow = ElementAnimation(
        type: ElementAnimationType.fade,
        durationMs: 999999,
      );

      expect(fast.durationMs, ElementAnimation.minDurationMs);
      expect(slow.durationMs, ElementAnimation.maxDurationMs);
    });

    test('an unanimated face stays byte-identical to before', () {
      // Animations are only emitted when present, so adding the feature must
      // not have changed what an existing face serializes to. Checked without
      // the header, which documents the key whether or not it is used.
      final yaml = YamlCodec.encode(sampleFace(), withHeader: false);
      expect(yaml, isNot(contains('animation')));
      expect(FaceCodec.encode(sampleFace()), isNot(contains('animation')));
    });
  });

  group('face queries', () {
    ClockFace withAnimation(
      ElementAnimation? animation, {
      bool visible = true,
    }) => ClockFace(
      id: 'a',
      name: 'A',
      author: const Author(name: 'T'),
      elements: [
        TextElement(
          id: 't',
          text: 'hi',
          visible: visible,
          animation: animation,
        ),
      ],
    );

    test('hasAnimations ignores hidden elements', () {
      final animation = ElementAnimation(type: ElementAnimationType.fade);

      expect(withAnimation(animation).hasAnimations, isTrue);
      expect(withAnimation(animation, visible: false).hasAnimations, isFalse);
      expect(withAnimation(null).hasAnimations, isFalse);
    });

    test('hasAnimationsWhile applies the battery guard per element', () {
      final guarded = withAnimation(
        ElementAnimation(type: ElementAnimationType.fade, pauseOnBattery: true),
      );
      final unguarded = withAnimation(
        ElementAnimation(type: ElementAnimationType.fade),
      );

      expect(guarded.hasAnimationsWhile(onBattery: false), isTrue);
      expect(guarded.hasAnimationsWhile(onBattery: true), isFalse);
      expect(unguarded.hasAnimationsWhile(onBattery: true), isTrue);
    });
  });
}
