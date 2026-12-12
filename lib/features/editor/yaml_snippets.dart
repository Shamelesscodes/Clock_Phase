import 'package:flutter/foundation.dart';

/// The result of a snippet button: the rewritten document and where the caret
/// should end up in it.
@immutable
class SnippetEdit {
  const SnippetEdit(this.text, this.caret);

  final String text;
  final int caret;
}

/// Structural text edits behind the code editor's snippet buttons.
///
/// These deliberately do not insert at the caret and hope for the best. YAML
/// is indentation-sensitive and forbids duplicate keys in a mapping, so a
/// blind insert produces a parse error about half the time — which would mean
/// a button whose whole purpose is convenience mostly hands the user an error
/// banner. Instead each one finds the block it belongs in, matches that
/// block's indentation, and replaces rather than duplicates a key that is
/// already there.
///
/// They work on text rather than on the parsed face on purpose: a snippet has
/// to be usable while the document is mid-edit and does not parse, which is
/// exactly when someone reaches for one.
abstract final class YamlSnippets {
  /// Indentation for list items when the document has no existing element to
  /// copy the shape of.
  static const int _defaultItemIndent = 2;

  /// Appends a text element to the `elements:` list.
  ///
  /// [seed] is mixed into the generated id — usually a millisecond timestamp —
  /// so pressing the button twice does not produce two elements the editor
  /// cannot tell apart.
  static SnippetEdit addTextElement(String source, {required int seed}) {
    final lines = source.split('\n');
    final elementsLine = _findTopLevelKey(lines, 'elements');

    if (elementsLine == null) {
      // No list at all — append one. Also covers a document the user has
      // emptied out entirely.
      final buffer = StringBuffer(source);
      if (!source.endsWith('\n')) buffer.writeln();
      buffer
        ..writeln()
        ..writeln('elements:');
      for (final line in _textElementLines(_defaultItemIndent, seed)) {
        buffer.writeln(line);
      }
      final text = buffer.toString();
      return SnippetEdit(text, text.length);
    }

    // `elements: []` has to become a block before anything can go in it.
    if (lines[elementsLine].trim() != 'elements:') {
      lines[elementsLine] = 'elements:';
    }

    final blockStart = elementsLine + 1;
    final blockEnd = _blockEnd(lines, blockStart, 1);
    final indent = _existingItemIndent(lines, blockStart, blockEnd);
    final block = _textElementLines(indent, seed);

    // Match the encoder, which separates elements with a blank line.
    final insertion = [
      if (blockEnd > blockStart && !_isBlank(lines[blockEnd - 1])) '',
      ...block,
    ];
    lines.insertAll(blockEnd, insertion);
    return _editEndingAt(lines, blockEnd + insertion.length - 1);
  }

  /// Attaches a pulsing-glow animation to the element the caret sits in.
  ///
  /// Replaces any animation already on that element rather than adding a
  /// second `animation:` key, which YAML rejects outright as a duplicate.
  static SnippetEdit addPulseAnimation(String source, int caret) =>
      _upsertInCurrentElement(
        source,
        caret,
        key: 'animation',
        body: (indent) => [
          '${' ' * indent}animation:',
          '${' ' * (indent + 2)}type: PULSE_GLOW',
          '${' ' * (indent + 2)}durationMs: 2400',
          '${' ' * (indent + 2)}curve: EASE_IN_OUT',
          '${' ' * (indent + 2)}from: 0.35',
          '${' ' * (indent + 2)}to: 1.5',
          '${' ' * (indent + 2)}pauseOnBattery: true',
        ],
      );

  /// Sets a colour on the element the caret sits in, replacing the one already
  /// there if any.
  static SnippetEdit addColor(String source, int caret) =>
      _upsertInCurrentElement(
        source,
        caret,
        key: 'color',
        // Quoted, and this is the reason the encoder quotes colours too: a
        // bare `#4EECD5` is a YAML comment, so the key would parse as null.
        body: (indent) => ["${' ' * indent}color: '#4EECD5'"],
      );

  // ── shared machinery ────────────────────────────────────────────────────

  /// Writes [body] into the element containing [caret], replacing an existing
  /// [key] block there if one is present.
  static SnippetEdit _upsertInCurrentElement(
    String source,
    int caret, {
    required String key,
    required List<String> Function(int indent) body,
  }) {
    final lines = source.split('\n');
    final dashLine = _enclosingItemLine(lines, _lineAt(lines, caret));
    if (dashLine == null) return SnippetEdit(source, caret);

    final dashIndent = _indentOf(lines[dashLine]);
    // A list item's keys sit two columns past the dash, since `- ` occupies
    // the first two.
    final keyIndent = dashIndent + 2;
    final itemEnd = _blockEnd(lines, dashLine + 1, dashIndent + 1);

    final block = body(keyIndent);
    final existing = _findKey(lines, dashLine, itemEnd, key, keyIndent);

    if (existing == dashLine) {
      // The key rides the dash. Its line cannot simply be deleted — that would
      // dissolve the list item — so the content after `- ` is rewritten in
      // place and any continuation lines are swapped for the new block's.
      final continuationEnd = _blockEnd(lines, dashLine + 1, keyIndent + 1);
      lines.removeRange(dashLine + 1, continuationEnd);
      lines[dashLine] = '${' ' * dashIndent}- ${block.first.trimLeft()}';
      lines.insertAll(dashLine + 1, block.skip(1).toList());
      return _editEndingAt(lines, dashLine + block.length - 1);
    }

    var insertAt = itemEnd;
    if (existing != null) {
      lines.removeRange(
        existing,
        _blockEnd(lines, existing + 1, keyIndent + 1),
      );
      insertAt = existing;
    }
    lines.insertAll(insertAt, block);
    return _editEndingAt(lines, insertAt + block.length - 1);
  }

