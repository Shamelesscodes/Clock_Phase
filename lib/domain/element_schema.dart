/// Every property of every element type, described once.
///
/// Before this table a single property lived in up to ten places: the field,
/// the constructor, `copyWith`, `copyBase`, `toJson`, the codec's parser, a
/// global list of bindable keys in the codec, the painter's per-type binding
/// code, and the validator. Nothing tied them together, so they drifted — five
/// of the seven element types had a `copyWith` that silently dropped the
/// element's bindings, and a binding on a property its type does not apply
/// parsed, saved and did nothing without a word.
///
/// Now parsing, serializing, per-frame binding and the checks all read this
/// table. The class itself still needs its field, constructor and `copyWith` —
/// Dart has no reflection and this project deliberately has no codegen — but a
/// property's *behaviour* is declared in one place, and the schema's self-test
/// (`test/element_schema_test.dart`) exercises every entry, so a setter that
/// drops a field fails a test rather than a user's face.
library;

import 'clock_element.dart';

/// How a property relates to `=expression` values.
enum BindingMode {
  /// Literal values only. An expression in its place is reported and the
  /// property keeps its default.
  none,

  /// Evaluated every frame and applied to the element.
  applied,

  /// Accepted and kept in the document, but never evaluated.
  ///
  /// Only for the colour properties that the codec used to accept an
  /// expression for: the expression language produces numbers, not colours,
  /// so the binding can never mean anything, but faces that contain one keep
  /// their text on save. The validator says it has no effect.
  retained,
}

/// One property of one element type.
///
/// [E] is the element class and [V] the Dart value. Every public member takes
/// a plain [ClockElement] and `Object?` rather than `E` and `V`, so a
/// `Prop<TimeElement, int>` can sit in a `List<Prop<ClockElement, Object?>>`
/// alongside everything else without tripping Dart's covariance checks.
final class Prop<E extends ClockElement, V> {
  Prop(
    this.key, {
    required V Function(Object? raw) read,
    required V Function(E element) get,
    required E Function(E element, V value) set,
    required Object? Function(V value) write,
    required this.sample,
    this.aliases = const [],
    bool Function(E element)? emitIf,
    this.binding = BindingMode.none,
    V Function(double value)? fromNumber,
  }) : _read = read,
       _get = get,
       _set = set,
       _write = write,
       _emitIf = emitIf,
       _fromNumber = fromNumber,
       assert(
         binding != BindingMode.applied || fromNumber != null,
         'An applied binding needs fromNumber to turn a result into a value.',
       );

  /// The key written to the document.
  final String key;

  /// Older or alternative spellings still accepted when reading. Never written.
  final List<String> aliases;

  final BindingMode binding;

  /// A value different from the default, used by the schema's self-test to
  /// prove the property survives every setter and a round trip.
  final V sample;

  /// Reads a raw document value, supplying the default when it is absent or
  /// unreadable. Returns null only for properties whose absence is null.
  final V Function(Object? raw) _read;
  final V Function(E element) _get;
  final E Function(E element, V value) _set;
  final Object? Function(V value) _write;

  /// When the value is written. Absent means always. Lets a face that does not
  /// use a property serialize exactly as it did before the property existed.
  final bool Function(E element)? _emitIf;

  /// Turns an expression's result into a value, for applied bindings.
  final V Function(double value)? _fromNumber;

  /// Every key this property answers to, canonical first.
  List<String> get keys => [key, ...aliases];

  bool get takesExpressions => binding != BindingMode.none;

  bool get isApplied => binding == BindingMode.applied;

  /// Whether the property holds free text, where a leading `=` is a literal
  /// character rather than an expression.
  bool get isText => V == String;

  /// The value an element gets when the document does not mention this
  /// property, in document form.
  Object? get defaultInDocument {
    final value = _read(null);
    return value == null ? null : _write(value);
  }

  /// The first value present under any of [keys].
  Object? _raw(Map<String, Object?> document) {
    for (final k in keys) {
      final value = document[k];
      if (value != null) return value;
    }
    return null;
  }

  /// Reads this property from [document] into [element].
  ClockElement decode(ClockElement element, Map<String, Object?> document) {
    final value = _read(_raw(document));
    return value == null ? element : _set(element as E, value);
  }

  bool isBound(ClockElement element) =>
      takesExpressions && element.propertyBindings.containsKey(key);

  bool emits(ClockElement element) =>
      isBound(element) || (_emitIf?.call(element as E) ?? true);

  /// The document form: the expression when bound, the value otherwise.
  Object? encode(ClockElement element) => isBound(element)
      ? _formatBindingExpr(element.propertyBindings[key]!)
      : encodeValue(element);

  /// The document form of the value alone, ignoring any binding.
  Object? encodeValue(ClockElement element) => _write(_get(element as E));

  /// The value [element] holds.
  Object? valueOf(ClockElement element) => _get(element as E);

  ClockElement withSample(ClockElement element) => _set(element as E, sample);

  /// Applies an expression's result. Only valid for [isApplied] properties.
  ClockElement bindNumber(ClockElement element, double value) =>
      _set(element as E, _fromNumber!(value));
}

typedef _AnyProp = Prop<ClockElement, Object?>;

