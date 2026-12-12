import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openclock/data/face_codec.dart';
import 'package:openclock/data/face_validator.dart';
import 'package:openclock/data/yaml_codec.dart';
import 'package:openclock/domain/clock_element.dart';
import 'package:openclock/domain/clock_face.dart';
import 'package:openclock/domain/element_schema.dart';
import 'package:openclock/features/editor/code_editor_controller.dart';
import 'package:openclock/features/editor/editor_controller.dart';

/// The schema's self-test.
///
/// Walks every property of every element type, so a property added to the
/// table is covered the moment it exists. The drift this catches is real: five
/// of the seven element types once had a `copyWith` that silently dropped the
/// element's bindings, and nothing noticed until a face lost its layout.
void main() {
  for (final kind in ElementKind.values) {
    final schema = ElementSchema.of(kind);
    final type = kindToken(kind);

    group(type, () {
      test('every sample differs from the default it is tested against', () {
        final blank = schema.blank('probe');
        for (final p in schema.properties) {
          expect(
            p.valueOf(blank),
            isNot(equals(p.sample)),
            reason: '${p.key}: a sample equal to its default proves nothing',
          );
        }
      });

      test('no setter loses another property, or the bindings', () {
        const bindings = {'x': 'time.minute / 60'};
        // Forwards catches a setter dropping a field set before it; backwards
        // catches one dropping a field set after it.
        for (final order in [
          schema.properties,
          schema.properties.reversed.toList(),
        ]) {
          var element = schema
              .blank('probe')
              .copyBase(propertyBindings: bindings);
          for (final p in order) {
            element = p.withSample(element);
          }
          for (final p in schema.properties) {
            expect(
              p.valueOf(element),
              p.sample,
              reason: '${p.key} was lost by another property\'s setter',
            );
          }
          expect(element.propertyBindings, bindings);
          expect(element.id, 'probe');
          expect(element.kind, kind);
        }
      });

      test('every property survives a round trip through JSON', () {
        for (final p in schema.properties) {
          final element = p.withSample(schema.blank('probe'));
          // Forced into the document even where the property would not
          // normally be written, so what is tested is that reading undoes
          // writing — not whether some other property enabled it.
          final document = schema.encode(element)
            ..[p.key] = p.encodeValue(element);
          final back = schema.decode(
            jsonDecode(jsonEncode(document)) as Map<String, Object?>,
            id: 'probe',
          );
          expect(p.valueOf(back), p.sample, reason: p.key);
        }
      });

      test('every alias reads the same as its key', () {
        for (final p in schema.properties) {
          for (final alias in p.aliases) {
            final element = p.withSample(schema.blank('probe'));
            final back = schema.decode({
              alias: p.encodeValue(element),
            }, id: 'probe');
            expect(p.valueOf(back), p.sample, reason: '$alias -> ${p.key}');
          }
        }
      });

      test('every applied binding round-trips and actually applies', () {
        for (final p in schema.properties.where((p) => p.isApplied)) {
          final element = schema
              .blank('probe')
              .copyBase(propertyBindings: {p.key: '0.37'});

          final document = schema.encode(element);
          expect(document[p.key], '=0.37', reason: p.key);
          expect(
            schema.decode(document, id: 'probe').propertyBindings[p.key],
            '0.37',
            reason: p.key,
          );

          // Several probe values, because no single one moves everything:
          // 0.37 leaves `visible` true, 0 leaves `rotation` at zero, and an
          // index rounds both of those back to its default of 0.
          final moves = [0.37, 0.0, 3.0].any(
            (v) =>
                p.valueOf(schema.resolveBindings(element, (_) => v)) !=
                p.valueOf(element),
          );
          expect(moves, isTrue, reason: '${p.key} is applied but never moves');
        }
      });

      test('bindings nothing evaluates are reported and never drive', () {
        final inert = schema.properties
            .where((p) => !p.isApplied)
            .map((p) => p.key)
            .first;
        final element = schema
            .blank('probe')
            .copyBase(propertyBindings: {inert: 'time.progressThroughMinute'});
        expect(schema.appliedExpressions(element), isEmpty);
        expect(schema.inertBindings(element), hasLength(1));
      });
    });
  }

  group('the document checks', () {
    List<String> lint(Map<String, Object?> element) => FaceValidator.lint({
      'elements': [element],
    });

    test('suggest the key a misspelling meant', () {
      expect(lint({'type': 'TIME', 'id': 't', 'fontsize': 40}), [
        'Element [t] TIME has no "fontsize" property — did you mean '
            '"fontSizeSp"?',
      ]);
    });

    test('name a key the type does not have at all', () {
      expect(lint({'type': 'TIME', 'id': 't', 'rotation': '=time.second'}), [
        'Element [t] TIME has no "rotation" property, so it is ignored.',
      ]);
    });

    test('flag an expression on a property that takes literals only', () {
      expect(lint({'type': 'ANALOG_HANDS', 'id': 'd', 'radiusRatio': '=0.3'}), [
        'Element [d] "radiusRatio" can\'t be an expression on ANALOG_HANDS, '
            'so 0.38 is used instead.',
      ]);
    });

    test('leave free text, comments and aliases alone', () {
      expect(lint({'type': 'TEXT', 'text': '= 5', '_note': 'why'}), isEmpty);
      expect(lint({'type': 'SHAPE', 'strokeWidth': 3, 'sides': 5}), isEmpty);
    });

    test('name an element type this build does not know', () {
      expect(lint({'type': 'HOLOGRAM', 'id': 'h'}), [
        'Element [h] has type "HOLOGRAM", which this version does not know, so '
            'it is skipped.',
      ]);
    });

    test('report bindings that parse but do nothing', () {
      final face = FaceCodec.decode(
        jsonEncode({
          'id': 'f',
          'name': 'F',
          'elements': [
            {
              'type': 'TEXT',
              'id': 'label',
              'bindings': {'rotation': 'time.second'},
            },
            {'type': 'SHAPE', 'id': 'bar', 'fill': '=time.minute'},
          ],
        }),
      );
      final result = FaceValidator.validate(face);
      expect(result.isValid, isTrue, reason: 'a warning never rejects a face');
      expect(result.warnings, [
        'Element [label] "rotation" can\'t be bound on TEXT, so the expression '
            'has no effect.',
        'Element [bar] "fill" is bound to an expression, but expressions '
            'produce numbers, not colours, so it has no effect.',
      ]);
      // And an inert binding no longer keeps the display awake.
      expect(face.needsSecondTicks, isFalse);
    });

    test('an alias in a bindings block binds the real property', () {
      final face = FaceCodec.decode(
        jsonEncode({
          'id': 'f',
          'name': 'F',
          'elements': [
            {
              'type': 'SHAPE',
              'bindings': {'strokeWidth': '2 + 1'},
            },
          ],
        }),
      );
      expect(face.elements.single.propertyBindings, {'strokeWidthDp': '2 + 1'});
    });
  });

  group('built-in faces', () {
    // These checks found four faces asking for tracking on their AM/PM marker
    // when a TIME element had no letterSpacing, so it had never been applied.
    // TIME has it now, and every bundled face must stay clean.
    test('raise no warnings', () {
      for (final file in Directory(
        'assets/faces',
      ).listSync().whereType<File>()) {
        final name = file.uri.pathSegments.last;
        final document = YamlCodec.decodeMap(file.readAsStringSync());
        final notes = [
          ...FaceValidator.lint(document),
          ...FaceValidator.validate(YamlCodec.fromMap(document)).warnings,
        ];
        expect(notes, isEmpty, reason: name);
      }
    });
  });

  group('code editor', () {
    const debounce = Duration(milliseconds: 20);
    ClockFace face() => const ClockFace(
      id: 'base',
      name: 'Base',
      author: Author(name: 'Tester'),
      elements: [TimeElement(id: 'time', yRatio: 0.4)],
    );

    test('shows a warning without holding the edit back', () async {
      final editor = EditorController(face());
      final code = CodeEditorController(editor: editor, debounce: debounce);
      addTearDown(code.dispose);

      final typed = code.text.text.replaceFirst(
        'fontSizeSp: 54',
        'fontSizeSp: 80\n    fontsize: 40',
      );
      expect(typed, isNot(code.text.text), reason: 'fixture drifted');
      code.text.value = TextEditingValue(
        text: typed,
        selection: TextSelection.collapsed(offset: typed.length),
      );
      await Future<void>.delayed(debounce * 3);

      expect(code.hasError, isFalse);
      expect(code.warning, contains('did you mean "fontSizeSp"?'));
      expect(
        editor.face.elements.whereType<TimeElement>().single.fontSizeSp,
        80,
        reason: 'the rest of the edit reached the canvas',
      );
    });
  });
}
