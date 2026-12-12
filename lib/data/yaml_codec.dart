import 'package:yaml/yaml.dart';

import '../domain/clock_face.dart';
import 'face_codec.dart';
import 'face_validator.dart';

/// A parse or structural error in a hand-edited face document, carrying the
/// position that caused it so the editor can point at the offending line.
class YamlFormatException implements Exception {
  const YamlFormatException(this.message, {this.line, this.column});

  final String message;

  /// One-based, for display. Null when the problem is structural rather than
  /// positional — "no `id` field" belongs to the document, not to a line.
  final int? line;
  final int? column;

  bool get hasPosition => line != null;

  /// The single line the editor's error banner shows.
  String get display =>
      hasPosition ? 'Line $line, column ${column ?? 1}: $message' : message;

  @override
  String toString() => 'YamlFormatException: $display';
}

/// Reads and writes a clock face as YAML.
///
/// YAML rather than JSON as the editable surface because a face is a
/// hand-authored document: no braces to balance, no quotes around every key,
/// and comments are legal. JSON is not a second format to support — it is a
/// subset of YAML 1.2, so a face pasted straight out of `design.json` parses
/// here unchanged, which is exactly what someone exporting from the original
/// app will try first.
///
/// The document shape is the schema v1 shape, one for one. This class only
/// changes the syntax the shape is written in: parsing hands the resulting
/// map to [FaceCodec.fromMap], so every default, coercion, and
/// forward-compatibility rule that governs a `.clock` package governs typed
/// YAML too, and neither can drift from the other.
abstract final class YamlCodec {
  /// Written above every generated document.
  ///
  /// Regenerated on each encode rather than preserved, so it cannot rot — and
  /// since the editor re-encodes whenever the canvas changes, it is always
  /// present rather than something the user can accidentally delete.
  static const String header = '''
# OpenClock face. Edits here apply to the canvas as you type.
#
#   x / y      position across the canvas, 0.0 - 1.0 (or '=time.minute / 60')
#   color      '#RRGGBB' or '#AARRGGBB' (quoted — bare # starts a comment)
#   animation  optional motion; see `type` values below
#   bindings   dynamic expressions (e.g. rotation: "=time.second * 6")
#   functions  min max clamp abs floor ceil round sin cos
#              if(condition, then, otherwise)  oneOf(value, a, b, ...)
#
# Element types:   TIME  DATE  TEXT  SHAPE  BATTERY  ANALOG_HANDS  DOT_SCALE
# Shape types:     CIRCLE  RING  RECTANGLE  LINE  POLYGON  PATH
# Animation types: BREATHE  PULSE_GLOW  ROTATE  SCALE  FADE
# Background:      solid  gradient_linear  radial_glow  image
#
# A PATH shape draws SVG path data (M L H V C Q A Z) in its own 0-1 box, e.g.
# path: 'M0.5 0 A0.5 0.5 0 1 1 0.5 1 A0.5 0.5 0 1 1 0.5 0 Z'. On any shape,
# clipPath keeps only what is inside another path and cutPath carves a real
# gap; fillRule: EVEN_ODD turns overlapping outlines into holes.
# sweepAngle (0-360) draws a pie slice of a CIRCLE or an arc of a RING,
# clockwise from twelve. blendMode: MULTIPLY | SCREEN | DIFFERENCE mixes a
# shape with what lies beneath; a DIFFERENCE fill of the sum of two colours
# swaps them wherever it lies.
#   paths      named path data, reused in any path as '@name'
#   variables  named expressions, reused in any binding as var.name
#
# An `image` background names a picture already imported through the Photo
# button in the inspector — a bare filename, never a path.
''';

  /// Top-level keys that get a blank line above them, purely so a long face
  /// has visible seams rather than reading as one wall of text.
  static const Set<String> _spacedKeys = {
    'background',
    'variables',
    'paths',
    'elements',
  };

  /// Lists whose items are separated by a blank line. Elements are the only
  /// list long enough for it to matter.
  static const Set<String> _spacedLists = {'elements'};