/// The properties of one element type, and everything derived from them.
final class ElementSchema {
  ElementSchema._(this.kind, this._create, List<_AnyProp> own)
    : properties = List.unmodifiable([..._base, ...own]) {
    for (final p in properties) {
      for (final k in p.keys) {
        assert(
          !_byKey.containsKey(k),
          '${kindToken(kind)} declares "$k" twice',
        );
        _byKey[k] = p;
      }
    }
  }

  final ElementKind kind;

  /// Base properties first, then the type's own, in the order they are
  /// written — which is the order the document has always had.
  final List<Prop<ClockElement, Object?>> properties;

  final ClockElement Function(String id) _create;
  final Map<String, _AnyProp> _byKey = {};

  static ElementSchema of(ElementKind kind) => _schemas[kind]!;

  /// Keys an element may carry that are structure rather than properties.
  static const Set<String> structuralKeys = {'type', 'id', 'bindings'};

  String get _typeName => kindToken(kind);

  /// The property answering to [key], canonical or alias.
  Prop<ClockElement, Object?>? property(String key) => _byKey[key];

  /// An element of this type holding every property's default. The starting
  /// point of [decode], and of the self-test.
  ClockElement blank(String id) {
    var element = _create(id);
    for (final p in properties) {
      element = p.decode(element, const {});
    }
    return element;
  }

  // ── reading ─────────────────────────────────────────────────────────────

  ClockElement decode(Map<String, Object?> document, {required String id}) {
    var element = _create(id);
    for (final p in properties) {
      element = p.decode(element, document);
    }
    final bindings = _bindingsFrom(document);
    return bindings.isEmpty
        ? element
        : element.copyBase(propertyBindings: bindings);
  }

  /// Collects an element's expressions: everything in its `bindings` block,
  /// then any property that takes expressions written as `=expression` inline.
  ///
  /// Inline expressions are taken only for this type's own properties. The
  /// codec used to take them for a global list of keys regardless of type, so
  /// `rotation: '=…'` on a TIME element became a binding that nothing read and
  /// that vanished on the next save. Now it is an unknown key, and [lint] says
  /// so.
  Map<String, String> _bindingsFrom(Map<String, Object?> document) {
    final bindings = <String, String>{};

    final block = document['bindings'];
    if (block is Map) {
      for (final entry in block.entries) {
        final value = entry.value?.toString().trim();
        if (value == null || value.isEmpty) continue;
        final key = entry.key.toString();
        bindings[_byKey[key]?.key ?? key] = _stripEquals(value);
      }
    }

    for (final p in properties) {
      if (!p.takesExpressions) continue;
      for (final k in p.keys) {
        final value = document[k];
        if (value is String && value.trim().startsWith('=')) {
          bindings[p.key] = _stripEquals(value.trim());
          break;
        }
      }
    }
    return bindings;
  }

  // ── writing ─────────────────────────────────────────────────────────────

  Map<String, Object?> encode(ClockElement element) => {
    'type': _typeName,
    'id': element.id,
    for (final p in properties)
      if (p.emits(element)) p.key: p.encode(element),
  };

  // ── binding ─────────────────────────────────────────────────────────────

  /// [element] with every applied binding evaluated for this frame.
  ///
  /// [evaluate] returns null for an expression that fails, which leaves the
  /// property at its authored value: a typo should leave an element where
  /// its author put it, not collapse it to zero.
  ClockElement resolveBindings(
    ClockElement element,
    double? Function(String expression) evaluate,
  ) {
    var resolved = element;
    for (final p in properties) {
      if (!p.isApplied) continue;
      final expression = element.propertyBindings[p.key];
      if (expression == null) continue;
      final value = evaluate(expression);
      if (value != null) resolved = p.bindNumber(resolved, value);
    }
    return resolved;
  }

  /// The expressions that actually drive [element] — the ones that decide
  /// whether a face needs frames or per-second ticks. A binding that is never
  /// evaluated must not keep a display awake.
  Iterable<String> appliedExpressions(ClockElement element) sync* {
    for (final entry in element.propertyBindings.entries) {
      if (_byKey[entry.key]?.isApplied ?? false) yield entry.value;
    }
  }

  // ── checks ──────────────────────────────────────────────────────────────

  /// Bindings on [element] that will never be evaluated, as messages.
  List<String> inertBindings(ClockElement element) => [
    for (final key in element.propertyBindings.keys)
      if (!(_byKey[key]?.isApplied ?? false))
        _byKey[key]?.binding == BindingMode.retained
            ? 'Element [${element.id}] "$key" is bound to an expression, but '
                  'expressions produce numbers, not colours, so it has no '
                  'effect.'
            : 'Element [${element.id}] "$key" can\'t be bound on $_typeName, '
                  'so the expression has no effect.',
  ];

  /// Problems in a raw element document that parsing silently tolerates:
  /// misspelled or foreign keys, and expressions on properties that only take
  /// literals.
  List<String> lint(Map<String, Object?> document, {required String id}) {
    final notes = <String>[];
    for (final entry in document.entries) {
      final key = entry.key;
      // A leading underscore is how a face carries a comment.
      if (structuralKeys.contains(key) || key.startsWith('_')) continue;

      final p = _byKey[key];
      if (p == null) {
        final guess = _closestKey(key);
        notes.add(
          guess == null
              ? 'Element [$id] $_typeName has no "$key" property, so it is '
                    'ignored.'
              : 'Element [$id] $_typeName has no "$key" property — did you '
                    'mean "$guess"?',
        );
        continue;
      }

      final value = entry.value;
      if (value is String &&
          value.trim().startsWith('=') &&
          !p.takesExpressions &&
          !p.isText) {
        notes.add(
          'Element [$id] "$key" can\'t be an expression on $_typeName, so '
          '${p.defaultInDocument} is used instead.',
        );
      }
    }
    return notes;
  }

