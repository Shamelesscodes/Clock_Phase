import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../data/face_validator.dart';
import '../../data/yaml_codec.dart';
import '../../domain/clock_face.dart';
import 'editor_controller.dart';
import 'yaml_highlighter.dart';
import 'yaml_indent.dart';
import 'yaml_snippets.dart';

/// Keeps the YAML document and the [EditorController]'s face in step.
///
/// There is exactly one source of truth — the face held by [editor] — and this
/// class is the two-way adapter onto it. Both directions have a hazard, and
/// most of what is here exists to avoid them:
///
///   * **Code to canvas** must not commit on every keystroke. A half-typed
///     document is usually invalid, and committing per character would flood
///     the undo stack with states nobody wants to return to. Hence the
///     debounce, and hence declining to commit a parse that means the same
///     thing as what is already there.
///
///   * **Canvas to code** must not rewrite the document the user is typing in.
///     Regenerating the text on a change this class itself just caused would
///     reformat the line under the caret and move it, which in a split view
///     happens while the user is mid-word. Hence [_committedFromCode].
///
/// When the document does not parse, nothing is committed at all: the canvas
/// keeps showing the last good design and the error is reported alongside it.
/// That is the whole point of the arrangement — a typo should cost a red
/// banner, never the work.
class CodeEditorController extends ChangeNotifier {
  CodeEditorController({
    required this.editor,
    this.debounce = const Duration(milliseconds: 300),
  }) : text = YamlHighlightingController(text: YamlCodec.encode(editor.face)) {
    editor.addListener(_onFaceChanged);
    text.addListener(_onTextChanged);
  }

  final EditorController editor;

  /// How long typing must pause before the document is parsed.
  ///
  /// Long enough that ordinary typing does not re-parse mid-word, short enough
  /// that the canvas still feels like it is following along. Parsing a face is
  /// cheap; the reason to wait is the undo stack and the error banner
  /// flickering, not the cost.
  final Duration debounce;

  final YamlHighlightingController text;

  /// Owned here rather than by the view so that acting on the error banner can
  /// put the caret in the field, which is what scrolls the offending line into
  /// view.
  final FocusNode focus = FocusNode(debugLabel: 'CodeEditorField');

  Timer? _timer;

  /// Set while this class is writing to [text], so the resulting change
  /// notification is not mistaken for the user typing.
  bool _writingFromFace = false;

  /// The exact face instance this class last handed to [editor]. Compared by
  /// identity, which is precisely the question being asked: not "is the face
  /// equivalent" but "is this change the echo of my own commit".
  ClockFace? _committedFromCode;

  String? _error;
  int? _errorLine;

  /// The parse or validation failure to show, or null when the document is
  /// good. Never blocks editing — it is a report, not a gate.
  String? get error => _error;

  /// One-based line the failure points at, when it has one.
  int? get errorLine => _errorLine;

  bool get hasError => _error != null;

  String? _warning;

  /// Something in the document that parsed but will not do what it says — a
  /// misspelled key, an expression on a property that ignores it — or null.
  ///
  /// Unlike [error] the canvas has already taken the edit: a typo in one key
  /// should not freeze the whole design while the rest of it is fine. It is
  /// only ever shown when there is no error, which always outranks it.
  String? get warning => _warning;

  /// Whether an edit is waiting out the debounce.
  bool get isPending => _timer?.isActive ?? false;

  // ── code -> canvas ──────────────────────────────────────────────────────

  void _onTextChanged() {
    if (_writingFromFace) return;
    _timer?.cancel();
    _timer = Timer(debounce, _applyText);
  }

  /// Parses and commits immediately, skipping the remaining debounce.
  ///
  /// Called when the code view is about to lose its turn — switching back to
  /// the canvas, or saving — so an edit typed a beat before cannot be lost to
  /// a timer that never got to fire.
  void flush() {
    if (!isPending) return;
    _timer?.cancel();
    _applyText();
  }

  void _applyText() {
    final Map<String, Object?> document;
    final ClockFace parsed;
    try {
      document = YamlCodec.decodeMap(text.text);
      parsed = YamlCodec.fromMap(document);
    } on YamlFormatException catch (e) {
      _report(e.display, e.line);
      return;
    }

    // The same structural limits every imported face passes. Typed YAML is as
    // untrusted as a downloaded `.clock` — more so, since it is trivially easy
    // to type a position of 40 by leaning on a key.
    final validation = FaceValidator.validate(parsed);
    if (validation case ValidationFailure(:final messages)) {
      _report(messages.first, null);
      return;
    }

    _report(
      null,
      null,
      warnings: [...FaceValidator.lint(document), ...validation.warnings],
    );

    // Re-encoding both sides is the only equality a face has: `ClockFace` is
    // compared by identity, so a freshly parsed one never equals the current
    // one however identical its contents. Comparing the canonical text asks
    // the question that actually matters — would committing change anything?
    if (YamlCodec.encode(parsed, withHeader: false) ==
        YamlCodec.encode(editor.face, withHeader: false)) {
      return;
    }

    _committedFromCode = parsed;
    editor.replaceFace(parsed);
  }