  // ── encode ──────────────────────────────────────────────────────────────

  static String encode(ClockFace face, {bool withHeader = true}) {
    final buffer = StringBuffer();
    if (withHeader) buffer.write(header);
    _writeMap(buffer, face.toJson(), 0, top: true);
    return buffer.toString();
  }

  static void _writeMap(
    StringBuffer buffer,
    Map<String, Object?> map,
    int indent, {
    bool top = false,
  }) {
    final pad = ' ' * indent;
    for (final entry in map.entries) {
      if (top && _spacedKeys.contains(entry.key)) buffer.writeln();
      _writeEntry(buffer, entry.key, entry.value, pad, indent + 2);
    }
  }

  /// Writes `key: value`, descending into maps and lists.
  ///
  /// [prefix] is what precedes the key — plain padding inside a mapping, or
  /// the `- ` of a list item's first key. [childIndent] is where this entry's
  /// children start, which is not derivable from [prefix] once a dash is in
  /// play, so it is passed rather than computed.
  static void _writeEntry(
    StringBuffer buffer,
    String key,
    Object? value,
    String prefix,
    int childIndent,
  ) {
    switch (value) {
      case Map():
        if (value.isEmpty) {
          buffer.writeln('$prefix$key: {}');
          return;
        }
        buffer.writeln('$prefix$key:');
        _writeMap(buffer, value.cast<String, Object?>(), childIndent);

      case List():
        if (value.isEmpty) {
          buffer.writeln('$prefix$key: []');
          return;
        }
        buffer.writeln('$prefix$key:');
        _writeList(
          buffer,
          value,
          childIndent,
          spaced: _spacedLists.contains(key),
        );

      default:
        buffer.writeln('$prefix$key: ${_scalar(value)}');
    }
  }

  static void _writeList(
    StringBuffer buffer,
    List<Object?> list,
    int indent, {
    bool spaced = false,
  }) {
    final pad = ' ' * indent;
    for (var i = 0; i < list.length; i++) {
      if (spaced && i > 0) buffer.writeln();
      final item = list[i];

      if (item is Map && item.isNotEmpty) {
        // The first key rides on the dash; the rest line up under it, which
        // puts every key of the item at `indent + 2`.
        var first = true;
        for (final entry in item.cast<String, Object?>().entries) {
          _writeEntry(
            buffer,
            entry.key,
            entry.value,
            first ? '$pad- ' : '$pad  ',
            indent + 4,
          );
          first = false;
        }
      } else if (item is List && item.isNotEmpty) {
        buffer.writeln('$pad-');
        _writeList(buffer, item, indent + 2);
      } else {
        buffer.writeln('$pad- ${_scalar(item)}');
      }
    }
  }

  /// Renders one scalar, quoting only when leaving it bare would change its
  /// meaning.
  ///
  /// The case that matters constantly here is colors: `#4EECD5` unquoted is a
  /// YAML comment, so every swatch in the document would silently become an
  /// empty value.
  static String _scalar(Object? value) => switch (value) {
    null => 'null',
    bool() => value.toString(),
    num() => value.toString(),
    _ => _quoteIfNeeded(value.toString()),
  };

  /// Characters that, in first position, start some other YAML construct.
  static const String _indicators = '#-?:,[]{}&*!|>\'"%@`=';

  /// Bare words YAML 1.1 readers resolve to a bool or null. Quoted so a face
  /// whose text element says "no" survives a round trip as a string.
  static const Set<String> _reservedWords = {
    'true',
    'false',
    'null',
    'yes',
    'no',
    'on',
    'off',
    '~',
  };

  static String _quoteIfNeeded(String value) {
    if (value.contains('\n') || value.contains('\r') || value.contains('\t')) {
      return _doubleQuote(value);
    }

    final needsQuotes =
        value.isEmpty ||
        value.trim() != value ||
        _indicators.contains(value[0]) ||
        value.contains(': ') ||
        value.contains(' #') ||
        value.endsWith(':') ||
        num.tryParse(value) != null ||
        _reservedWords.contains(value.toLowerCase());

    if (!needsQuotes) return value;
    // Single quotes are literal in YAML apart from the doubled-quote escape,
    // so nothing inside can be misread as an escape sequence.
    return "'${value.replaceAll("'", "''")}'";
  }