  /// The nearest key this type actually has, for a misspelling.
  String? _closestKey(String typed) {
    final needle = typed.toLowerCase();
    String? best;
    var bestDistance = 3; // Two edits or fewer counts as a typo.
    for (final candidate in _byKey.keys) {
      final hay = candidate.toLowerCase();
      if (hay == needle) return candidate;
      final distance = _editDistance(needle, hay, bestDistance);
      if (distance < bestDistance) {
        bestDistance = distance;
        best = candidate;
      }
    }
    return best;
  }
}

/// Levenshtein distance, giving up once it reaches [limit].
int _editDistance(String a, String b, int limit) {
  if ((a.length - b.length).abs() >= limit) return limit;
  var previous = List<int>.generate(b.length + 1, (i) => i);
  for (var i = 1; i <= a.length; i++) {
    final current = List<int>.filled(b.length + 1, 0)..[0] = i;
    var rowMin = i;
    for (var j = 1; j <= b.length; j++) {
      final cost = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1;
      current[j] = [
        previous[j] + 1,
        current[j - 1] + 1,
        previous[j - 1] + cost,
      ].reduce((x, y) => x < y ? x : y);
      if (current[j] < rowMin) rowMin = current[j];
    }
    if (rowMin >= limit) return limit;
    previous = current;
  }
  return previous[b.length];
}

String _stripEquals(String value) =>
    value.startsWith('=') ? value.substring(1).trim() : value;

String _formatBindingExpr(String expr) =>
    expr.trim().startsWith('=') ? expr.trim() : '=${expr.trim()}';

// ── the tables ──────────────────────────────────────────────────────────────
//
// Each `read` carries the default the codec has always used for an absent
// key. Those are not always the constructor defaults — a DATE the document
// gives no colour is drawn in the accent, not the constructor's grey — and
// changing them would change how existing faces look.

final Map<ElementKind, ElementSchema> _schemas = {
  ElementKind.time: ElementSchema._(
    ElementKind.time,
    (id) => TimeElement(id: id),
    _time,
  ),
  ElementKind.date: ElementSchema._(
    ElementKind.date,
    (id) => DateElement(id: id),
    _date,
  ),
  ElementKind.text: ElementSchema._(
    ElementKind.text,
    (id) => TextElement(id: id),
    _text,
  ),
  ElementKind.shape: ElementSchema._(
    ElementKind.shape,
    (id) => ShapeElement(id: id),
    _shape,
  ),
  ElementKind.battery: ElementSchema._(
    ElementKind.battery,
    (id) => BatteryElement(id: id),
    _battery,
  ),
  ElementKind.analogHands: ElementSchema._(
    ElementKind.analogHands,
    (id) => AnalogHandsElement(id: id),
    _analog,
  ),
  ElementKind.dotScale: ElementSchema._(
    ElementKind.dotScale,
    (id) => DotScaleElement(id: id),
    _dotScale,
  ),
};

final List<_AnyProp> _base = [
  Prop<ClockElement, double>(
    'x',
    read: (raw) => _double(raw) ?? 0.5,
    get: (e) => e.xRatio,
    set: (e, v) => e.copyBase(xRatio: v),
    write: _same,
    binding: BindingMode.applied,
    fromNumber: _same,
    sample: 0.25,
  ),
  Prop<ClockElement, double>(
    'y',
    read: (raw) => _double(raw) ?? 0.5,
    get: (e) => e.yRatio,
    set: (e, v) => e.copyBase(yRatio: v),
    write: _same,
    binding: BindingMode.applied,
    fromNumber: _same,
    sample: 0.75,
  ),
  Prop<ClockElement, int>(
    'color',
    read: (raw) => parseColorHex(_str(raw)),
    get: (e) => e.color,
    set: (e, v) => e.copyBase(color: v),
    write: colorToHex,
    sample: 0xFF123456,
  ),
  Prop<ClockElement, double>(
    'opacity',
    read: (raw) => _double(raw) ?? 1.0,
    get: (e) => e.opacity,
    set: (e, v) => e.copyBase(opacity: v),
    write: _same,
    binding: BindingMode.applied,
    fromNumber: (v) => v.clamp(0.0, 1.0),
    sample: 0.5,
  ),
  Prop<ClockElement, ElementAlignment>(
    'align',
    read: (raw) => alignFromToken(_str(raw)),
    get: (e) => e.align,
    set: (e, v) => e.copyBase(align: v),
    write: alignToken,
    sample: ElementAlignment.end,
  ),
  // Written only when false, so faces stay byte-identical unless a layer was
  // actually hidden. A bound `visible` is written as its expression, which is
  // what keeps a design whose elements come and go by expression intact.
  Prop<ClockElement, bool>(
    'visible',
    read: (raw) => _bool(raw) ?? true,
    get: (e) => e.visible,
    set: (e, v) => e.copyBase(visible: v),
    write: _same,
    emitIf: (e) => !e.visible,
    binding: BindingMode.applied,
    fromNumber: (v) => v > 0,
    sample: false,
  ),
  Prop<ClockElement, bool>(
    'locked',
    read: (raw) => _bool(raw) ?? false,
    get: (e) => e.locked,
    set: (e, v) => e.copyBase(locked: v),
    write: _same,
    emitIf: (e) => e.locked,
    sample: true,
  ),
  Prop<ClockElement, List<int>>(
    'gradientColors',
    read: _colorList,
    get: (e) => e.gradientColors,
    set: (e, v) => e.copyBase(gradientColors: v),
    write: _hexList,
    emitIf: (e) => e.gradientColors.isNotEmpty,
    sample: const [0xFF111111, 0xFF222222],
  ),
  Prop<ClockElement, double>(
    'gradientAngle',
    read: (raw) => _double(raw) ?? 0.0,
    get: (e) => e.gradientAngle,
    set: (e, v) => e.copyBase(gradientAngle: v),
    write: _same,
    emitIf: (e) => e.gradientAngle != 0,
    sample: 45.0,
  ),
  Prop<ClockElement, ElementAnimation?>(
    'animation',
    read: ElementAnimation.fromJson,
    get: (e) => e.animation,
    set: (e, v) => e.copyBase(animation: v),
    write: (v) => v!.toJson(),
    emitIf: (e) => e.animation != null,
    sample: ElementAnimation(type: ElementAnimationType.fade, durationMs: 1500),
  ),
];

