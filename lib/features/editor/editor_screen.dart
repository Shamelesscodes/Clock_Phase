import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/glass_surface.dart';
import '../../domain/clock_element.dart';
import '../../domain/clock_face.dart';
import '../../render/face_painter.dart';
import 'code_editor_controller.dart';
import 'code_editor_view.dart';
import 'controls.dart';
import 'editor_canvas.dart';
import 'editor_controller.dart';
import 'inspector_panel.dart';
import 'layer_panel.dart';

/// Opens the editor for [face] and saves the result to the library.
Future<void> openEditor(
  BuildContext context,
  WidgetRef ref,
  ClockFace face,
) async {
  final saved = await Navigator.of(context).push<ClockFace>(
    MaterialPageRoute(builder: (_) => EditorScreen(face: face)),
  );
  if (saved == null) return;
  await ref.read(faceLibraryProvider.notifier).save(saved);
  ref
      .read(settingsProvider.notifier)
      .update((s) => s.copyWith(activeFaceId: saved.id));
}

/// Canva-style face designer: canvas on top, inspector or layers below.
class EditorScreen extends ConsumerStatefulWidget {
  const EditorScreen({super.key, required this.face});

  final ClockFace face;

  @override
  ConsumerState<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends ConsumerState<EditorScreen> {
  late final EditorController _controller = EditorController(widget.face);
  _PanelTab _tab = _PanelTab.inspector;
  _ViewMode _mode = _ViewMode.visual;

  /// Built on first use rather than up front.
  ///
  /// It mirrors the face into text on every change the canvas makes, and a
  /// designer who never opens the code view should not pay for that on each
  /// frame of every drag. Once created it stays alive, so switching back and
  /// forth keeps the document — and the caret — where it was.
  CodeEditorController? _code;

  CodeEditorController get _codeController =>
      _code ??= CodeEditorController(editor: _controller);

  @override
  void dispose() {
    _code?.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _setMode(_ViewMode next) {
    if (next == _mode) return;
    // An edit still sitting in the debounce would otherwise be lost the moment
    // the code view stops being the thing on screen.
    _code?.flush();
    setState(() => _mode = next);
  }

  void _save() {
    _code?.flush();
    Navigator.of(context).pop(_controller.prepareForSave(authorName: 'You'));
  }

  /// Confirms discard, then pops. Kept in one place so the toolbar's close
  /// button and the system back gesture behave identically.
  Future<void> _closeWithConfirmation() async {
    final discard = await _confirmDiscard();
    if (!mounted || !discard) return;
    Navigator.of(context).pop();
  }

  Future<bool> _confirmDiscard() async {
    if (!_controller.isDirty) return true;
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Tokens.surfaceRaised,
        title: Text('Discard changes?', style: Tokens.title),
        content: Text('This face has unsaved edits.', style: Tokens.secondary),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Keep editing'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text(
              'Discard',
              style: TextStyle(color: Tokens.danger),
            ),
          ),
        ],
      ),
    );
    return discard ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    // Always previews at full effects, whatever the ambient power mode is set
    // to. Minimal mode forces a black canvas and freezes animations, which
    // would make those controls look broken while editing.
    final options = FaceRenderOptions(is24Hour: settings.is24Hour);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _closeWithConfirmation();
      },
      child: Scaffold(
        backgroundColor: Tokens.base,
        body: SafeArea(
          child: Column(
            children: [
              _EditorToolbar(
                controller: _controller,
                onClose: _closeWithConfirmation,
                onSave: _save,
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  Tokens.spaceMd,
                  0,
                  Tokens.spaceMd,
                  Tokens.spaceSm,
                ),
                child: _ViewModeTabs(mode: _mode, onChanged: _setMode),
              ),
              Expanded(
                child: switch (_mode) {
                  _ViewMode.visual => _visualLayout(options),
                  _ViewMode.code => CodeEditorView(controller: _codeController),
                  _ViewMode.split => _splitLayout(options),
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// The canvas, fitted into a slot [height] tall.
  ///
  /// The height is imposed rather than derived from the aspect ratio because
  /// the aspect ratio alone does not bound anything: on a wide window a 16:10
  /// canvas laid out at the full width is taller than the screen, and the
  /// inspector below it gets squeezed to nothing. Given a bounded slot,
  /// [AspectRatio] shrinks to fit and the canvas simply reads narrower.
  Widget _canvas(FaceRenderOptions options, double height) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: Tokens.spaceMd),
    child: SizedBox(
      height: height,
      child: Center(
        child: AspectRatio(
          // Landscape: the shape the face is actually displayed in.
          aspectRatio: 16 / 10,
          child: ClipRRect(
            borderRadius: Tokens.cardRadius,
            child: EditorCanvas(controller: _controller, options: options),
          ),
        ),
      ),
    ),
  );

  /// Share of the editor's height the canvas may take when it is sharing with
  /// panels below it. The rest has to stay usable — an inspector two rows tall
  /// is worse than a slightly smaller preview.
  static const double _canvasHeightShare = 0.42;

  Widget _visualLayout(FaceRenderOptions options) => LayoutBuilder(
    builder: (context, constraints) => Column(
      children: [
        _canvas(options, constraints.maxHeight * _canvasHeightShare),
        const SizedBox(height: Tokens.spaceSm),
        _AddElementBar(controller: _controller),
        _PanelTabs(tab: _tab, onChanged: (t) => setState(() => _tab = t)),
        Expanded(
          child: switch (_tab) {
            _PanelTab.inspector => InspectorPanel(controller: _controller),
            _PanelTab.layers => LayerPanel(controller: _controller),
          },
        ),
      ],
    ),
  );

  /// Canvas and document at once.
  ///
  /// Side by side once there is width for both to be usable, stacked below
  /// that. The breakpoint is about the code column: much under 400 logical
  /// pixels and a YAML line runs off the side on every line, at which point a
  /// phone is better served by the full-width stack.
  Widget _splitLayout(FaceRenderOptions options) => LayoutBuilder(
    builder: (context, constraints) {
      final code = CodeEditorView(controller: _codeController);

      if (constraints.maxWidth >= 820) {
        return Row(
          children: [
            Expanded(child: _canvas(options, constraints.maxHeight)),
            Expanded(child: code),
          ],
        );
      }

      return Column(
        children: [
          _canvas(options, constraints.maxHeight * _canvasHeightShare),
          const SizedBox(height: Tokens.spaceSm),
          Expanded(child: code),
        ],
      );
    },
  );
}

enum _PanelTab { inspector, layers }

/// Which half of the editor is on screen.
enum _ViewMode { visual, code, split }

class _EditorToolbar extends StatelessWidget {
  const _EditorToolbar({
    required this.controller,
    required this.onClose,
    required this.onSave,
  });

  final EditorController controller;
  final VoidCallback onClose;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => Padding(
        padding: const EdgeInsets.fromLTRB(
          Tokens.spaceSm,
          Tokens.spaceSm,
          Tokens.spaceMd,
          Tokens.spaceSm,
        ),
        child: Row(
          children: [
            IconButton(
              icon: const Icon(Icons.close, size: 21),
              color: Tokens.inkSecondary,
              onPressed: onClose,
            ),
            Expanded(child: _NameField(controller: controller)),
            IconButton(
              icon: const Icon(Icons.undo, size: 20),
              color: controller.canUndo
                  ? Tokens.inkSecondary
                  : Tokens.inkDisabled,
              onPressed: controller.canUndo ? controller.undo : null,
            ),
            IconButton(
              icon: const Icon(Icons.redo, size: 20),
              color: controller.canRedo
                  ? Tokens.inkSecondary
                  : Tokens.inkDisabled,
              onPressed: controller.canRedo ? controller.redo : null,
            ),
            const SizedBox(width: 4),
            GestureDetector(
              onTap: onSave,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: Tokens.accent,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  'Save',
                  style: Tokens.body
                      .weighted(FontWeight.w700)
                      .copyWith(color: const Color(0xFF04120F), fontSize: 14),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NameField extends StatefulWidget {
  const _NameField({required this.controller});

  final EditorController controller;

  @override
  State<_NameField> createState() => _NameFieldState();
}

class _NameFieldState extends State<_NameField> {
  late final TextEditingController _text = TextEditingController(
    text: widget.controller.face.name,
  );

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: _text,
      style: Tokens.title.copyWith(fontSize: 17),
      maxLength: 60,
      decoration: const InputDecoration(
        counterText: '',
        isDense: true,
        border: InputBorder.none,
        hintText: 'Face name',
      ),
      onChanged: widget.controller.setName,
    );
  }
}

/// Quick-add row for every element type.
class _AddElementBar extends StatelessWidget {
  const _AddElementBar({required this.controller});

  final EditorController controller;

  static const _items = [
    (ElementKind.time, Icons.schedule, 'Time'),
    (ElementKind.date, Icons.calendar_today_outlined, 'Date'),
    (ElementKind.text, Icons.text_fields, 'Text'),
    (ElementKind.battery, Icons.battery_5_bar_outlined, 'Battery'),
    (ElementKind.analogHands, Icons.access_time, 'Analog'),
    (ElementKind.shape, Icons.circle_outlined, 'Shape'),
  ];

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: Tokens.spaceMd),
        itemCount: _items.length,
        separatorBuilder: (_, __) => const SizedBox(width: Tokens.spaceSm),
        itemBuilder: (context, index) {
          final (kind, icon, label) = _items[index];
          return GlassSurface(
            borderRadius: BorderRadius.circular(999),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            onTap: () => controller.addElement(kind),
            child: Row(
              children: [
                Icon(icon, size: 16, color: Tokens.accent),
                const SizedBox(width: 7),
                Text(label, style: Tokens.secondary.copyWith(fontSize: 13)),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Visual / Code / Split.
///
/// Switching is a rebuild of one subtree and nothing else: both halves read
/// the same [EditorController], so neither has state to hand over and there is
/// nothing to re-derive on the way in.
class _ViewModeTabs extends StatelessWidget {
  const _ViewModeTabs({required this.mode, required this.onChanged});

  final _ViewMode mode;
  final ValueChanged<_ViewMode> onChanged;

  @override
  Widget build(BuildContext context) {
    return SegmentedRow<_ViewMode>(
      label: '',
      value: mode,
      options: const [
        (_ViewMode.visual, 'Visual'),
        (_ViewMode.code, 'Code'),
        (_ViewMode.split, 'Split'),
      ],
      onChanged: onChanged,
    );
  }
}

class _PanelTabs extends StatelessWidget {
  const _PanelTabs({required this.tab, required this.onChanged});

  final _PanelTab tab;
  final ValueChanged<_PanelTab> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Tokens.spaceMd,
        Tokens.spaceMd,
        Tokens.spaceMd,
        Tokens.spaceSm,
      ),
      child: SegmentedRow<_PanelTab>(
        label: '',
        value: tab,
        options: const [
          (_PanelTab.inspector, 'Properties'),
          (_PanelTab.layers, 'Layers'),
        ],
        onChanged: onChanged,
      ),
    );
  }
}
