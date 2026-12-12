import 'package:flutter/material.dart';

import '../../core/theme/tokens.dart';

/// A [TextEditingController] that renders YAML with syntax colours.
///
/// Highlighting lives in the controller rather than in a dedicated editor
/// package for one concrete reason: the code view has to accept text pushed in
/// from the canvas *while* the user may be typing, and every editor widget
/// that owns its own document model makes that a fight over the caret. Here
/// the controller is the document model, so a programmatic update is an
/// ordinary [value] assignment with the selection stated explicitly.
///
/// The grammar is a line scanner, not a YAML parser. That is the right tool: a
/// real parser cannot colour a document that does not parse, and a document
/// mid-keystroke usually does not. Colouring is also allowed to be
/// approximate — being wrong about a glyph costs a shade, not correctness.
class YamlHighlightingController extends TextEditingController {
  YamlHighlightingController({super.text, this.errorLine});

  /// One-based line to underline, or null when the document parses.
  ///
  /// Held here rather than drawn as an overlay so the marker stays glued to
  /// the text through scrolling and wrapping without a second layout pass.
  int? errorLine;

  /// Repaints the text with a new error marker.
  ///
  /// Assigns through [value] rather than touching [text], which would reset
  /// the selection and drop the caret to the start of the document every time
  /// a parse failed.
  void setErrorLine(int? line) {
    if (errorLine == line) return;
    errorLine = line;
    notifyListeners();
  }

  // ── palette ─────────────────────────────────────────────────────────────
  // Built from the app's own tokens rather than a borrowed editor theme, so
  // the code view reads as part of this app and not as a terminal that
  // wandered in. Keys take the accent because scanning a face document is
  // mostly a matter of finding the right key.

  static Color get _keyColor => Tokens.accent;
  static const Color _stringColor = Color(0xFFFFB877);
  static const Color _numberColor = Color(0xFFB49BFF);
  static const Color _constantColor = Color(0xFF7FD4FF);
  static const Color _commentColor = Tokens.inkTertiary;
  static const Color _punctuationColor = Tokens.inkDisabled;

  /// Schema tokens — `TIME`, `PULSE_GLOW`, `EASE_IN_OUT`. Bare uppercase words
  /// are always enum values in this document shape, never free text.
  static final RegExp _enumToken = RegExp(r'^[A-Z][A-Z0-9_]*$');

  static final RegExp _numberToken = RegExp(r'^-?\d+(\.\d+)?$');

  static const Set<String> _literals = {'true', 'false', 'null', '~'};

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final base = style ?? const TextStyle();
    final spans = <InlineSpan>[];
    final lines = text.split('\n');

    for (var i = 0; i < lines.length; i++) {
      if (i > 0) spans.add(TextSpan(text: '\n', style: base));
      _appendLine(spans, lines[i], base, isError: errorLine == i + 1);
    }