final List<_AnyProp> _time = [
  Prop<TimeElement, String>(
    'format24h',
    read: (raw) => _str(raw) ?? 'HH:mm:ss',
    get: (e) => e.format24h,
    set: (e, v) => e.copyWith(format24h: v),
    write: _same,
    sample: 'H:mm',
  ),
  Prop<TimeElement, String>(
    'format12h',
    read: (raw) => _str(raw) ?? 'hh:mm:ss a',
    get: (e) => e.format12h,
    set: (e, v) => e.copyWith(format12h: v),
    write: _same,
    sample: 'h:mm a',
  ),
  Prop<TimeElement, TimeFormatMode>(
    'formatMode',
    read: (raw) => timeModeFromToken(_str(raw)),
    get: (e) => e.formatMode,
    set: (e, v) => e.copyWith(formatMode: v),
    write: timeModeToken,
    sample: TimeFormatMode.hour12,
  ),
  Prop<TimeElement, bool>(
    'showAmPm',
    read: (raw) => _bool(raw) ?? true,
    get: (e) => e.showAmPm,
    set: (e, v) => e.copyWith(showAmPm: v),
    write: _same,
    sample: false,
  ),
  Prop<TimeElement, bool>(
    'showSeconds',
    read: (raw) => _bool(raw) ?? true,
    get: (e) => e.showSeconds,
    set: (e, v) => e.copyWith(showSeconds: v),
    write: _same,
    sample: false,
  ),
  Prop<TimeElement, int>(
    'fontSizeSp',
    read: (raw) => _int(raw) ?? 54,
    get: (e) => e.fontSizeSp,
    set: (e, v) => e.copyWith(fontSizeSp: v),
    write: _same,
    binding: BindingMode.applied,
    fromNumber: _fontSize,
    sample: 99,
  ),
  _fontFamily<TimeElement>(
    absent: 'MONOSPACE',
    get: (e) => e.fontFamily,
    set: (e, v) => e.copyWith(fontFamily: v),
  ),
  _fontWeight<TimeElement>(
    absent: 'LIGHT',
    get: (e) => e.fontWeight,
    set: (e, v) => e.copyWith(fontWeight: v),
  ),
  Prop<TimeElement, double>(
    'letterSpacing',
    read: (raw) => _double(raw) ?? 0.0,
    get: (e) => e.letterSpacing,
    set: (e, v) => e.copyWith(letterSpacing: v),
    write: _same,
    emitIf: (e) => e.letterSpacing != 0,
    sample: 2.0,
  ),
  Prop<TimeElement, double>(
    'glowRadius',
    read: (raw) => _double(raw) ?? 0.0,
    get: (e) => e.glowRadius,
    set: (e, v) => e.copyWith(glowRadius: v),
    write: _same,
    emitIf: (e) => e.glowRadius > 0,
    sample: 6.0,
  ),
  Prop<TimeElement, List<int>>(
    'digitColors',
    read: _colorList,
    get: (e) => e.digitColors,
    set: (e, v) => e.copyWith(digitColors: v),
    write: _hexList,
    emitIf: (e) => e.digitColors.isNotEmpty,
    sample: const [0xFFAABBCC, 0xFFCCBBAA],
  ),
  Prop<TimeElement, int?>(
    'glyphIndex',
    read: _int,
    get: (e) => e.glyphIndex,
    set: (e, v) => e.copyWith(glyphIndex: v),
    write: _same,
    emitIf: (e) => e.glyphIndex != null,
    sample: 1,
  ),
  Prop<TimeElement, double>(
    'cellWidthRatio',
    read: (raw) => _double(raw) ?? 0.0,
    get: (e) => e.cellWidthRatio,
    set: (e, v) => e.copyWith(cellWidthRatio: v),
    write: _same,
    emitIf: (e) => e.declaresCell,
    binding: BindingMode.applied,
    fromNumber: _same,
    sample: 0.25,
  ),
  Prop<TimeElement, double>(
    'cellHeightRatio',
    read: (raw) => _double(raw) ?? 0.0,
    get: (e) => e.cellHeightRatio,
    set: (e, v) => e.copyWith(cellHeightRatio: v),
    write: _same,
    emitIf: (e) => e.declaresCell,
    binding: BindingMode.applied,
    fromNumber: _same,
    sample: 0.5,
  ),
  Prop<TimeElement, double>(
    'cellOverrun',
    read: (raw) => _double(raw) ?? TimeElement.defaultCellOverrun,
    get: (e) => e.cellOverrun,
    set: (e, v) => e.copyWith(cellOverrun: v),
    write: _same,
    emitIf: (e) => e.declaresCell,
    sample: 1.1,
  ),
  Prop<TimeElement, double>(
    'cellFill',
    read: (raw) => _double(raw) ?? TimeElement.defaultCellFill,
    get: (e) => e.cellFill,
    set: (e, v) => e.copyWith(cellFill: v),
    write: _same,
    emitIf: (e) => e.declaresCell,
    sample: 0.8,
  ),
  Prop<TimeElement, TimeTransition>(
    'transition',
    read: (raw) => transitionFromToken(_str(raw)),
    get: (e) => e.transition,
    set: (e, v) => e.copyWith(transition: v),
    write: transitionToken,
    emitIf: (e) => e.transition != TimeTransition.none,
    sample: TimeTransition.drop,
  ),
  Prop<TimeElement, int>(
    'transitionMs',
    read: (raw) => _int(raw) ?? TimeElement.defaultTransitionMs,
    get: (e) => e.transitionMs,
    set: (e, v) => e.copyWith(transitionMs: v),
    write: _same,
    emitIf: (e) => e.transition != TimeTransition.none,
    sample: 500,
  ),
  Prop<TimeElement, double>(
    'scaleX',
    read: (raw) => _double(raw) ?? 1.0,
    get: (e) => e.scaleX,
    set: (e, v) => e.copyWith(scaleX: v),
    write: _same,
    emitIf: (e) => e.scaleX != 1.0,
    binding: BindingMode.applied,
    fromNumber: (v) => v.clamp(0.1, 4.0),
    sample: 0.8,
  ),
];

