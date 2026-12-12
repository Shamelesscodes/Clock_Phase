import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/tokens.dart';
import '../../core/widgets/glass_surface.dart';
import 'code_editor_controller.dart';
import 'yaml_indent.dart';

/// The YAML view of the face being edited.
///
/// A snippet row, an error banner, and a gutter-plus-field pair that stay in
/// alignment. Everything about what the text *means* lives in
/// [CodeEditorController]; this is only how it looks.
class CodeEditorView extends StatelessWidget {
  const CodeEditorView({super.key, required this.controller});

  final CodeEditorController controller;

  /// Type metrics, shared by the gutter and the field.
  ///
  /// Line numbers only line up with their lines if both agree on the line box
  /// to the pixel, so the number is fixed here once and every box is built
  /// from it rather than each side being styled independently and hoping.
  static const double _fontSize = 12.5;
  static const double _lineHeight = 1.6;
  static const double _lineBox = _fontSize * _lineHeight;
  static const double _gutterWidth = 44;
  static const double _padding = Tokens.spaceSm;

  static const TextStyle _codeStyle = TextStyle(
    fontFamily: Tokens.fontMono,
    fontSize: _fontSize,
    height: _lineHeight,
    color: Tokens.inkPrimary,
  );

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SnippetBar(controller: controller),
          _ErrorBanner(
            message: controller.error ?? controller.warning,
            isWarning: !controller.hasError,
            onTap: controller.errorLine == null ? null : controller.revealError,
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                Tokens.spaceMd,
                Tokens.spaceSm,
                Tokens.spaceMd,
                Tokens.spaceMd,
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Tokens.ambientBlack.withValues(alpha: 0.45),
                  borderRadius: Tokens.tileRadius,
                  border: Border.all(
                    color: controller.hasError
                        ? Tokens.danger.withValues(alpha: 0.45)
                        : Tokens.hairline,
                  ),
                ),
                child: ClipRRect(
                  borderRadius: Tokens.tileRadius,
                  child: _CodeField(controller: controller),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Gutter and text field, sharing one vertical scroll.
///
/// The field is laid out at the full width of its longest line inside a
/// horizontal scroll rather than being allowed to soft-wrap. Wrapping is what
/// breaks a line-number gutter: the moment one logical line occupies two
/// visual rows, every number below it points at the wrong place, and there is
/// no way to find out that it happened from outside the text field. Scrolling
/// sideways is the honest trade — and it is what a code editor does anyway.
class _CodeField extends StatelessWidget {
  const _CodeField({required this.controller});

  final CodeEditorController controller;

  @override
  Widget build(BuildContext context) {
    // Listens to the text controller directly, not to the [CodeEditorController]
    // wrapping it. The outer one only notifies when the error state changes, so
    // driving the gutter from it would leave the line numbers a debounce behind
    // the text they are numbering — and a line added by pressing return would
    // not get one until the next parse.
    return ListenableBuilder(
      listenable: controller.text,
      builder: (context, _) => _buildField(controller.text.text),
    );
  }

  Widget _buildField(String text) {
    final lines = text.split('\n');

    return LayoutBuilder(
      builder: (context, constraints) {
        final available =
            constraints.maxWidth -
            CodeEditorView._gutterWidth -
            CodeEditorView._padding;

        return SingleChildScrollView(
          padding: const EdgeInsets.symmetric(
            vertical: CodeEditorView._padding,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Gutter(
                count: lines.length,
                errorLine: controller.errorLine,
                activeLine: _caretLine(text),
              ),
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SizedBox(
                    width: math.max(_widthOf(lines), available),
                    child: _IndentShortcuts(
                      controller: controller,
                      child: TextField(
                        controller: controller.text,
                        focusNode: controller.focus,
                        maxLines: null,
                        expands: false,
                        style: CodeEditorView._codeStyle,
                        cursorColor: Tokens.accent,
                        cursorWidth: 1.5,
                        keyboardType: TextInputType.multiline,
                        textCapitalization: TextCapitalization.none,
                        // Return continues the indentation of the line above,
                        // which on a software keyboard is the difference
                        // between nesting a key and counting out spaces by
                        // hand on a long-pressed space bar.
                        inputFormatters: const [YamlAutoIndentFormatter()],
                        // Autocorrect on a document of schema tokens does
                        // nothing but corrupt them.
                        autocorrect: false,
                        enableSuggestions: false,
                        // Forced so every line box is exactly `_lineBox` tall,
                        // whatever glyphs happen to be on it — the gutter is
                        // laid out against that number, not measured from this.
                        strutStyle: const StrutStyle(
                          fontFamily: Tokens.fontMono,
                          fontSize: CodeEditorView._fontSize,
                          height: CodeEditorView._lineHeight,
                          forceStrutHeight: true,
                        ),
                        decoration: const InputDecoration(
                          isDense: true,
                          border: InputBorder.none,
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  /// One-based line the caret sits on, or null when the field has never been
  /// focused and there is no caret to mark.
  int? _caretLine(String text) {
    final offset = controller.text.selection.baseOffset;
    if (offset < 0) return null;

    var line = 1;
    for (var i = 0; i < offset && i < text.length; i++) {
      if (text.codeUnitAt(i) == 0x0A) line++;
    }
    return line;
  }

  /// Width of the longest line.
  ///
  /// The face is monospaced, so the longest line is the one with the most
  /// characters and a single measurement covers the document — no need to lay
  /// out every line to find the widest.
  static double _widthOf(List<String> lines) {
    var longest = '';
    for (final line in lines) {
      if (line.length > longest.length) longest = line;
    }
    final painter = TextPainter(
      text: TextSpan(text: longest, style: CodeEditorView._codeStyle),
      textDirection: TextDirection.ltr,
    )..layout();
    final width = painter.width;
    painter.dispose();
    // A little slack so the caret at the end of the longest line is not
    // clipped against the edge.
    return width + 16;
  }
}

/// Tab and Shift-Tab, for the keyboards that have them.
///
/// The auto-indent formatter covers return on every platform; this covers the
/// other half of indentation on the ones with a physical keyboard. Tab is
/// bound away from focus traversal deliberately — in a field whose whole
/// subject is indentation, moving focus is never what it was pressed for, and
/// the field is still escapable by tapping out of it.
class _IndentShortcuts extends StatelessWidget {
  const _IndentShortcuts({required this.controller, required this.child});

  final CodeEditorController controller;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.tab): controller.indent,
        const SingleActivator(LogicalKeyboardKey.tab, shift: true):
            controller.outdent,
      },
      child: child,
    );
  }
}

class _Gutter extends StatelessWidget {
  const _Gutter({
    required this.count,
    required this.errorLine,
    required this.activeLine,
  });

  final int count;
  final int? errorLine;

  /// The line the caret is on, marked so the eye can find its place again
  /// after looking across at the canvas.
  final int? activeLine;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: CodeEditorView._gutterWidth,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 1; i <= count; i++)
            SizedBox(
              height: CodeEditorView._lineBox,
              child: Padding(
                padding: const EdgeInsets.only(right: CodeEditorView._padding),
                child: Text(
                  '$i',
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontFamily: Tokens.fontMono,
                    fontSize: CodeEditorView._fontSize - 0.5,
                    height: CodeEditorView._lineHeight,
                    // An error outranks the caret: if the caret is sitting on
                    // the broken line, the thing worth saying is that it is
                    // broken.
                    color: switch (i) {
                      _ when i == errorLine => Tokens.danger,
                      _ when i == activeLine => Tokens.inkSecondary,
                      _ => Tokens.inkDisabled,
                    },
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The three quick actions above the field.
class _SnippetBar extends StatelessWidget {
  const _SnippetBar({required this.controller});

  final CodeEditorController controller;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: Tokens.spaceMd),
        children: [
          _SnippetChip(
            icon: Icons.add,
            label: 'Add Text',
            onTap: controller.insertTextElement,
          ),
          const SizedBox(width: Tokens.spaceSm),
          _SnippetChip(
            icon: Icons.blur_on,
            label: 'Add Pulse Animation',
            onTap: controller.insertPulseAnimation,
          ),
          const SizedBox(width: Tokens.spaceSm),
          _SnippetChip(
            icon: Icons.palette_outlined,
            label: 'Color Snippet',
            onTap: controller.insertColor,
          ),
        ],
      ),
    );
  }
}

class _SnippetChip extends StatelessWidget {
  const _SnippetChip({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GlassSurface(
      borderRadius: BorderRadius.circular(999),
      padding: const EdgeInsets.symmetric(horizontal: 14),
      onTap: onTap,
      child: Row(
        children: [
          Icon(icon, size: 16, color: Tokens.accent),
          const SizedBox(width: 7),
          Text(label, style: Tokens.secondary.copyWith(fontSize: 13)),
        ],
      ),
    );
  }
}

/// The inline parse-error report.
///
/// Collapses to nothing when the document is good, so a valid face gives the
/// editor its full height back rather than reserving a permanent empty strip.
class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({
    required this.message,
    this.isWarning = false,
    this.onTap,
  });

  /// A warning is drawn in the warm accent rather than danger red, and says
  /// the canvas took the edit — because it did.
  final bool isWarning;

  /// Already carries its own position prefix when it has one, so the banner
  /// does not need the line number a second time — the gutter marks it.
  final String? message;

  /// Jumps the caret to the offending line, when the failure named one.
  ///
  /// A banner reporting a line the user then has to go and find by hand is
  /// only half a report, and in a document long enough to need scrolling that
  /// is the tedious half.
  final VoidCallback? onTap;

  Color get _tone => isWarning ? Tokens.accentWarm : Tokens.danger;

  @override
  Widget build(BuildContext context) {
    return AnimatedSize(
      duration: Tokens.motionFast,
      curve: Tokens.motionCurve,
      alignment: Alignment.topCenter,
      child: message == null
          ? const SizedBox(width: double.infinity)
          : Padding(
              padding: const EdgeInsets.fromLTRB(
                Tokens.spaceMd,
                Tokens.spaceSm,
                Tokens.spaceMd,
                0,
              ),
              child: GestureDetector(
                onTap: onTap,
                behavior: HitTestBehavior.opaque,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: Tokens.spaceMd,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: _tone.withValues(alpha: 0.10),
                    borderRadius: Tokens.tileRadius,
                    border: Border.all(color: _tone.withValues(alpha: 0.35)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 1),
                        child: Icon(
                          isWarning
                              ? Icons.info_outline_rounded
                              : Icons.error_outline,
                          size: 16,
                          color: _tone,
                        ),
                      ),
                      const SizedBox(width: Tokens.spaceSm),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              message!,
                              style: Tokens.secondary.copyWith(
                                color: Tokens.inkPrimary,
                                fontSize: 12.5,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              // Says what did *not* happen, which is the part
                              // that keeps a red banner from reading as data
                              // loss — and, when there is one, where to look.
                              isWarning
                                  ? 'The rest of the design is on the canvas.'
                                  : onTap == null
                                  ? 'The canvas is still showing your last '
                                        'valid design.'
                                  : 'The canvas is still showing your last '
                                        'valid design. Tap to go to the line.',
                              style: Tokens.secondary.copyWith(fontSize: 11.5),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}