  /// Joins [lines] back up with the caret parked at the end of [line].
  static SnippetEdit _editEndingAt(List<String> lines, int line) {
    final index = line.clamp(0, lines.length - 1);
    return SnippetEdit(
      lines.join('\n'),
      _offsetOfLine(lines, index) + lines[index].length,
    );
  }

  static List<String> _textElementLines(int indent, int seed) {
    final pad = ' ' * indent;
    final keyPad = ' ' * (indent + 2);
    return [
      '$pad- type: TEXT',
      '${keyPad}id: element_text_$seed',
      '${keyPad}x: 0.5',
      '${keyPad}y: 0.8',
      "${keyPad}color: '#9BA3B4'",
      '${keyPad}opacity: 1.0',
      '${keyPad}align: CENTER',
      '${keyPad}text: New label',
      '${keyPad}fontSizeSp: 16',
      '${keyPad}fontFamily: SANS_SERIF',
      '${keyPad}fontWeight: NORMAL',
    ];
  }

  /// The line of the `- ` that opens the list item containing [from], scanning
  /// upward. Null when the caret is not inside a list item at all.
  static int? _enclosingItemLine(List<String> lines, int from) {
    for (var i = from.clamp(0, lines.length - 1); i >= 0; i--) {
      final line = lines[i];
      if (_isBlank(line)) continue;
      if (line.trimLeft().startsWith('- ')) return i;
    }
    // Fall back to the last item in the document, so the button still does
    // something sensible when the caret is parked up in the metadata.
    for (var i = lines.length - 1; i >= 0; i--) {
      if (lines[i].trimLeft().startsWith('- ')) return i;
    }
    return null;
  }

  /// Line of `key:` at exactly [indent], between [from] (inclusive) and [to].
  ///
  /// The indent has to match exactly: `color:` nested inside an `animation:`
  /// block is a different key from the element's own, and rewriting the wrong
  /// one would silently move the property somewhere it does not belong.
  static int? _findKey(
    List<String> lines,
    int from,
    int to,
    String key,
    int indent,
  ) {
    for (var i = from; i < to && i < lines.length; i++) {
      final line = lines[i];
      if (_isBlank(line)) continue;
      // The first key of an item lives on the dash line, so it is checked
      // against the dash's own prefix rather than plain indentation.
      final isFirstKey =
          i == from && line.trimLeft().startsWith('- ') && indent >= 2;
      final effectiveIndent = isFirstKey ? indent : _indentOf(line);
      if (effectiveIndent != indent) continue;
      final content = isFirstKey
          ? line.trimLeft().substring(2)
          : line.substring(indent);
      if (content.startsWith('$key:')) return i;
    }
    return null;
  }

  static int? _findTopLevelKey(List<String> lines, String key) {
    for (var i = 0; i < lines.length; i++) {
      if (lines[i].startsWith('$key:')) return i;
    }
    return null;
  }

  /// Indentation the existing list items use, so a snippet lines up with the
  /// document it is joining rather than with this file's preferences.
  static int _existingItemIndent(List<String> lines, int from, int to) {
    for (var i = from; i < to && i < lines.length; i++) {
      if (lines[i].trimLeft().startsWith('- ')) return _indentOf(lines[i]);
    }
    return _defaultItemIndent;
  }

  /// One past the last line belonging to a block whose lines are indented at
  /// least [minIndent].
  ///
  /// Blank lines never end a block — the encoder puts them between elements —
  /// but trailing ones are excluded, so an insertion lands against the last
  /// real line rather than after a gap.
  static int _blockEnd(List<String> lines, int from, int minIndent) {
    var end = from;
    for (var i = from; i < lines.length; i++) {
      if (_isBlank(lines[i])) continue;
      if (_indentOf(lines[i]) < minIndent) break;
      end = i + 1;
    }
    return end;
  }

  static int _lineAt(List<String> lines, int offset) {
    var cursor = 0;
    for (var i = 0; i < lines.length; i++) {
      final end = cursor + lines[i].length;
      if (offset <= end) return i;
      cursor = end + 1;
    }
    return lines.length - 1;
  }

  static int _offsetOfLine(List<String> lines, int index) {
    var cursor = 0;
    for (var i = 0; i < index && i < lines.length; i++) {
      cursor += lines[i].length + 1;
    }
    return cursor;
  }

  static int _indentOf(String line) {
    var i = 0;
    while (i < line.length && line.codeUnitAt(i) == 0x20) {
      i++;
    }
    return i;
  }

  static bool _isBlank(String line) => line.trim().isEmpty;
}