final List<_AnyProp> _date = [
  Prop<DateElement, String>(
    'dateFormat',
    read: (raw) => _str(raw) ?? 'EEEE, MMMM d, yyyy',
    get: (e) => e.dateFormat,
    set: (e, v) => e.copyWith(dateFormat: v),
    write: _same,
    sample: 'd MMM',
  ),
  Prop<DateElement, int>(
    'fontSizeSp',
    read: (raw) => _int(raw) ?? 16,
    get: (e) => e.fontSizeSp,
    set: (e, v) => e.copyWith(fontSizeSp: v),
    write: _same,
    binding: BindingMode.applied,
    fromNumber: _fontSize,
    sample: 22,
  ),
  _fontFamily<DateElement>(
    get: (e) => e.fontFamily,
    set: (e, v) => e.copyWith(fontFamily: v),
  ),
  _fontWeight<DateElement>(
    absent: 'MEDIUM',
    get: (e) => e.fontWeight,
    set: (e, v) => e.copyWith(fontWeight: v),
  ),
];

final List<_AnyProp> _text = [
  Prop<TextElement, String>(
    'text',
    read: (raw) => _str(raw) ?? '',
    get: (e) => e.text,
    set: (e, v) => e.copyWith(text: v),
    write: _same,
    sample: 'Hello',
  ),
  Prop<TextElement, int>(
    'fontSizeSp',
    read: (raw) => _int(raw) ?? 14,
    get: (e) => e.fontSizeSp,
    set: (e, v) => e.copyWith(fontSizeSp: v),
    write: _same,
    binding: BindingMode.applied,
    fromNumber: _fontSize,
    sample: 30,
  ),
  _fontFamily<TextElement>(
    get: (e) => e.fontFamily,
    set: (e, v) => e.copyWith(fontFamily: v),
  ),
  _fontWeight<TextElement>(
    get: (e) => e.fontWeight,
    set: (e, v) => e.copyWith(fontWeight: v),
  ),
  Prop<TextElement, double>(
    'letterSpacing',
    read: (raw) => _double(raw) ?? 0.0,
    get: (e) => e.letterSpacing,
    set: (e, v) => e.copyWith(letterSpacing: v),
    write: _same,
    emitIf: (e) => e.letterSpacing != 0,
    sample: 2.5,
  ),
  Prop<TextElement, double>(
    'glowRadius',
    read: (raw) => _double(raw) ?? 0.0,
    get: (e) => e.glowRadius,
    set: (e, v) => e.copyWith(glowRadius: v),
    write: _same,
    emitIf: (e) => e.glowRadius > 0,
    sample: 3.0,
  ),
];