    return TextSpan(style: base, children: spans);
  }

  void _appendLine(
    List<InlineSpan> spans,
    String line,
    TextStyle base, {
    required bool isError,
  }) {
    // A wavy underline under the whole offending line, rather than a caret at
    // an exact column: the parser reports where it gave up, which is often a
    // column or two past what the user actually mistyped.
    final lineStyle = isError
        ? base.copyWith(
            decoration: TextDecoration.underline,
            decorationColor: Tokens.danger,
            decorationStyle: TextDecorationStyle.wavy,
          )
        : base;

    if (line.isEmpty) {
      spans.add(TextSpan(text: '', style: lineStyle));
      return;
    }

    final indent = line.length - line.trimLeft().length;
    final body = line.substring(indent);
    if (indent > 0) {
      spans.add(TextSpan(text: line.substring(0, indent), style: lineStyle));
    }

    if (body.startsWith('#')) {
      spans.add(
        TextSpan(
          text: body,
          style: lineStyle.copyWith(color: _commentColor),
        ),
      );
      return;
    }

    var rest = body;

    // The `- ` of a list item is structure, not content, and dimming it makes
    // the item's own keys the thing the eye lands on.
    if (rest.startsWith('- ')) {
      spans.add(
        TextSpan(
          text: '- ',
          style: lineStyle.copyWith(color: _keyColor),
        ),
      );
      rest = rest.substring(2);
    } else if (rest == '-') {
      spans.add(
        TextSpan(
          text: '-',
          style: lineStyle.copyWith(color: _keyColor),
        ),
      );
      return;
    }

    final colon = _keySeparator(rest);
    if (colon < 0) {
      // A bare list item: `- '#4EECD5'` in a gradient stop list.
      _appendValue(spans, rest, lineStyle);
      return;
    }

    spans
      ..add(
        TextSpan(
          text: rest.substring(0, colon),
          style: lineStyle.copyWith(color: _keyColor),
        ),
      )
      ..add(
        TextSpan(
          text: ':',
          style: lineStyle.copyWith(color: _punctuationColor),
        ),
      );

    _appendValue(spans, rest.substring(colon + 1), lineStyle);
  }

  /// Index of the colon that ends the key, or -1 when the line has none.
  ///
  /// Only a colon followed by a space or end-of-line separates a key from its
  /// value in YAML, which is what keeps `format24h: HH:mm:ss` from being read
  /// as a key called `format24h: HH`.
  static int _keySeparator(String text) {
    var quote = '';
    for (var i = 0; i < text.length; i++) {
      final char = text[i];
      if (quote.isNotEmpty) {
        if (char == quote) quote = '';
        continue;
      }
      if (char == '"' || char == "'") {
        quote = char;
        continue;
      }
      if (char == '#') return -1;
      if (char == ':' && (i + 1 == text.length || text[i + 1] == ' ')) return i;
    }
    return -1;
  }

  /// Colours the value half of a line, plus any trailing comment.
  void _appendValue(List<InlineSpan> spans, String raw, TextStyle base) {
    if (raw.isEmpty) return;

    final leading = raw.length - raw.trimLeft().length;
    if (leading > 0) {
      spans.add(TextSpan(text: raw.substring(0, leading), style: base));
    }

    var value = raw.substring(leading);
    if (value.isEmpty) return;

    // A trailing comment is only a comment when it is not inside quotes —
    // otherwise every colour swatch would take the rest of its line with it.
    final commentAt = _commentStart(value);
    String? comment;
    if (commentAt >= 0) {
      comment = value.substring(commentAt);
      value = value.substring(0, commentAt);
    }

    final trimmed = value.trimRight();
    final trailing = value.substring(trimmed.length);
    if (trimmed.isNotEmpty) {
      spans.add(
        TextSpan(
          text: trimmed,
          style: base.copyWith(color: _colorFor(trimmed)),
        ),
      );
    }
    if (trailing.isNotEmpty) spans.add(TextSpan(text: trailing, style: base));
    if (comment != null) {
      spans.add(
        TextSpan(
          text: comment,
          style: base.copyWith(color: _commentColor),
        ),
      );
    }
  }

  static int _commentStart(String value) {
    var quote = '';
    for (var i = 0; i < value.length; i++) {
      final char = value[i];
      if (quote.isNotEmpty) {
        if (char == quote) quote = '';
        continue;
      }
      if (char == '"' || char == "'") {
        quote = char;
        continue;
      }
      // ` #` starts a comment; a bare `#` mid-word does not.
      if (char == '#' && (i == 0 || value[i - 1] == ' ')) return i;
    }
    return -1;
  }

  static Color _colorFor(String value) {
    if (value.startsWith("'") || value.startsWith('"')) return _stringColor;
    if (_numberToken.hasMatch(value)) return _numberColor;
    if (_literals.contains(value.toLowerCase())) return _constantColor;
    if (_enumToken.hasMatch(value)) return _constantColor;
    // Unquoted prose — an element's `text`, a face name, a date pattern.
    return Tokens.inkPrimary;
  }
}