  // ── canvas -> code ──────────────────────────────────────────────────────

  void _onFaceChanged() {
    if (identical(editor.face, _committedFromCode)) return;
    _committedFromCode = null;
    _writeFace();
  }

  void _writeFace() {
    final next = YamlCodec.encode(editor.face);
    // Fires on selection changes too, which do not touch the document.
    if (next == text.text) return;

    // The caret is kept at the same offset rather than restored to the same
    // *line*, which is deliberate: during a canvas drag the document is
    // rewritten many times a second and only the digits inside a couple of
    // numbers move, so a raw offset stays where the user was looking.
    final caret = text.selection.baseOffset;
    _writingFromFace = true;
    text.value = TextEditingValue(
      text: next,
      selection: caret < 0
          ? const TextSelection.collapsed(offset: -1)
          : TextSelection.collapsed(offset: caret.clamp(0, next.length)),
    );
    _writingFromFace = false;

    // Whatever was typed has been superseded, and any error it caused was
    // about text that no longer exists.
    _timer?.cancel();
    _report(null, null);
  }

  // ── snippets ────────────────────────────────────────────────────────────

  /// Appends a text element to the document.
  void insertTextElement() => _apply(
    YamlSnippets.addTextElement(
      text.text,
      seed: DateTime.now().millisecondsSinceEpoch,
    ),
  );

  /// Attaches a pulsing glow to the element the caret is in.
  void insertPulseAnimation() =>
      _apply(YamlSnippets.addPulseAnimation(text.text, _caret));

  /// Sets a colour on the element the caret is in.
  void insertColor() => _apply(YamlSnippets.addColor(text.text, _caret));

  int get _caret {
    final offset = text.selection.baseOffset;
    // No selection yet — the field has never been focused. Treat it as the end
    // of the document, which is where a fresh insertion belongs anyway.
    return offset < 0 ? text.text.length : offset;
  }

  // ── indentation ─────────────────────────────────────────────────────────

  /// Indents the caret's line, or every line the selection touches.
  void indent() => _reindent(YamlIndent.indent);

  /// Removes one level of indentation from the same range.
  void outdent() => _reindent(YamlIndent.outdent);

  /// Runs an indentation edit and lets the ordinary debounce carry it.
  ///
  /// Unlike a snippet this is not necessarily a finished thought — indentation
  /// is usually one keystroke of several while a block is being moved around —
  /// so it waits like typing does rather than committing on the spot.
  void _reindent(TextEditingValue Function(TextEditingValue) edit) {
    final next = edit(text.value);
    if (next.text == text.text) {
      // Nothing moved, but the selection convention may still differ.
      text.selection = next.selection;
      return;
    }
    text.value = next;
  }

  // ── navigation ──────────────────────────────────────────────────────────

  /// Puts the caret on the line the current error points at.
  ///
  /// The banner names a line that may be well off screen in a long document,
  /// which makes it a report the user cannot act on. Focusing the field and
  /// moving the caret there scrolls it into view as a side effect.
  void revealError() {
    final line = _errorLine;
    if (line == null) return;

    final lines = text.text.split('\n');
    final index = (line - 1).clamp(0, lines.length - 1);

    var offset = 0;
    for (var i = 0; i < index; i++) {
      offset += lines[i].length + 1;
    }
    // Past the indentation rather than at column zero: the caret lands on the
    // content the error is about.
    offset += lines[index].length - lines[index].trimLeft().length;

    focus.requestFocus();
    text.selection = TextSelection.collapsed(
      offset: offset.clamp(0, text.text.length),
    );
  }

  /// Writes a snippet result back, then commits it without waiting.
  ///
  /// A button press is a complete, deliberate edit — there is no more typing
  /// coming that the debounce exists to wait for — so the canvas updates the
  /// moment it is pressed.
  void _apply(SnippetEdit edit) {
    if (edit.text == text.text) return;
    text.value = TextEditingValue(
      text: edit.text,
      selection: TextSelection.collapsed(
        offset: edit.caret.clamp(0, edit.text.length),
      ),
    );
    _timer?.cancel();
    _applyText();
  }

  // ── error state ─────────────────────────────────────────────────────────

  void _report(String? message, int? line, {List<String> warnings = const []}) {
    final warning = message != null || warnings.isEmpty
        ? null
        : warnings.length == 1
        ? warnings.first
        : '${warnings.first} (+${warnings.length - 1} more)';
    if (_error == message && _errorLine == line && _warning == warning) return;
    _error = message;
    _errorLine = line;
    _warning = warning;
    text.setErrorLine(line);
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    editor.removeListener(_onFaceChanged);
    text
      ..removeListener(_onTextChanged)
      ..dispose();
    focus.dispose();
    super.dispose();
  }
}
