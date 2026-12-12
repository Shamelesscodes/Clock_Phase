import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import '../../domain/clock_element.dart';
import '../../domain/clock_face.dart';
import '../../domain/face_templates.dart';

/// Editing session for a single face.
///
/// Holds the face as an immutable value and replaces it wholesale on every
/// edit, which makes undo a matter of keeping previous values rather than
/// implementing an inverse for each operation.
class EditorController extends ChangeNotifier {
  EditorController(ClockFace initial)
    : _face = initial,
      _original = initial,
      _selectedId = initial.elements.isEmpty ? null : initial.elements.last.id;

  ClockFace _face;
  final ClockFace _original;
  String? _selectedId;

  final List<ClockFace> _undoStack = [];
  final List<ClockFace> _redoStack = [];

  /// Undo depth. Each entry is a whole face; designs are capped at 50
  /// elements, so even a full stack is a trivial amount of memory.
  static const int _maxHistory = 60;

  ClockFace get face => _face;
  String? get selectedId => _selectedId;
  bool get canUndo => _undoStack.isNotEmpty;
  bool get canRedo => _redoStack.isNotEmpty;
  bool get isDirty => _face != _original || _undoStack.isNotEmpty;

  ClockElement? get selected {
    final id = _selectedId;
    if (id == null) return null;
    for (final element in _face.elements) {
      if (element.id == id) return element;
    }
    return null;
  }

  int get selectedIndex =>
      _face.elements.indexWhere((e) => e.id == _selectedId);

  // ── history ─────────────────────────────────────────────────────────────

  void _commit(ClockFace next, {bool record = true}) {
    if (next == _face) return;
    if (record) {
      _undoStack.add(_face);
      if (_undoStack.length > _maxHistory) _undoStack.removeAt(0);
      _redoStack.clear();
    }
    _face = next;
    notifyListeners();
  }

  bool _gestureOpen = false;

  /// Marks the start of a continuous interaction (a drag, a slider sweep).
  ///
  /// Without this, dragging an element across the canvas would push one undo
  /// entry per pointer move and make undo useless.
  void beginGesture() {
    if (_gestureOpen) return;
    _gestureOpen = true;
    _undoStack.add(_face);
    if (_undoStack.length > _maxHistory) _undoStack.removeAt(0);
    _redoStack.clear();
  }

  void endGesture() {
    if (!_gestureOpen) return;
    _gestureOpen = false;
    // A gesture that changed nothing should not leave an undo entry behind.
    if (_undoStack.isNotEmpty && _undoStack.last == _face) {
      _undoStack.removeLast();
    }
  }

  void undo() {
    if (_undoStack.isEmpty) return;
    _redoStack.add(_face);
    _face = _undoStack.removeLast();
    _ensureSelectionValid();
    notifyListeners();
  }

  void redo() {
    if (_redoStack.isEmpty) return;
    _undoStack.add(_face);
    _face = _redoStack.removeLast();
    _ensureSelectionValid();
    notifyListeners();
  }

  void _ensureSelectionValid() {
    if (_selectedId == null) return;
    if (!_face.elements.any((e) => e.id == _selectedId)) {
      _selectedId = _face.elements.isEmpty ? null : _face.elements.last.id;
    }
  }

  /// Swaps in a wholly new face, as the code editor does each time the text
  /// parses cleanly.
  ///
  /// One undo entry per accepted parse, not per keystroke — the code editor
  /// debounces before it gets here, and it declines to call at all when the
  /// new face is equivalent to the current one. Undo from the code view
  /// therefore steps back through meaningful edits rather than through typing.
  ///
  /// Selection survives by id when the element it points at is still in the
  /// document, so renaming a colour in YAML does not clear what is selected on
  /// the canvas.
  void replaceFace(ClockFace next) {
    if (identical(next, _face)) return;
    _undoStack.add(_face);
    if (_undoStack.length > _maxHistory) _undoStack.removeAt(0);
    _redoStack.clear();
    _face = next;
    _ensureSelectionValid();
    notifyListeners();
  }

  // ── selection ───────────────────────────────────────────────────────────

  void select(String? id) {
    if (_selectedId == id) return;
    _selectedId = id;
    notifyListeners();
  }