final List<_AnyProp> _shape = [
  Prop<ShapeElement, ShapeType>(
    'shapeType',
    read: (raw) => shapeFromToken(_str(raw)),
    get: (e) => e.shapeType,
    set: (e, v) => e.copyWith(shapeType: v),
    write: shapeToken,
    sample: ShapeType.polygon,
  ),
  Prop<ShapeElement, double>(
    'strokeWidthDp',
    aliases: const ['strokeWidth'],
    read: (raw) => _double(raw) ?? 2.0,
    get: (e) => e.strokeWidthDp,
    set: (e, v) => e.copyWith(strokeWidthDp: v),
    write: _same,
    binding: BindingMode.applied,
    fromNumber: _same,
    sample: 5.0,
  ),
  Prop<ShapeElement, double>(
    'radiusRatio',
    read: (raw) => _double(raw) ?? 0.35,
    get: (e) => e.radiusRatio,
    set: (e, v) => e.copyWith(radiusRatio: v),
    write: _same,
    binding: BindingMode.applied,
    fromNumber: _same,
    sample: 0.2,
  ),
  Prop<ShapeElement, double>(
    'widthRatio',
    read: (raw) => _double(raw) ?? 0.8,
    get: (e) => e.widthRatio,
    set: (e, v) => e.copyWith(widthRatio: v),
    write: _same,
    binding: BindingMode.applied,
    fromNumber: _same,
    sample: 0.3,
  ),
  Prop<ShapeElement, double>(
    'heightRatio',
    read: (raw) => _double(raw) ?? 0.2,
    get: (e) => e.heightRatio,
    set: (e, v) => e.copyWith(heightRatio: v),
    write: _same,
    binding: BindingMode.applied,
    fromNumber: _same,
    sample: 0.4,
  ),
  Prop<ShapeElement, double>(
    'cornerRadiusRatio',
    read: (raw) => _double(raw) ?? ShapeElement.defaultCornerRadiusRatio,
    get: (e) => e.cornerRadiusRatio,
    set: (e, v) => e.copyWith(cornerRadiusRatio: v),
    write: _same,
    // Kept whatever the shape type, so switching to a circle and back in the
    // editor does not quietly lose it.
    emitIf: (e) => e.cornerRadiusRatio != ShapeElement.defaultCornerRadiusRatio,
    binding: BindingMode.applied,
    fromNumber: _same,
    sample: 0.0,
  ),
  Prop<ShapeElement, double>(
    'rotation',
    read: (raw) => _double(raw) ?? 0.0,
    get: (e) => e.rotation,
    set: (e, v) => e.copyWith(rotation: v),
    write: _same,
    emitIf: (e) => e.rotation != 0.0,
    binding: BindingMode.applied,
    fromNumber: _same,
    sample: 15.0,
  ),
  Prop<ShapeElement, double>(
    'scaleX',
    read: (raw) => _double(raw) ?? 1.0,
    get: (e) => e.scaleX,
    set: (e, v) => e.copyWith(scaleX: v),
    write: _same,
    emitIf: (e) => e.scaleX != 1.0,
    binding: BindingMode.applied,
    fromNumber: _same,
    sample: 1.5,
  ),
  Prop<ShapeElement, double>(
    'scaleY',
    read: (raw) => _double(raw) ?? 1.0,
    get: (e) => e.scaleY,
    set: (e, v) => e.copyWith(scaleY: v),
    write: _same,
    emitIf: (e) => e.scaleY != 1.0,
    binding: BindingMode.applied,
    fromNumber: _same,
    sample: 0.5,
  ),
  Prop<ShapeElement, int?>(
    'fill',
    read: _optionalColor,
    get: (e) => e.fill,
    set: (e, v) => e.copyWith(fill: v),
    write: (v) => colorToHex(v!),
    emitIf: (e) => e.fill != null,
    binding: BindingMode.retained,
    sample: 0xFF101010,
  ),
  Prop<ShapeElement, int?>(
    'stroke',
    aliases: const ['strokeColor'],
    read: _optionalColor,
    get: (e) => e.stroke,
    set: (e, v) => e.copyWith(stroke: v),
    write: (v) => colorToHex(v!),
    emitIf: (e) => e.stroke != null,
    binding: BindingMode.retained,
    sample: 0xFFABCDEF,
  ),
  // A polygon is either its explicit points or a regular figure of
  // `polygonSides`; only the one in use is written.
  Prop<ShapeElement, List<(double, double)>>(
    'points',
    read: _pointsList,
    get: (e) => e.points,
    set: (e, v) => e.copyWith(points: v),
    write: (v) => [
      for (final p in v) [p.$1, p.$2],
    ],
    emitIf: (e) => e.shapeType == ShapeType.polygon && e.points.isNotEmpty,
    sample: const [(0.0, 0.0), (1.0, 0.0), (0.5, 1.0)],
  ),
  Prop<ShapeElement, int>(
    'polygonSides',
    aliases: const ['sides'],
    read: (raw) => _int(raw) ?? 6,
    get: (e) => e.polygonSides,
    set: (e, v) => e.copyWith(polygonSides: v),
    write: _same,
    emitIf: (e) => e.shapeType == ShapeType.polygon && e.points.isEmpty,
    sample: 5,
  ),
  // Path data (see path_data.dart) in the shape's own 0–1 box. The outline of
  // a PATH shape; kept, though not drawn, if the type is switched away.
  Prop<ShapeElement, String>(
    'path',
    read: (raw) => _str(raw) ?? '',
    get: (e) => e.pathData,
    set: (e, v) => e.copyWith(pathData: v),
    write: _same,
    emitIf: (e) => e.pathData.isNotEmpty,
    sample: 'M0 0 L1 0 L0.5 1 Z',
  ),
  Prop<ShapeElement, ShapeFillRule>(
    'fillRule',
    read: (raw) => fillRuleFromToken(_str(raw)),
    get: (e) => e.fillRule,
    set: (e, v) => e.copyWith(fillRule: v),
    write: fillRuleToken,
    emitIf: (e) => e.fillRule != ShapeFillRule.nonZero,
    sample: ShapeFillRule.evenOdd,
  ),
  // Regions in the same box as the outline, for every shape type: only what
  // lies inside `clipPath` is drawn, and nothing inside `cutPath` is. A cut is
  // a real gap — the background shows through it, whatever the background is.
  Prop<ShapeElement, String>(
    'clipPath',
    read: (raw) => _str(raw) ?? '',
    get: (e) => e.clipPath,
    set: (e, v) => e.copyWith(clipPath: v),
    write: _same,
    emitIf: (e) => e.clipPath.isNotEmpty,
    sample: 'M0 0 H1 V1 H0 Z',
  ),
  Prop<ShapeElement, String>(
    'cutPath',
    read: (raw) => _str(raw) ?? '',
    get: (e) => e.cutPath,
    set: (e, v) => e.copyWith(cutPath: v),
    write: _same,
    emitIf: (e) => e.cutPath.isNotEmpty,
    sample: 'M0.4 0 H0.6 V1 H0.4 Z',
  ),
  // A pie slice of a circle, or an arc of a ring, clockwise from twelve.
  Prop<ShapeElement, double>(
    'sweepAngle',
    aliases: const ['sweep'],
    read: (raw) => (_double(raw) ?? 360.0).clamp(0.0, 360.0),
    get: (e) => e.sweepAngle,
    set: (e, v) => e.copyWith(sweepAngle: v),
    write: _same,
    emitIf: (e) => e.sweepAngle < 360.0,
    binding: BindingMode.applied,
    fromNumber: (v) => v.clamp(0.0, 360.0),
    sample: 90.0,
  ),
  Prop<ShapeElement, ShapeBlendMode>(
    'blendMode',
    read: (raw) => blendModeFromToken(_str(raw)),
    get: (e) => e.blendMode,
    set: (e, v) => e.copyWith(blendMode: v),
    write: blendModeToken,
    emitIf: (e) => e.blendMode != ShapeBlendMode.normal,
    sample: ShapeBlendMode.difference,
  ),
];