  static String _doubleQuote(String value) {
    final escaped = value
        .replaceAll('\\', r'\\')
        .replaceAll('"', r'\"')
        .replaceAll('\n', r'\n')
        .replaceAll('\r', r'\r')
        .replaceAll('\t', r'\t');
    return '"$escaped"';
  }

  // ── decode ──────────────────────────────────────────────────────────────

  /// Parses [source] as YAML (or JSON) into a face.
  ///
  /// Throws [YamlFormatException] for anything it cannot read. It never
  /// returns a partially-built face: the editor's contract is that the canvas
  /// keeps showing the last good design while the text is broken, and a
  /// half-parsed face would break that in the worst possible way.
  static ClockFace decode(String source) => fromMap(decodeMap(source));

  /// Parses [source] as far as a document, without reading it as a face — so
  /// the editor can check the document for keys a face would silently drop.
  static Map<String, Object?> decodeMap(String source) {
    if (source.trim().isEmpty) {
      throw const YamlFormatException('The document is empty.');
    }
    // Runs before parsing, not after: an oversized paste must never reach the
    // parser in the first place. Mirrors the guard on the import path.
    if (source.length > FaceValidator.maxDesignBytes) {
      throw YamlFormatException(
        'Document is ${source.length ~/ 1024}KB, over the '
        '${FaceValidator.maxDesignBytes ~/ 1024}KB limit.',
      );
    }

    final Object? root;
    try {
      root = loadYaml(source);
    } on YamlException catch (e) {
      final start = e.span?.start;
      throw YamlFormatException(
        _tidy(e.message),
        // `source_span` counts from zero; humans and editors count from one.
        line: start == null ? null : start.line + 1,
        column: start == null ? null : start.column + 1,
      );
    } on FormatException catch (e) {
      throw YamlFormatException(_tidy(e.message));
    }

    final plain = _toPlain(root);
    if (plain is! Map<String, Object?>) {
      throw const YamlFormatException(
        'The document must be a mapping of face properties '
        '(id, name, elements, …).',
      );
    }

    return plain;
  }

  /// Reads a document from [decodeMap] as a face.
  static ClockFace fromMap(Map<String, Object?> document) {
    try {
      return FaceCodec.fromMap(document);
    } on FaceFormatException catch (e) {
      throw YamlFormatException(e.message);
    }
  }

  /// Converts the parser's [YamlMap]/[YamlList] views into the plain
  /// collections [FaceCodec] type-checks against.
  ///
  /// Necessary rather than cosmetic: a `YamlMap` implements only the
  /// `dynamic`-keyed `Map` interface, so the `Map<String, Object?>` type test
  /// in [FaceCodec] fails against it and the whole face would read as empty.
  ///
  /// `YamlMap` and `YamlList` are matched through their `Map`/`List`
  /// interfaces rather than by their own types, which handles the wrapper
  /// classes the parser also returns without naming each one.
  static Object? _toPlain(Object? node) => switch (node) {
    Map() => <String, Object?>{
      for (final entry in node.entries)
        entry.key.toString(): _toPlain(entry.value),
    },
    List() => [for (final item in node) _toPlain(item)],
    _ => node,
  };

  /// Trims the parser's own position suffix off a message.
  ///
  /// `YamlException.message` is a bare sentence, but its `toString` appends a
  /// source excerpt and caret diagram. Keeping only the sentence lets the
  /// error banner stay one line, with the position shown separately.
  static String _tidy(String message) {
    final firstLine = message.split('\n').first.trim();
    if (firstLine.isEmpty) return 'Could not parse the document.';
    return firstLine.endsWith('.') ? firstLine : '$firstLine.';
  }
}