  /// Topmost element whose hit box contains [point], in normalized coords.
  ///
  /// Walks back-to-front so the element drawn on top is the one selected,
  /// matching what the user sees.
  String? hitTest(Offset point, Size canvasSize) {
    for (var i = _face.elements.length - 1; i >= 0; i--) {
      final element = _face.elements[i];
      if (!element.visible || element.locked) continue;
      if (hitBoxOf(element, canvasSize).contains(
        Offset(point.dx * canvasSize.width, point.dy * canvasSize.height),
      )) {
        return element.id;
      }
    }
    return null;
  }

  // ── element edits ───────────────────────────────────────────────────────

  void updateSelected(
    ClockElement Function(ClockElement) transform, {
    bool record = true,
  }) {
    final index = selectedIndex;
    if (index < 0) return;
    final elements = [..._face.elements];
    elements[index] = transform(elements[index]);
    _commit(_face.copyWith(elements: elements), record: record);
  }

  /// Moves the selection to a new normalized position, clamped to the canvas.
  void moveSelectedTo(double x, double y) {
    updateSelected(
      (e) => e.copyBase(xRatio: x.clamp(0.0, 1.0), yRatio: y.clamp(0.0, 1.0)),
      record: false,
    );
  }

  /// Scales the selection by [factor], relative to the size it had when the
  /// current gesture began.
  ///
  /// "Size" means something different per element type — a font size for text,
  /// a radius for a dial, width and height for a rectangle — so a corner drag
  /// maps onto whichever property actually governs the element's extent.
  void scaleSelected(double factor, ClockElement reference) {
    final index = selectedIndex;
    if (index < 0) return;

    // Clamped hard: a runaway drag that pushes a font to 800 sp makes the face
    // unrecoverable without undo, and pinching to zero makes it invisible.
    final f = factor.clamp(0.1, 6.0);
    int scaleFont(int base) => (base * f).round().clamp(6, 220);
    double scaleRatio(double base, double max) => (base * f).clamp(0.01, max);

    final scaled = switch (reference) {
      TimeElement(:final fontSizeSp) => reference.copyWith(
        fontSizeSp: scaleFont(fontSizeSp),
      ),
      DateElement(:final fontSizeSp) => reference.copyWith(
        fontSizeSp: scaleFont(fontSizeSp),
      ),
      TextElement(:final fontSizeSp) => reference.copyWith(
        fontSizeSp: scaleFont(fontSizeSp),
      ),
      BatteryElement(:final fontSizeSp) => reference.copyWith(
        fontSizeSp: scaleFont(fontSizeSp),
      ),
      AnalogHandsElement(:final radiusRatio) => reference.copyWith(
        radiusRatio: scaleRatio(radiusRatio, 0.5),
      ),
      DotScaleElement(:final dotRadius, :final dotSpacing) =>
        reference.copyWith(
          dotRadius: scaleRatio(dotRadius, 0.2),
          dotSpacing: scaleRatio(dotSpacing, 0.5),
        ),
      ShapeElement(
        :final shapeType,
        :final radiusRatio,
        :final widthRatio,
        :final heightRatio,
      ) =>
        switch (shapeType) {
          ShapeType.circle ||
          ShapeType.ring ||
          ShapeType.polygon ||
          ShapeType.path => reference.copyWith(
            radiusRatio: scaleRatio(radiusRatio, 0.5),
          ),
          ShapeType.rectangle => reference.copyWith(
            widthRatio: scaleRatio(widthRatio, 1.0),
            heightRatio: scaleRatio(heightRatio, 1.0),
          ),
          ShapeType.line => reference.copyWith(
            widthRatio: scaleRatio(widthRatio, 1.0),
          ),
        },
    };

    final elements = [..._face.elements];
    elements[index] = scaled;
    _commit(_face.copyWith(elements: elements), record: false);
  }

  void addElement(ElementKind kind) {
    final element = newElementOf(
      kind,
      seed: DateTime.now().millisecondsSinceEpoch,
    );
    _selectedId = element.id;
    _commit(_face.copyWith(elements: [..._face.elements, element]));
  }

  void deleteSelected() {
    final index = selectedIndex;
    if (index < 0) return;
    final elements = [..._face.elements]..removeAt(index);
    _selectedId = elements.isEmpty
        ? null
        : elements[math.min(index, elements.length - 1)].id;
    _commit(_face.copyWith(elements: elements));
  }