final List<_AnyProp> _battery = [
  Prop<BatteryElement, bool>(
    'showPercentage',
    read: (raw) => _bool(raw) ?? true,
    get: (e) => e.showPercentage,
    set: (e, v) => e.copyWith(showPercentage: v),
    write: _same,
    sample: false,
  ),
  Prop<BatteryElement, bool>(
    'showIcon',
    read: (raw) => _bool(raw) ?? true,
    get: (e) => e.showIcon,
    set: (e, v) => e.copyWith(showIcon: v),
    write: _same,
    sample: false,
  ),
  Prop<BatteryElement, int>(
    'fontSizeSp',
    read: (raw) => _int(raw) ?? 14,
    get: (e) => e.fontSizeSp,
    set: (e, v) => e.copyWith(fontSizeSp: v),
    write: _same,
    sample: 9,
  ),
  _fontFamily<BatteryElement>(
    get: (e) => e.fontFamily,
    set: (e, v) => e.copyWith(fontFamily: v),
  ),
  _fontWeight<BatteryElement>(
    absent: 'MEDIUM',
    get: (e) => e.fontWeight,
    set: (e, v) => e.copyWith(fontWeight: v),
  ),
];

final List<_AnyProp> _analog = [
  Prop<AnalogHandsElement, int>(
    'hourHandColor',
    read: (raw) => parseColorHex(_str(raw), fallback: 0xFFF0F2F5),
    get: (e) => e.hourHandColor,
    set: (e, v) => e.copyWith(hourHandColor: v),
    write: colorToHex,
    sample: 0xFF010101,
  ),
  Prop<AnalogHandsElement, int>(
    'minuteHandColor',
    read: (raw) => parseColorHex(_str(raw)),
    get: (e) => e.minuteHandColor,
    set: (e, v) => e.copyWith(minuteHandColor: v),
    write: colorToHex,
    sample: 0xFF020202,
  ),
  Prop<AnalogHandsElement, int>(
    'secondHandColor',
    read: (raw) => parseColorHex(_str(raw), fallback: 0xFFFFC107),
    get: (e) => e.secondHandColor,
    set: (e, v) => e.copyWith(secondHandColor: v),
    write: colorToHex,
    sample: 0xFF030303,
  ),
  Prop<AnalogHandsElement, bool>(
    'showSeconds',
    read: (raw) => _bool(raw) ?? true,
    get: (e) => e.showSeconds,
    set: (e, v) => e.copyWith(showSeconds: v),
    write: _same,
    sample: false,
  ),
  Prop<AnalogHandsElement, bool>(
    'showTicks',
    read: (raw) => _bool(raw) ?? true,
    get: (e) => e.showTicks,
    set: (e, v) => e.copyWith(showTicks: v),
    write: _same,
    sample: false,
  ),
  Prop<AnalogHandsElement, double>(
    'strokeWidthDp',
    aliases: const ['strokeWidth'],
    read: (raw) => _double(raw) ?? 3.0,
    get: (e) => e.strokeWidthDp,
    set: (e, v) => e.copyWith(strokeWidthDp: v),
    write: _same,
    sample: 4.0,
  ),
  Prop<AnalogHandsElement, double>(
    'radiusRatio',
    read: (raw) => _double(raw) ?? 0.38,
    get: (e) => e.radiusRatio,
    set: (e, v) => e.copyWith(radiusRatio: v),
    write: _same,
    sample: 0.3,
  ),
];

