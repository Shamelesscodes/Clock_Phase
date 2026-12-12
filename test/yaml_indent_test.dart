import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openclock/features/editor/yaml_indent.dart';

/// Applies the formatter the way the field does: [before] is the document, the
/// caret is at [caret], and return has just been pressed there.
TextEditingValue pressReturn(String before, int caret) {
  const formatter = YamlAutoIndentFormatter();
  final old = TextEditingValue(
    text: before,
    selection: TextSelection.collapsed(offset: caret),
  );
  return formatter.formatEditUpdate(
    old,
    TextEditingValue(
      text: before.replaceRange(caret, caret, '\n'),
      selection: TextSelection.collapsed(offset: caret + 1),
    ),
  );
}

TextEditingValue at(String text, int base, [int? extent]) => TextEditingValue(
  text: text,
  selection: extent == null
      ? TextSelection.collapsed(offset: base)
      : TextSelection(baseOffset: base, extentOffset: extent),
);

void main() {
  group('auto-indent on return', () {
    test('carries the indentation of the line above', () {
      const source = 'elements:\n  - type: TEXT\n    id: label';
      final result = pressReturn(source, source.length);

      expect(result.text, endsWith('id: label\n    '));
      expect(result.selection.baseOffset, result.text.length);
    });

    test('nests one level after a line opening a block', () {
      final result = pressReturn('elements:', 9);

      expect(result.text, 'elements:\n  ');
      expect(result.selection.baseOffset, 12);
    });

    test('a list item indents past its own dash', () {
      const source = '  - type: TEXT';
      final result = pressReturn(source, source.length);

      // `- ` occupies two columns, so the item's next key belongs at four.
      expect(result.text, '  - type: TEXT\n    ');
    });

    test('a list item that also opens a block nests past both', () {
      const source = '  - animation:';
      final result = pressReturn(source, source.length);

      expect(result.text, '  - animation:\n      ');
    });

    test('a top-level line gets no indentation', () {
      final result = pressReturn('name: Aurora', 12);

      expect(result.text, 'name: Aurora\n');
    });

    test('a comment contributes only its own indentation', () {
      const source = '  # a note about elements:';
      final result = pressReturn(source, source.length);

      // The colon is prose, not structure.
      expect(result.text, '$source\n  ');
    });

    test('splitting a line indents what moved down with it', () {
      const source = '  - type: TEXT';
      final result = pressReturn(source, 12);

      expect(result.text, '  - type: TE\n    XT');
      // Ahead of the inserted indent, so typing continues where the caret is.
      expect(result.selection.baseOffset, 17);
    });

    test('leaves a paste alone', () {
      const formatter = YamlAutoIndentFormatter();
      final result = formatter.formatEditUpdate(
        at('a', 1),
        at('a\n  b\n  c', 9),
      );

      expect(result.text, 'a\n  b\n  c');
    });

    test('leaves an ordinary character alone', () {
      const formatter = YamlAutoIndentFormatter();
      final result = formatter.formatEditUpdate(at('  x', 3), at('  xy', 4));

      expect(result.text, '  xy');
    });
  });

  group('indent and outdent', () {
    test('a collapsed caret indents its own line and rides along', () {
      final result = YamlIndent.indent(at('id: a\nname: A', 8));

      expect(result.text, 'id: a\n  name: A');
      // Still between the `n` and the `a` of `name`.
      expect(result.selection.baseOffset, 10);
    });

    test('outdent removes one level and no more', () {
      final result = YamlIndent.outdent(at('      id: a', 8));

      expect(result.text, '    id: a');
      expect(result.selection.baseOffset, 6);
    });

    test('outdent on a line at column zero changes nothing', () {
      const value = 'id: a';
      final result = YamlIndent.outdent(at(value, 3));

      expect(result.text, value);
      expect(result.selection.baseOffset, 3);
    });

    test('outdent takes the single space of an odd indent', () {
      final result = YamlIndent.outdent(at(' id: a', 4));

      expect(result.text, 'id: a');
    });

    test('a selection indents every line it touches', () {
      const source = 'a: 1\nb: 2\nc: 3';
      final result = YamlIndent.indent(at(source, 0, 9));

      expect(result.text, '  a: 1\n  b: 2\nc: 3');
      // The whole block stays selected, so it can be indented again.
      expect(result.selection.baseOffset, 0);
      expect(result.selection.extentOffset, 13);
    });

    test('indenting twice reaches two levels', () {
      const source = 'a: 1\nb: 2';
      final once = YamlIndent.indent(at(source, 0, 9));
      final twice = YamlIndent.indent(once);

      expect(twice.text, '    a: 1\n    b: 2');
    });

    test('a selection ending at column zero leaves that line alone', () {
      const source = 'a: 1\nb: 2\nc: 3';
      // Through the newline that ends line 2, stopping at the start of line 3.
      final result = YamlIndent.indent(at(source, 0, 10));

      expect(result.text, '  a: 1\n  b: 2\nc: 3');
    });

    test('a blank line inside a selection is not given trailing space', () {
      const source = 'a: 1\n\nb: 2';
      final result = YamlIndent.indent(at(source, 0, source.length));

      expect(result.text, '  a: 1\n\n  b: 2');
    });

    test('a backwards selection indents the same range', () {
      const source = 'a: 1\nb: 2';
      final result = YamlIndent.indent(at(source, 9, 0));

      expect(result.text, '  a: 1\n  b: 2');
    });
  });
}
