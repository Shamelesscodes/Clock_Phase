import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openclock/data/yaml_codec.dart';
import 'package:openclock/domain/clock_element.dart';
import 'package:openclock/domain/clock_face.dart';
import 'package:openclock/features/editor/code_editor_controller.dart';
import 'package:openclock/features/editor/editor_controller.dart';
import 'package:openclock/features/editor/yaml_snippets.dart';

ClockFace baseFace() => const ClockFace(
  id: 'base',
  name: 'Base',
  author: Author(name: 'Tester'),
  elements: [
    TimeElement(id: 'time', yRatio: 0.4),
    TextElement(id: 'label', yRatio: 0.7, text: 'hello'),
  ],
);

/// Shorter than the real 300 ms so the tests do not spend their lives waiting,
/// but still a real debounce rather than zero — the point is that typing does
/// not commit synchronously.
const _debounce = Duration(milliseconds: 20);

CodeEditorController controllerFor(EditorController editor) =>
    CodeEditorController(editor: editor, debounce: _debounce);

/// Types [next] into the field the way a user would, leaving the caret where
/// the framework would.
void type(CodeEditorController code, String next, {int? caret}) {
  code.text.value = TextEditingValue(
    text: next,
    selection: TextSelection.collapsed(offset: caret ?? next.length),
  );
}