final List<_AnyProp> _dotScale = [
  Prop<DotScaleElement, int>(
    'dotCount',
    read: (raw) => _int(raw) ?? 19,
    get: (e) => e.dotCount,
    set: (e, v) => e.copyWith(dotCount: v),
    write: _same,
    sample: 7,
  ),
  Prop<DotScaleElement, double>(
    'dotSpacing',
    read: (raw) => _double(raw) ?? 0.05,
    get: (e) => e.dotSpacing,
    set: (e, v) => e.copyWith(dotSpacing: v),
    write: _same,
    sample: 0.1,
  ),
  Prop<DotScaleElement, double>(
    'dotRadius',
    read: (raw) => _double(raw) ?? 0.006,
    get: (e) => e.dotRadius,
    set: (e, v) => e.copyWith(dotRadius: v),
    write: _same,
    sample: 0.01,
  ),
  Prop<DotScaleElement, DotScaleOrientation>(
    'orientation',
    read: (raw) => orientationFromToken(_str(raw)),
    get: (e) => e.orientation,
    set: (e, v) => e.copyWith(orientation: v),
    write: orientationToken,
    sample: DotScaleOrientation.horizontal,
  ),
  Prop<DotScaleElement, int>(
    'activeColor',
    read: (raw) => parseColorHex(_str(raw), fallback: 0xFFF4A9A0),
    get: (e) => e.activeColor,
    set: (e, v) => e.copyWith(activeColor: v),
    write: colorToHex,
    sample: 0xFF0000FF,
  ),
  Prop<DotScaleElement, int>(
    'activeDotIndex',
    read: (raw) => _int(raw) ?? 0,
    get: (e) => e.activeDotIndex,
    set: (e, v) => e.copyWith(activeDotIndex: v),
    write: _same,
    binding: BindingMode.applied,
    fromNumber: (v) => v.round(),
    sample: 3,
  ),
];

// ── shared property builders ────────────────────────────────────────────────

/// [absent] is the token assumed when the document names no family; an
/// unrecognised token falls back to sans-serif either way.
Prop<E, ClockFontFamily> _fontFamily<E extends ClockElement>({
  String? absent,
  required ClockFontFamily Function(E) get,
  required E Function(E, ClockFontFamily) set,
}) => Prop<E, ClockFontFamily>(
  'fontFamily',
  read: (raw) => familyFromToken(_str(raw) ?? absent),
  get: get,
  set: set,
  write: familyToken,
  sample: ClockFontFamily.serif,
);

Prop<E, ClockFontWeight> _fontWeight<E extends ClockElement>({
  String? absent,
  required ClockFontWeight Function(E) get,
  required E Function(E, ClockFontWeight) set,
}) => Prop<E, ClockFontWeight>(
  'fontWeight',
  read: (raw) => weightFromToken(_str(raw) ?? absent),
  get: get,
  set: set,
  write: weightToken,
  sample: ClockFontWeight.black,
);

// ── primitive coercion ──────────────────────────────────────────────────────
// The same lenient rules the codec applies everywhere else: a value of the
// wrong type reads as absent, so it takes the default rather than failing the
// face.

T _same<T>(T value) => value;

/// A bound type size, in whole sp. Bound so type can be sized against a shape
/// that is itself sized against the canvas: `0.066 * var.card /
/// canvas.textScale` is always 6.6% of the card, whatever the face-size
/// setting.
int _fontSize(double value) => value.round().clamp(1, 2000);

String? _str(Object? v) => v is String ? v : null;

int? _int(Object? v) => switch (v) {
  int() => v,
  double() => v.round(),
  String() => int.tryParse(v),
  _ => null,
};

double? _double(Object? v) => switch (v) {
  double() => v,
  int() => v.toDouble(),
  String() => double.tryParse(v),
  _ => null,
};

bool? _bool(Object? v) => switch (v) {
  bool() => v,
  String() => switch (v.toLowerCase()) {
    'true' => true,
    'false' => false,
    _ => null,
  },
  _ => null,
};

List<int> _colorList(Object? raw) {
  if (raw is! List) return const [];
  return [
    for (final item in raw)
      if (item is String) parseColorHex(item),
  ];
}

List<String> _hexList(List<int> colors) => colors.map(colorToHex).toList();

/// A colour that may be absent. An `=expression` reads as absent: it is kept
/// as a binding, and never becomes a colour.
int? _optionalColor(Object? raw) {
  if (raw == null) return null;
  if (raw is String && raw.trim().startsWith('=')) return null;
  return parseColorHex(_str(raw));
}

List<(double, double)> _pointsList(Object? raw) {
  if (raw is! List) return const [];
  final list = <(double, double)>[];
  for (final item in raw) {
    if (item is List && item.length >= 2) {
      final px = _double(item[0]);
      final py = _double(item[1]);
      if (px != null && py != null && !px.isNaN && !py.isNaN) {
        list.add((px, py));
      }
    }
  }
  return list;
}