  void duplicateSelected() {
    final index = selectedIndex;
    if (index < 0) return;
    final source = _face.elements[index];
    final copy = source.copyBase(
      id: '${source.id}_${DateTime.now().millisecondsSinceEpoch}',
      // Offset so the duplicate is visibly a separate object rather than
      // hiding exactly behind its source.
      xRatio: (source.xRatio + 0.04).clamp(0.0, 1.0),
      yRatio: (source.yRatio + 0.04).clamp(0.0, 1.0),
    );
    final elements = [..._face.elements]..insert(index + 1, copy);
    _selectedId = copy.id;
    _commit(_face.copyWith(elements: elements));
  }

  void toggleVisibility(String id) =>
      _mutateById(id, (e) => e.copyBase(visible: !e.visible));

  void toggleLock(String id) =>
      _mutateById(id, (e) => e.copyBase(locked: !e.locked));

  void _mutateById(String id, ClockElement Function(ClockElement) transform) {
    final index = _face.elements.indexWhere((e) => e.id == id);
    if (index < 0) return;
    final elements = [..._face.elements];
    elements[index] = transform(elements[index]);
    _commit(_face.copyWith(elements: elements));
  }

  // ── layer order ─────────────────────────────────────────────────────────
  // Index 0 is painted first, so "up" in the layer list means later in the
  // list — the reverse of the array index.

  void moveLayer(LayerMove move) {
    final index = selectedIndex;
    if (index < 0) return;
    final elements = [..._face.elements];
    final target = switch (move) {
      LayerMove.up => math.min(index + 1, elements.length - 1),
      LayerMove.down => math.max(index - 1, 0),
      LayerMove.top => elements.length - 1,
      LayerMove.bottom => 0,
    };
    if (target == index) return;
    final element = elements.removeAt(index);
    elements.insert(target, element);
    _commit(_face.copyWith(elements: elements));
  }

  void reorder(int oldIndex, int newIndex) {
    final elements = [..._face.elements];
    if (oldIndex < 0 || oldIndex >= elements.length) return;
    final target = newIndex.clamp(0, elements.length - 1);
    final element = elements.removeAt(oldIndex);
    elements.insert(target, element);
    _commit(_face.copyWith(elements: elements));
  }

  // ── face-level edits ────────────────────────────────────────────────────

  void setBackground(ClockBackground background) =>
      _commit(_face.copyWith(background: background));

  void setName(String name) => _commit(_face.copyWith(name: name));

  void setCategory(String category) => _commit(
    _face.copyWith(metadata: {..._face.metadata, 'category': category}),
  );

  /// Prepares the face for saving into the user's library.
  ///
  /// A bundled face lives in the app's assets and cannot be written to, so
  /// saving an edited built-in has to produce a new face rather than fail.
  ClockFace prepareForSave({required String authorName}) {
    var result = _face;
    if (result.isBuiltIn) {
      result = result.fork(
        Author(name: authorName),
        nowMillis: DateTime.now().millisecondsSinceEpoch,
      );
      // fork() renames to "— Remix"; keep whatever the user actually typed.
      result = result.copyWith(name: _face.name);
    }
    return result;
  }

  // ── power estimate ──────────────────────────────────────────────────────

  /// Rough share of the panel this design lights up, 0–1.
  ///
  /// On OLED, power tracks emitted light closely, so relative luminance times
  /// covered area is a decent proxy. It is presented as guidance, not a
  /// measurement — enough to tell a true-black design from a bright gradient.
  double get powerScore {
    var score = _backgroundLuminance(_face.background);

    for (final element in _face.elements) {
      if (!element.visible) continue;
      final luminance =
          Color(element.color).computeLuminance() * element.opacity;
      score += luminance * _coverageOf(element);
    }
    return score.clamp(0.0, 1.0);
  }

  String get powerLabel {
    final score = powerScore;
    if (score < 0.06) return 'Very low';
    if (score < 0.16) return 'Low';
    if (score < 0.34) return 'Moderate';
    return 'High';
  }

  static double _backgroundLuminance(ClockBackground background) =>
      switch (background) {
        SolidBackground(:final color) => Color(color).computeLuminance(),
        LinearGradientBackground(:final colors) =>
          colors.isEmpty
              ? 0.0
              : colors
                        .map((c) => Color(c).computeLuminance())
                        .reduce((a, b) => a + b) /
                    colors.length,
        // The glow covers a fraction of the canvas at low alpha, so it
        // contributes far less than its color alone suggests.
        RadialGlowBackground(:final canvasColor, :final accentGlow) =>
          Color(canvasColor).computeLuminance() +
              Color(accentGlow).computeLuminance() * 0.06,
        // A photograph's luminance is not knowable without decoding it, and
        // the estimate has to answer before that could happen. Mid-grey is the
        // honest guess for an arbitrary picture, scaled down by how much of it
        // the scrim covers — which is the one part the design does control.
        ImageBackground(
          :final opacity,
          :final overlayOpacity,
          :final canvasColor,
        ) =>
          (0.45 * opacity * (1.0 - overlayOpacity) +
                  Color(canvasColor).computeLuminance() * overlayOpacity)
              .clamp(0.0, 1.0),
      };

