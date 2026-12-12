import 'dart:math' as math;

import 'package:flutter/services.dart';

/// Indentation behaviour for the code field.
///
/// YAML is the one popular configuration format where indentation *is* the
/// syntax, and a plain [TextField] gives none of it: return drops the caret to
/// column zero, so on a phone — where leading spaces cost a long press on the
/// space bar and a count — every nested key has to be built by hand. These are
/// the edits that make the field behave like an editor.
///
/// They are pure [TextEditingValue] transforms rather than widget code so the
/// rules can be tested as the string operations they are.
abstract final class YamlIndent {
  /// One level of nesting, matching what the encoder emits.
  static const int step = 2;

  /// Ceiling on an auto-inserted indent.
  ///
  /// Only reachable through a pathological document — but the indent is
  /// computed from text the user typed, and a runaway one would push the caret
  /// somewhere it cannot be seen.
  static const int maxIndent = 40;

  /// The indentation a line opened directly after [previous] should carry.
  ///
  /// Three rules, in the order they compose:
  ///
  ///   * Match the line above. This is the common case and the only one a
  ///     plain text field would get right by accident.
  ///   * A list item indents past its dash, because `- ` occupies two columns
  ///     and the item's remaining keys line up after it, not under it.
  ///   * A line ending in a colon opens a block, so what follows nests.
  ///
  /// They stack: `  - animation:` is a list item *and* a block opener, and its
  /// children genuinely belong six columns in.
  static int nextIndentAfter(String previous) {
    final trimmed = previous.trimLeft();
    final indent = previous.length - trimmed.length;

    // A comment carries no structure, whatever punctuation it happens to end
    // on. Only its own indentation is worth continuing.
    if (trimmed.startsWith('#')) return math.min(indent, maxIndent);

    var next = indent;
    if (trimmed.startsWith('- ')) next += step;
    if (trimmed.endsWith(':')) next += step;
    return math.min(next, maxIndent);
  }

  /// Indents every line the selection touches by one [step].
  ///
  /// Line-based even when the caret is collapsed, rather than inserting spaces
  /// wherever the caret happens to be. In a language where leading whitespace
  /// is the structure and interior whitespace is not, a tab mid-line is never
  /// what was meant.
  static TextEditingValue indent(TextEditingValue value) => _mapLines(
    value,
    (line) => line.trim().isEmpty ? line : '${' ' * step}$line',
  );

  /// Removes up to one [step] of leading space from every line the selection
  /// touches. Lines already at column zero are left alone.
  static TextEditingValue outdent(TextEditingValue value) =>
      _mapLines(value, (line) {
        var strip = 0;
        while (strip < step &&
            strip < line.length &&
            line.codeUnitAt(strip) == 0x20) {
          strip++;
        }
        return strip == 0 ? line : line.substring(strip);
      });

  /// Applies [transform] to each whole line the selection overlaps.
  static TextEditingValue _mapLines(
    TextEditingValue value,
    String Function(String line) transform,
  ) {
    final text = value.text;
    final selection = value.selection;
    if (!selection.isValid) return value;

    final from = math.min(selection.start, selection.end);
    final to = math.max(selection.start, selection.end);

    // A selection ending exactly at the start of a line stops at the line
    // above it: dragging through to the next line's first column reads as
    // "up to here", not as including a line nothing was selected on.
    final anchor = (to > from && to > 0 && text[to - 1] == '\n') ? to - 1 : to;

    final blockStart = from == 0 ? 0 : text.lastIndexOf('\n', from - 1) + 1;
    final newline = text.indexOf('\n', anchor.clamp(0, text.length));
    final blockEnd = newline < 0 ? text.length : newline;

    final block = text.substring(blockStart, blockEnd);
    final rebuilt = block.split('\n').map(transform).join('\n');
    if (rebuilt == block) return value;

    final next = text.replaceRange(blockStart, blockEnd, rebuilt);
    final delta = rebuilt.length - block.length;

    return TextEditingValue(
      text: next,
      selection: selection.isCollapsed
          // One line was touched, so the caret only has to move by that line's
          // own change — keeping it where the user was typing.
          ? TextSelection.collapsed(
              offset: (selection.baseOffset + delta).clamp(
                blockStart,
                next.length,
              ),
            )
          // The whole block stays selected, so the shortcut can be pressed
          // again to indent another level.
          : TextSelection(
              baseOffset: blockStart,
              extentOffset: blockStart + rebuilt.length,
            ),
    );
  }
}

/// Carries the previous line's indentation onto a newly opened line.
///
/// Written as a [TextInputFormatter] rather than as a key handler because a
/// key handler only sees a hardware keyboard. Return from a phone's software
/// keyboard arrives as a text delta and never produces a key event, so on the
/// platform this app is mainly used on, intercepting the key would do nothing
/// at all. Every edit passes through here regardless of where it came from.
class YamlAutoIndentFormatter extends TextInputFormatter {
  const YamlAutoIndentFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    // Exactly one character longer, that character a newline, at a collapsed
    // caret. Anything else — a paste, a deletion, a replaced selection, the
    // document being rewritten from the canvas — is left untouched, because
    // this rule is about what *return* means and nothing else.
    if (!newValue.selection.isCollapsed) return newValue;
    if (newValue.text.length != oldValue.text.length + 1) return newValue;

    final caret = newValue.selection.baseOffset;
    if (caret <= 0 || caret > newValue.text.length) return newValue;
    if (newValue.text[caret - 1] != '\n') return newValue;

    final lineStart = caret == 1
        ? 0
        : newValue.text.lastIndexOf('\n', caret - 2) + 1;
    final indent = YamlIndent.nextIndentAfter(
      newValue.text.substring(lineStart, caret - 1),
    );
    if (indent == 0) return newValue;

    return TextEditingValue(
      text: newValue.text.replaceRange(caret, caret, ' ' * indent),
      selection: TextSelection.collapsed(offset: caret + indent),
    );
  }
}