void main() {
  group('code to canvas', () {
    test('starts with the current face rendered as YAML', () {
      final editor = EditorController(baseFace());
      final code = controllerFor(editor);
      addTearDown(code.dispose);

      expect(code.text.text, YamlCodec.encode(editor.face));
      expect(code.hasError, isFalse);
    });

    test('does not commit until the debounce elapses', () async {
      final editor = EditorController(baseFace());
      final code = controllerFor(editor);
      addTearDown(code.dispose);

      type(code, code.text.text.replaceAll('hello', 'goodbye'));
      expect(
        editor.face.elements.whereType<TextElement>().single.text,
        'hello',
      );

      await Future<void>.delayed(_debounce * 3);
      expect(
        editor.face.elements.whereType<TextElement>().single.text,
        'goodbye',
      );
    });

    test('invalid syntax reports an error and leaves the face alone', () async {
      final editor = EditorController(baseFace());
      final before = editor.face;
      final code = controllerFor(editor);
      addTearDown(code.dispose);

      type(code, '${code.text.text}\n  bad: [indent\n');
      await Future<void>.delayed(_debounce * 3);

      expect(code.hasError, isTrue);
      expect(code.errorLine, isNotNull);
      // The canvas is still showing exactly what it was.
      expect(identical(editor.face, before), isTrue);
    });

    test('recovering from an error clears it and commits', () async {
      final editor = EditorController(baseFace());
      final code = controllerFor(editor);
      addTearDown(code.dispose);

      final good = code.text.text;
      type(code, 'name: [unclosed\n');
      await Future<void>.delayed(_debounce * 3);
      expect(code.hasError, isTrue);

      type(code, good.replaceAll('hello', 'recovered'));
      await Future<void>.delayed(_debounce * 3);

      expect(code.hasError, isFalse);
      expect(
        editor.face.elements.whereType<TextElement>().single.text,
        'recovered',
      );
    });

    test('a face failing validation is reported, not committed', () async {
      final editor = EditorController(baseFace());
      final before = editor.face;
      final code = controllerFor(editor);
      addTearDown(code.dispose);

      // Parses fine; x is simply off the canvas.
      type(code, code.text.text.replaceFirst('x: 0.5', 'x: 40.0'));
      await Future<void>.delayed(_debounce * 3);

      expect(code.hasError, isTrue);
      expect(code.error, contains('X position'));
      expect(identical(editor.face, before), isTrue);
    });

    test('a cosmetic edit does not push an undo entry', () async {
      final editor = EditorController(baseFace());
      final code = controllerFor(editor);
      addTearDown(code.dispose);

      // Reformatting only: a comment and some blank lines mean the same face.
      type(code, '# a note\n\n${code.text.text}\n\n');
      await Future<void>.delayed(_debounce * 3);

      expect(code.hasError, isFalse);
      expect(editor.canUndo, isFalse);
    });

    test('one accepted parse is one undo step', () async {
      final editor = EditorController(baseFace());
      final code = controllerFor(editor);
      addTearDown(code.dispose);

      type(code, code.text.text.replaceAll('hello', 'first'));
      await Future<void>.delayed(_debounce * 3);
      type(code, code.text.text.replaceAll('first', 'second'));
      await Future<void>.delayed(_debounce * 3);

      editor.undo();
      expect(
        editor.face.elements.whereType<TextElement>().single.text,
        'first',
      );
      editor.undo();
      expect(
        editor.face.elements.whereType<TextElement>().single.text,
        'hello',
      );
    });

    test('flush applies a pending edit immediately', () {
      final editor = EditorController(baseFace());
      final code = controllerFor(editor);
      addTearDown(code.dispose);

      type(code, code.text.text.replaceAll('hello', 'flushed'));
      expect(code.isPending, isTrue);

      code.flush();

      expect(code.isPending, isFalse);
      expect(
        editor.face.elements.whereType<TextElement>().single.text,
        'flushed',
      );
    });
  });

  group('canvas to code', () {
    test('a canvas edit rewrites the document', () {
      final editor = EditorController(baseFace());
      final code = controllerFor(editor);
      addTearDown(code.dispose);

      editor.setName('Renamed');

      expect(code.text.text, contains('name: Renamed'));
    });

    test('a drag updates the coordinates in the text', () {
      final editor = EditorController(baseFace())..select('time');
      final code = controllerFor(editor);
      addTearDown(code.dispose);

      editor.moveSelectedTo(0.25, 0.75);

      expect(code.text.text, contains('x: 0.25'));
      expect(code.text.text, contains('y: 0.75'));
    });

    test('the caret survives a canvas edit', () {
      final editor = EditorController(baseFace());
      final code = controllerFor(editor);
      addTearDown(code.dispose);

      code.text.selection = const TextSelection.collapsed(offset: 40);
      editor.setName('Renamed');

      expect(code.text.selection.baseOffset, 40);
    });

    test('a commit from the code view does not rewrite the document', () async {
      final editor = EditorController(baseFace());
      final code = controllerFor(editor);
      addTearDown(code.dispose);

      // Deliberately not the canonical form: an extra blank line the encoder
      // would never emit. If the round trip rewrote the document, it would
      // vanish — and take the caret with it.
      final typed = '${code.text.text}\n\n';
      type(code, typed, caret: 12);
      await Future<void>.delayed(_debounce * 3);

      expect(code.text.text, typed);
      expect(code.text.selection.baseOffset, 12);
    });

    test('selecting an element does not disturb the document', () {
      final editor = EditorController(baseFace());
      final code = controllerFor(editor);
      addTearDown(code.dispose);

      final before = code.text.text;
      editor.select('time');

      expect(code.text.text, before);
    });
  });

  group('indentation', () {
    test(
      'indent shifts the caret line and commits after the debounce',
      () async {
        final editor = EditorController(baseFace());
        final code = controllerFor(editor);
        addTearDown(code.dispose);

        final before = code.text.text;
        final line = before.indexOf('name:');
        code.text.selection = TextSelection.collapsed(offset: line);
        code.indent();

        expect(code.text.text, contains('\n  name:'));
        // An indentation edit is typing, not a finished command, so it waits.
        expect(code.isPending, isTrue);
        await Future<void>.delayed(_debounce * 3);
      },
    );

    test('outdent undoes an indent', () {
      final editor = EditorController(baseFace());
      final code = controllerFor(editor);
      addTearDown(code.dispose);

      final before = code.text.text;
      code.text.selection = TextSelection.collapsed(
        offset: before.indexOf('name:'),
      );
      code
        ..indent()
        ..outdent();

      expect(code.text.text, before);
    });

    test('outdent at column zero is a no-op', () {
      final editor = EditorController(baseFace());
      final code = controllerFor(editor);
      addTearDown(code.dispose);

      final before = code.text.text;
      code.text.selection = const TextSelection.collapsed(offset: 0);
      code.outdent();

      expect(code.text.text, before);
    });
  });

  group('error navigation', () {
    test('revealError puts the caret on the offending line', () async {
      final editor = EditorController(baseFace());
      final code = controllerFor(editor);
      addTearDown(code.dispose);

      type(code, '${code.text.text}\n  bad: [indent\n');
      await Future<void>.delayed(_debounce * 3);
      expect(code.errorLine, isNotNull);

      code.revealError();

      final lines = code.text.text.split('\n');
      var start = 0;
      for (var i = 0; i < code.errorLine! - 1; i++) {
        start += lines[i].length + 1;
      }
      final caret = code.text.selection.baseOffset;
      expect(caret, greaterThanOrEqualTo(start));
      expect(
        caret,
        lessThanOrEqualTo(start + lines[code.errorLine! - 1].length),
      );
    });

    test('revealError does nothing when the document is good', () {
      final editor = EditorController(baseFace());
      final code = controllerFor(editor);
      addTearDown(code.dispose);

      code.text.selection = const TextSelection.collapsed(offset: 5);
      code.revealError();

      expect(code.text.selection.baseOffset, 5);
    });
  });

  group('snippets', () {
    test('add text appends a valid element', () {
      final editor = EditorController(baseFace());
      final code = controllerFor(editor);
      addTearDown(code.dispose);

      code.insertTextElement();

      expect(code.hasError, isFalse);
      expect(editor.face.elements.length, 3);
      expect(
        editor.face.elements.last,
        isA<TextElement>().having((e) => e.text, 'text', 'New label'),
      );
    });

    test('add pulse animation attaches to the element at the caret', () {
      final editor = EditorController(baseFace());
      final code = controllerFor(editor);
      addTearDown(code.dispose);

      code.text.selection = TextSelection.collapsed(
        offset: code.text.text.indexOf('id: label'),
      );
      code.insertPulseAnimation();

      expect(code.hasError, isFalse);
      final animated = editor.face.elements.singleWhere(
        (e) => e.animation != null,
      );
      expect(animated.id, 'label');
      expect(animated.animation!.type, ElementAnimationType.pulseGlow);
    });

    test('applying an animation twice replaces rather than duplicates', () {
      final editor = EditorController(baseFace());
      final code = controllerFor(editor);
      addTearDown(code.dispose);

      code.text.selection = TextSelection.collapsed(
        offset: code.text.text.indexOf('id: label'),
      );
      code.insertPulseAnimation();
      code.insertPulseAnimation();

      // A duplicate `animation:` key is a YAML error, so surviving this at all
      // is the assertion.
      expect(code.hasError, isFalse);
      expect(editor.face.elements.where((e) => e.animation != null).length, 1);
    });

    test('the colour snippet replaces the existing colour', () {
      final editor = EditorController(baseFace());
      final code = controllerFor(editor);
      addTearDown(code.dispose);

      code.text.selection = TextSelection.collapsed(
        offset: code.text.text.indexOf('id: label'),
      );
      code.insertColor();

      expect(code.hasError, isFalse);
      expect(
        editor.face.elements.singleWhere((e) => e.id == 'label').color,
        0xFF4EECD5,
      );
    });

    test('a snippet on an element whose first key is the target', () {
      // A hand-written item can open with any key, so the snippet must not
      // dissolve the `- ` when it rewrites the one it rides on.
      const source = '''
id: a
name: A
author:
  name: T
elements:
  - color: '#112233'
    type: TEXT
    id: t
    text: hi
''';
      final edit = YamlSnippets.addColor(source, source.indexOf('id: t'));

      expect(edit.text, contains("- color: '#4EECD5'"));
      expect(YamlCodec.decode(edit.text).elements.single.color, 0xFF4EECD5);
    });

    test('add text builds the list when the document has none', () {
      const source = 'id: a\nname: A\nauthor:\n  name: T\n';
      final edit = YamlSnippets.addTextElement(source, seed: 1);
      final face = YamlCodec.decode(edit.text);

      expect(face.elements.single, isA<TextElement>());
      expect(face.id, 'a');
    });

    test('add text replaces an empty inline list', () {
      const source = 'id: a\nname: A\nauthor:\n  name: T\nelements: []\n';
      final edit = YamlSnippets.addTextElement(source, seed: 2);

      expect(YamlCodec.decode(edit.text).elements, hasLength(1));
    });

    test('a snippet matches the indentation already in the document', () {
      const source = '''
id: a
name: A
author:
  name: T
elements:
    - type: TEXT
      id: first
      text: one
''';
      final edit = YamlSnippets.addTextElement(source, seed: 3);

      expect(edit.text, contains('    - type: TEXT'));
      expect(YamlCodec.decode(edit.text).elements, hasLength(2));
    });
  });
}