  /// Approximate fraction of the canvas an element covers.
  static double _coverageOf(ClockElement element) => switch (element) {
    TimeElement(:final fontSizeSp) => (fontSizeSp / 360.0) * 0.42,
    DateElement(:final fontSizeSp) => (fontSizeSp / 360.0) * 0.30,
    TextElement(:final fontSizeSp, :final text) =>
      (fontSizeSp / 360.0) * (text.length / 24.0).clamp(0.05, 0.6),
    BatteryElement(:final fontSizeSp) => (fontSizeSp / 360.0) * 0.14,
    AnalogHandsElement(:final radiusRatio) => radiusRatio * 0.10,
    DotScaleElement(:final dotCount, :final dotSpacing) =>
      dotCount * dotSpacing * 0.01,
    ShapeElement(
      :final shapeType,
      :final radiusRatio,
      :final widthRatio,
      :final heightRatio,
    ) =>
      switch (shapeType) {
        ShapeType.circle => math.pi * radiusRatio * radiusRatio,
        ShapeType.ring ||
        ShapeType.polygon ||
        ShapeType.path => radiusRatio * 0.06,
        ShapeType.rectangle => widthRatio * heightRatio,
        ShapeType.line => widthRatio * 0.006,
      },
  };
}

enum LayerMove { up, down, top, bottom }

/// Selection box for an element, in canvas pixels.
///
/// Text metrics are approximated rather than measured: the editor only needs
/// a target big enough to grab and a frame that reads as "this one", and
/// running a real text layout per element per pointer move would be wasteful.
Rect hitBoxOf(ClockElement element, Size canvasSize) {
  final center = Offset(
    element.xRatio * canvasSize.width,
    element.yRatio * canvasSize.height,
  );
  final scale = canvasSize.shortestSide / 360.0;

  final size = switch (element) {
    TimeElement(:final fontSizeSp, :final showSeconds) => Size(
      fontSizeSp * scale * (showSeconds ? 4.9 : 3.0),
      fontSizeSp * scale * 1.25,
    ),
    DateElement(:final fontSizeSp, :final dateFormat) => Size(
      fontSizeSp * scale * dateFormat.length * 0.52,
      fontSizeSp * scale * 1.5,
    ),
    TextElement(:final fontSizeSp, :final text) => Size(
      math.max(fontSizeSp * scale * text.length * 0.58, 40 * scale),
      fontSizeSp * scale * 1.6,
    ),
    BatteryElement(:final fontSizeSp) => Size(
      fontSizeSp * scale * 4.2,
      fontSizeSp * scale * 1.7,
    ),
    AnalogHandsElement(:final radiusRatio) => Size.square(
      radiusRatio * canvasSize.shortestSide * 2.1,
    ),
    DotScaleElement(:final dotCount, :final dotSpacing, :final orientation) =>
      orientation == DotScaleOrientation.horizontal
          ? Size(dotCount * dotSpacing * canvasSize.shortestSide, 28 * scale)
          : Size(28 * scale, dotCount * dotSpacing * canvasSize.shortestSide),
    ShapeElement(
      :final shapeType,
      :final radiusRatio,
      :final widthRatio,
      :final heightRatio,
    ) =>
      switch (shapeType) {
        ShapeType.circle ||
        ShapeType.ring ||
        ShapeType.polygon ||
        ShapeType.path => Size.square(
          radiusRatio * canvasSize.shortestSide * 2.1,
        ),
        ShapeType.rectangle => Size(
          widthRatio * canvasSize.width,
          heightRatio * canvasSize.height,
        ),
        ShapeType.line => Size(widthRatio * canvasSize.width, 28 * scale),
      },
  };

  // Floor the grab target so a tiny element is still reachable with a finger.
  return Rect.fromCenter(
    center: center,
    width: math.max(size.width, 44),
    height: math.max(size.height, 44),
  );
}
