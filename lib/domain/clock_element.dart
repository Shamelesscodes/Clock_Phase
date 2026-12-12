import 'dart:ui' show Color;

import 'element_animation.dart';
import 'element_schema.dart';

export 'element_animation.dart';

/// Horizontal anchoring of an element around its normalized (x, y) origin.
enum ElementAlignment { start, center, end }

/// Font families available to clock elements.
///
/// The first four names are the schema v1 set and round-trip with the original
/// Kotlin app. The rest are additive: an older reader falls back to sans-serif
/// rather than failing, which is why unknown tokens resolve instead of throw.
enum ClockFontFamily {
  defaultFamily,
  monospace,
  serif,
  sansSerif,
  rounded,
  geometric,
  soft,
  condensed,
  sturdy,
}

enum ClockFontWeight { thin, light, normal, medium, bold, black }

/// Which clock convention a time element renders in.
enum TimeFormatMode {
  /// Follow the app-wide 12/24-hour preference.
  system,
  hour12,
  hour24,
}

/// What a time element does when the text it shows changes.
///
/// A transition is not an [ElementAnimation]: it does not loop, and it costs
/// nothing between changes. The host pumps frames only for the few hundred
/// milliseconds after the time actually moves, so a face that uses one still
/// repaints once a minute the rest of the time.
enum TimeTransition {
  /// Swap instantly. The default, and what every face did before this existed.
  none,

  /// The new text falls in from above while the old one keeps falling out the
  /// bottom, as one strip, with a small overshoot on landing. Runs inside the
  /// element's cell, or its own line box when it has none.
  drop,

  /// The old text fades out as the new one fades in.
  fade,

  /// A split-flap card turning over: the old top half folds down onto the
  /// middle of the figures, then the new bottom half folds down from it.
  flip,
}

enum ShapeType { circle, ring, rectangle, line, polygon, path }

/// How overlapping outlines of one shape combine.
///
/// With [nonZero] an outline drawn inside another the other way round is a
/// hole, and one drawn the same way round is not; with [evenOdd] every second
/// overlap is a hole whichever way it was drawn.
enum ShapeFillRule { nonZero, evenOdd }

/// How a shape's colour combines with what is already drawn beneath it.
///
/// [difference] subtracts one from the other channel by channel, so a shape
/// filled with the sum of a face's two colours swaps them wherever it lies —
/// type and ground alike, even halfway across a glyph.
enum ShapeBlendMode { normal, multiply, screen, difference }

enum DotScaleOrientation { horizontal, vertical }

/// Element kind discriminator, matching the `"type"` field in `design.json`.
enum ElementKind { time, date, text, shape, battery, analogHands, dotScale }

// ── enum <-> schema token mapping ───────────────────────────────────────────
// Schema tokens are SCREAMING_SNAKE strings. Kept in one place so the parser
// and serializer can never drift apart.

const _alignTokens = {
  ElementAlignment.start: 'START',
  ElementAlignment.center: 'CENTER',
  ElementAlignment.end: 'END',
};

const _orientationTokens = {
  DotScaleOrientation.horizontal: 'HORIZONTAL',
  DotScaleOrientation.vertical: 'VERTICAL',
};

const _familyTokens = {
  ClockFontFamily.defaultFamily: 'DEFAULT',
  ClockFontFamily.monospace: 'MONOSPACE',
  ClockFontFamily.serif: 'SERIF',
  ClockFontFamily.sansSerif: 'SANS_SERIF',
  ClockFontFamily.rounded: 'ROUNDED',
  ClockFontFamily.geometric: 'GEOMETRIC',
  ClockFontFamily.soft: 'SOFT',
  ClockFontFamily.condensed: 'CONDENSED',
  ClockFontFamily.sturdy: 'STURDY',
};

/// Human labels for the family picker.
const familyLabels = {
  ClockFontFamily.monospace: 'Mono',
  ClockFontFamily.sansSerif: 'Sans',
  ClockFontFamily.rounded: 'Rounded',
  ClockFontFamily.soft: 'Soft',
  ClockFontFamily.geometric: 'Geometric',
  ClockFontFamily.condensed: 'Condensed',
  ClockFontFamily.sturdy: 'Sturdy',
  ClockFontFamily.serif: 'Serif',
  ClockFontFamily.defaultFamily: 'System',
};

const _weightTokens = {
  ClockFontWeight.thin: 'THIN',
  ClockFontWeight.light: 'LIGHT',
  ClockFontWeight.normal: 'NORMAL',
  ClockFontWeight.medium: 'MEDIUM',
  ClockFontWeight.bold: 'BOLD',
  ClockFontWeight.black: 'BLACK',
};

const _timeModeTokens = {
  TimeFormatMode.system: 'SYSTEM',
  TimeFormatMode.hour12: 'HOUR_12',
  TimeFormatMode.hour24: 'HOUR_24',
};

const _transitionTokens = {
  TimeTransition.none: 'NONE',
  TimeTransition.drop: 'DROP',
  TimeTransition.fade: 'FADE',
  TimeTransition.flip: 'FLIP',
};

const _shapeTokens = {
  ShapeType.circle: 'CIRCLE',
  ShapeType.ring: 'RING',
  ShapeType.rectangle: 'RECTANGLE',
  ShapeType.line: 'LINE',
  ShapeType.polygon: 'POLYGON',
  ShapeType.path: 'PATH',
};

const _fillRuleTokens = {
  ShapeFillRule.nonZero: 'NON_ZERO',
  ShapeFillRule.evenOdd: 'EVEN_ODD',
};

String fillRuleToken(ShapeFillRule v) => _fillRuleTokens[v]!;
ShapeFillRule fillRuleFromToken(String? s) =>
    _fromToken(_fillRuleTokens, s, ShapeFillRule.nonZero);

const _blendModeTokens = {
  ShapeBlendMode.normal: 'NORMAL',
  ShapeBlendMode.multiply: 'MULTIPLY',
  ShapeBlendMode.screen: 'SCREEN',
  ShapeBlendMode.difference: 'DIFFERENCE',
};

String blendModeToken(ShapeBlendMode v) => _blendModeTokens[v]!;
ShapeBlendMode blendModeFromToken(String? s) =>
    _fromToken(_blendModeTokens, s, ShapeBlendMode.normal);

const _kindTokens = {
  ElementKind.time: 'TIME',
  ElementKind.date: 'DATE',
  ElementKind.text: 'TEXT',
  ElementKind.shape: 'SHAPE',
  ElementKind.battery: 'BATTERY',
  ElementKind.analogHands: 'ANALOG_HANDS',
  ElementKind.dotScale: 'DOT_SCALE',
};

String alignToken(ElementAlignment v) => _alignTokens[v]!;
String familyToken(ClockFontFamily v) => _familyTokens[v]!;
String weightToken(ClockFontWeight v) => _weightTokens[v]!;
String shapeToken(ShapeType v) => _shapeTokens[v]!;
String kindToken(ElementKind v) => _kindTokens[v]!;
String timeModeToken(TimeFormatMode v) => _timeModeTokens[v]!;
String orientationToken(DotScaleOrientation v) => _orientationTokens[v]!;
String transitionToken(TimeTransition v) => _transitionTokens[v]!;

/// Resolves a schema token back to its enum, falling back rather than throwing
/// so a face authored by a newer version still loads with sane defaults.
T _fromToken<T>(Map<T, String> tokens, String? raw, T fallback) {
  if (raw == null) return fallback;
  final needle = raw.trim().toUpperCase();
  for (final entry in tokens.entries) {
    if (entry.value == needle) return entry.key;
  }
  return fallback;
}

ElementAlignment alignFromToken(String? s) =>
    _fromToken(_alignTokens, s, ElementAlignment.center);
DotScaleOrientation orientationFromToken(String? s) =>
    _fromToken(_orientationTokens, s, DotScaleOrientation.vertical);
ClockFontFamily familyFromToken(String? s) =>
    _fromToken(_familyTokens, s, ClockFontFamily.sansSerif);
ClockFontWeight weightFromToken(String? s) =>
    _fromToken(_weightTokens, s, ClockFontWeight.normal);
ShapeType shapeFromToken(String? s) =>
    _fromToken(_shapeTokens, s, ShapeType.ring);
TimeFormatMode timeModeFromToken(String? s) =>
    _fromToken(_timeModeTokens, s, TimeFormatMode.system);
TimeTransition transitionFromToken(String? s) =>
    _fromToken(_transitionTokens, s, TimeTransition.none);
ElementKind? kindFromToken(String? s) {
  if (s == null) return null;
  final needle = s.trim().toUpperCase();
  for (final entry in _kindTokens.entries) {
    if (entry.value == needle) return entry.key;
  }
  return null;
}

const int kDefaultAccent = 0xFF4EECD5;

/// A single declarative item on a clock face.
///
/// Positions are normalized to `[0, 1]` against the canvas so a face renders
/// identically on a watch-sized preview card and a full landscape display.
///
/// Elements are immutable; the editor produces new instances via [copyBase]
/// and the per-subtype `copyWith`.
sealed class ClockElement {
  const ClockElement({
    required this.id,
    this.xRatio = 0.5,
    this.yRatio = 0.5,
    this.color = kDefaultAccent,
    this.opacity = 1.0,
    this.align = ElementAlignment.center,
    this.visible = true,
    this.locked = false,
    this.gradientColors = const [],
    this.gradientAngle = 0.0,
    this.animation,
    this.propertyBindings = const {},
  });

  final String id;
  final double xRatio;
  final double yRatio;

  /// Optional looping motion. Null — the default for every element — means the
  /// element is drawn exactly once per clock tick, as it always was.
  ///
  /// A face containing even one animated visible element makes the whole
  /// element layer repaint every frame, so this is by far the most expensive
  /// property here. See [ElementAnimation].
  final ElementAnimation? animation;

  /// Optional gradient fill. When two or more colors are present the element
  /// paints with a shader across its own bounds instead of the flat [color],
  /// which is what lets a single time readout fade between hues.
  ///
  /// Empty means flat fill — so this stays free for the faces that don't use it.
  final List<int> gradientColors;

  /// Gradient direction in degrees clockwise from left-to-right.
  final double gradientAngle;

  /// Packed ARGB. Stored as an int rather than [Color] to keep the domain
  /// layer free of rendering concerns and trivially serializable.
  final int color;
  final double opacity;
  final ElementAlignment align;

  /// Map of property names (e.g. 'x', 'rotation', 'widthRatio') to expression strings.
  final Map<String, String> propertyBindings;

  /// Layer visibility toggle. Schema-optional; absent means visible.
  final bool visible;

  /// Locked elements ignore canvas drag gestures in the editor.
  final bool locked;

  ElementKind get kind;

  /// Human label shown in the editor's layer list.
  String get displayName;

  /// The element's own tint, with [opacity] folded into the alpha channel.
  Color get resolvedColor => Color(color).withValues(alpha: _clamp01(opacity));

  bool get hasGradient => gradientColors.length >= 2;

  /// Gradient stops with [opacity] folded in, ready to hand to a shader.
  List<Color> get resolvedGradient => [
    for (final c in gradientColors)
      Color(c).withValues(alpha: _clamp01(opacity)),
  ];

  /// Rebuilds this element with new base properties, preserving its subtype
  /// and every subtype-specific field. This is what canvas drags and the
  /// shared inspector controls go through.
  ClockElement copyBase({
    String? id,
    double? xRatio,
    double? yRatio,
    int? color,
    double? opacity,
    ElementAlignment? align,
    bool? visible,
    bool? locked,
    List<int>? gradientColors,
    double? gradientAngle,
    ElementAnimation? animation,
    Map<String, String>? propertyBindings,
    // `animation` is nullable, so passing null cannot mean "remove it".
    // This flag is how the caller says so explicitly.
    bool clearAnimation = false,
  });

  /// The element as a document. Written from [ElementSchema], so the keys, the
  /// order and the rules for when each is present are declared once, next to
  /// how the same keys are read back.
  Map<String, Object?> toJson() => ElementSchema.of(kind).encode(this);
}

double _clamp01(double v) => v.clamp(0.0, 1.0);

/// Live digital time readout.
final class TimeElement extends ClockElement {
  const TimeElement({
    super.id = 'element_time',
    super.xRatio = 0.5,
    super.yRatio = 0.45,
    super.color = kDefaultAccent,
    super.opacity,
    super.align,
    super.visible,
    super.locked,
    super.gradientColors,
    super.gradientAngle,
    super.animation,
    super.propertyBindings,
    this.format24h = 'HH:mm:ss',
    this.format12h = 'hh:mm:ss a',
    this.formatMode = TimeFormatMode.system,
    this.showAmPm = true,
    this.showSeconds = true,
    this.fontSizeSp = 54,
    this.fontFamily = ClockFontFamily.monospace,
    this.fontWeight = ClockFontWeight.light,
    this.glowRadius = 0.0,
    this.digitColors = const [],
    this.letterSpacing = 0.0,
    this.glyphIndex,
    this.cellWidthRatio = 0.0,
    this.cellHeightRatio = 0.0,
    this.cellOverrun = defaultCellOverrun,
    this.cellFill = defaultCellFill,
    this.transition = TimeTransition.none,
    this.transitionMs = defaultTransitionMs,
    this.scaleX = 1.0,
  });

  final String format24h;
  final String format12h;

  /// Shows only this character of the formatted time, or everything when null.
  ///
  /// `HH` with index 0 is the tens of the hour, and so on. This is what lets a
  /// face give every digit its own place — and its own transition, so a
  /// change from 39 to 40 moves both minute digits while 41 moves one. An
  /// index past the end of the text shows nothing rather than failing.
  final int? glyphIndex;

  /// The cell the text is drawn in, as fractions of the canvas, centred on the
  /// element's origin. Zero in either dimension means no cell.
  ///
  /// With a cell the element stops being sized by [fontSizeSp]: the renderer
  /// fits the type to the cell instead, centres the figure's ink in it, and
  /// clips anything that reaches past its edges. Bindable, so a cell can move
  /// between a row and a grid as the canvas turns.
  final double cellWidthRatio;
  final double cellHeightRatio;

  /// How wide the type is drawn relative to its cell: the advance of an `8`,
  /// divided by the cell width. Above 1, round figures run past both edges
  /// and are cut flat by the clip; a narrow `1` still clears them.
  ///
  /// Measured on the advance, not the ink, because advance is what a text
  /// layout reports. A figure's ink is roughly 85–90% of its advance, so the
  /// default of 1.39 puts the ink of an `8` at about 1.2 cell-widths.
  final double cellOverrun;

  /// Ceiling on the figure height as a fraction of the cell height. Whichever
  /// of this and [cellOverrun] asks for smaller type wins, so a squat cell
  /// never also crops its digits top and bottom.
  final double cellFill;

  final TimeTransition transition;

  /// How long one [transition] takes, before [transitionDurationMs] clamps it.
  final int transitionMs;

  /// Horizontal scale of the figures about the element's origin: below 1
  /// they are drawn narrower. A cell is narrowed with them, so a cell meant to
  /// clip at a given width is declared that width divided by this.
  final double scaleX;

  static const double defaultCellOverrun = 1.39;
  static const double defaultCellFill = 0.9;
  static const int defaultTransitionMs = 640;
  static const int minTransitionMs = 120;
  static const int maxTransitionMs = 2000;

  bool get hasCell => cellWidthRatio > 0 && cellHeightRatio > 0;

  /// Whether the cell is declared at all, bound or literal — the question the
  /// serializer asks, since a bound cell is zero until it is evaluated.
  bool get declaresCell =>
      hasCell ||
      propertyBindings.containsKey('cellWidthRatio') ||
      propertyBindings.containsKey('cellHeightRatio');

  /// Clamped at the point of use rather than in the constructor, which is
  /// const. A 1 ms transition is a flicker and a ten-second one a stall.
  int get transitionDurationMs =>
      transitionMs.clamp(minTransitionMs, maxTransitionMs);

  /// Applies [glyphIndex] to an already-formatted time.
  String selectGlyph(String formatted) {
    final index = glyphIndex;
    if (index == null) return formatted;
    if (index < 0 || index >= formatted.length) return '';
    return formatted[index];
  }

  /// Whether this element follows the app-wide 12/24-hour preference or
  /// overrides it.
  ///
  /// Previously the element carried both patterns and the global setting chose
  /// between them, which meant a face could never *specify* its own
  /// convention — a 12-hour face would silently render as 24-hour. This makes
  /// the choice explicit and per-element, with [TimeFormatMode.system] keeping
  /// the old behaviour as the default.
  final TimeFormatMode formatMode;

  /// Whether a 12-hour readout appends AM/PM. Ignored in 24-hour mode.
  final bool showAmPm;

  final bool showSeconds;

  /// Resolves the pattern to render, given the app-wide preference.
  ///
  /// Built entirely from the mode and toggles rather than trusting the stored
  /// pattern strings, so the inspector's switches always take effect even on
  /// faces authored before those switches existed.
  String resolvePattern({required bool systemIs24Hour}) {
    final use24 = switch (formatMode) {
      TimeFormatMode.system => systemIs24Hour,
      TimeFormatMode.hour24 => true,
      TimeFormatMode.hour12 => false,
    };

    final stored = use24 ? format24h : format12h;

    // A pattern the author wrote by hand is passed through untouched. Faces
    // like the flip clock render a single field per element ("HH", "mm",
    // "ss"), and synthesising a full time string from the toggles would
    // destroy that. The toggles only take over for the stock patterns, which
    // is where they mean anything.
    if (!_isStockPattern(stored)) return stored;

    if (use24) {
      final hour = stored.startsWith('H:') ? 'H' : 'HH';
      return showSeconds ? '$hour:mm:ss' : '$hour:mm';
    }

    final hour = stored.startsWith('h:') ? 'h' : 'hh';
    final core = showSeconds ? '$hour:mm:ss' : '$hour:mm';
    return showAmPm ? '$core a' : core;
  }

  /// The patterns the inspector's toggles produce. Anything else is treated
  /// as the author's deliberate choice.
  static const Set<String> _stockPatterns = {
    'HH:mm:ss',
    'HH:mm',
    'H:mm:ss',
    'H:mm',
    'hh:mm:ss a',
    'hh:mm a',
    'hh:mm:ss',
    'hh:mm',
    'h:mm:ss a',
    'h:mm a',
    'h:mm:ss',
    'h:mm',
  };

  static bool _isStockPattern(String pattern) =>
      pattern.isEmpty || _stockPatterns.contains(pattern);

  /// True when the toggles govern this element's pattern. The inspector hides
  /// the format controls otherwise, rather than showing switches that do
  /// nothing.
  bool get usesStockPattern =>
      _isStockPattern(format24h) && _isStockPattern(format12h);

  final int fontSizeSp;
  final ClockFontFamily fontFamily;
  final ClockFontWeight fontWeight;

  /// Extra tracking in dp, as on a text element. Wants a short readout — a
  /// tracked-out AM/PM marker is the case it exists for; spacing a whole
  /// time pulls the digits apart from their separators.
  final double letterSpacing;

  /// Ambient bloom around the digits, in dp. Zero disables the effect and its
  /// cost entirely. Powers the neon and pastel-glow faces.
  final double glowRadius;

  /// Optional per-character tint cycle. When non-empty each glyph of the
  /// formatted time takes the next color in the list, which is what gives the
  /// Pastel Bubble face its candy-colored digits. Empty means use [color].
  final List<int> digitColors;

  @override
  ElementKind get kind => ElementKind.time;

  @override
  String get displayName => 'Time';

  TimeElement copyWith({
    String? format24h,
    String? format12h,
    TimeFormatMode? formatMode,
    bool? showAmPm,
    bool? showSeconds,
    int? fontSizeSp,
    ClockFontFamily? fontFamily,
    ClockFontWeight? fontWeight,
    double? glowRadius,
    List<int>? digitColors,
    double? letterSpacing,
    int? glyphIndex,
    double? cellWidthRatio,
    double? cellHeightRatio,
    double? cellOverrun,
    double? cellFill,
    TimeTransition? transition,
    int? transitionMs,
    double? scaleX,
  }) => TimeElement(
    id: id,
    xRatio: xRatio,
    yRatio: yRatio,
    color: color,
    opacity: opacity,
    align: align,
    visible: visible,
    locked: locked,
    gradientColors: gradientColors,
    gradientAngle: gradientAngle,
    animation: animation,
    // Carried through: an inspector edit to one field must not strip the
    // expressions that place the element, or a bound digit changing colour
    // would also jump to the corner.
    propertyBindings: propertyBindings,
    format24h: format24h ?? this.format24h,
    format12h: format12h ?? this.format12h,
    formatMode: formatMode ?? this.formatMode,
    showAmPm: showAmPm ?? this.showAmPm,
    showSeconds: showSeconds ?? this.showSeconds,
    fontSizeSp: fontSizeSp ?? this.fontSizeSp,
    fontFamily: fontFamily ?? this.fontFamily,
    fontWeight: fontWeight ?? this.fontWeight,
    glowRadius: glowRadius ?? this.glowRadius,
    digitColors: digitColors ?? this.digitColors,
    letterSpacing: letterSpacing ?? this.letterSpacing,
    glyphIndex: glyphIndex ?? this.glyphIndex,
    cellWidthRatio: cellWidthRatio ?? this.cellWidthRatio,
    cellHeightRatio: cellHeightRatio ?? this.cellHeightRatio,
    cellOverrun: cellOverrun ?? this.cellOverrun,
    cellFill: cellFill ?? this.cellFill,
    transition: transition ?? this.transition,
    transitionMs: transitionMs ?? this.transitionMs,
    scaleX: scaleX ?? this.scaleX,
  );

  @override
  TimeElement copyBase({
    String? id,
    double? xRatio,
    double? yRatio,
    int? color,
    double? opacity,
    ElementAlignment? align,
    bool? visible,
    bool? locked,
    List<int>? gradientColors,
    double? gradientAngle,
    ElementAnimation? animation,
    Map<String, String>? propertyBindings,
    bool clearAnimation = false,
  }) => TimeElement(
    id: id ?? this.id,
    xRatio: xRatio ?? this.xRatio,
    yRatio: yRatio ?? this.yRatio,
    color: color ?? this.color,
    opacity: opacity ?? this.opacity,
    align: align ?? this.align,
    visible: visible ?? this.visible,
    locked: locked ?? this.locked,
    gradientColors: gradientColors ?? this.gradientColors,
    gradientAngle: gradientAngle ?? this.gradientAngle,
    animation: clearAnimation ? null : (animation ?? this.animation),
    propertyBindings: propertyBindings ?? this.propertyBindings,
    format24h: format24h,
    format12h: format12h,
    formatMode: formatMode,
    showAmPm: showAmPm,
    showSeconds: showSeconds,
    fontSizeSp: fontSizeSp,
    fontFamily: fontFamily,
    fontWeight: fontWeight,
    glowRadius: glowRadius,
    digitColors: digitColors,
    letterSpacing: letterSpacing,
    glyphIndex: glyphIndex,
    cellWidthRatio: cellWidthRatio,
    cellHeightRatio: cellHeightRatio,
    cellOverrun: cellOverrun,
    cellFill: cellFill,
    transition: transition,
    transitionMs: transitionMs,
    scaleX: scaleX,
  );
}

/// Formatted calendar date.
final class DateElement extends ClockElement {
  const DateElement({
    super.id = 'element_date',
    super.xRatio = 0.5,
    super.yRatio = 0.62,
    super.color = 0xFF9DA4B4,
    super.opacity,
    super.align,
    super.visible,
    super.locked,
    super.gradientColors,
    super.gradientAngle,
    super.animation,
    super.propertyBindings,
    this.dateFormat = 'EEEE, MMMM d, yyyy',
    this.fontSizeSp = 16,
    this.fontFamily = ClockFontFamily.sansSerif,
    this.fontWeight = ClockFontWeight.medium,
  });

  final String dateFormat;
  final int fontSizeSp;
  final ClockFontFamily fontFamily;
  final ClockFontWeight fontWeight;

  @override
  ElementKind get kind => ElementKind.date;

  @override
  String get displayName => 'Date';

  DateElement copyWith({
    String? dateFormat,
    int? fontSizeSp,
    ClockFontFamily? fontFamily,
    ClockFontWeight? fontWeight,
  }) => DateElement(
    id: id,
    xRatio: xRatio,
    yRatio: yRatio,
    color: color,
    opacity: opacity,
    align: align,
    visible: visible,
    locked: locked,
    gradientColors: gradientColors,
    gradientAngle: gradientAngle,
    animation: animation,
    propertyBindings: propertyBindings,
    dateFormat: dateFormat ?? this.dateFormat,
    fontSizeSp: fontSizeSp ?? this.fontSizeSp,
    fontFamily: fontFamily ?? this.fontFamily,
    fontWeight: fontWeight ?? this.fontWeight,
  );

  @override
  DateElement copyBase({
    String? id,
    double? xRatio,
    double? yRatio,
    int? color,
    double? opacity,
    ElementAlignment? align,
    bool? visible,
    bool? locked,
    List<int>? gradientColors,
    double? gradientAngle,
    ElementAnimation? animation,
    Map<String, String>? propertyBindings,
    bool clearAnimation = false,
  }) => DateElement(
    id: id ?? this.id,
    xRatio: xRatio ?? this.xRatio,
    yRatio: yRatio ?? this.yRatio,
    color: color ?? this.color,
    opacity: opacity ?? this.opacity,
    align: align ?? this.align,
    visible: visible ?? this.visible,
    locked: locked ?? this.locked,
    gradientColors: gradientColors ?? this.gradientColors,
    gradientAngle: gradientAngle ?? this.gradientAngle,
    animation: clearAnimation ? null : (animation ?? this.animation),
    propertyBindings: propertyBindings ?? this.propertyBindings,
    dateFormat: dateFormat,
    fontSizeSp: fontSizeSp,
    fontFamily: fontFamily,
    fontWeight: fontWeight,
  );
}

/// Static user-authored label.
final class TextElement extends ClockElement {
  const TextElement({
    super.id = 'element_text',
    super.xRatio = 0.5,
    super.yRatio = 0.72,
    super.color = 0xFF646D82,
    super.opacity,
    super.align,
    super.visible,
    super.locked,
    super.gradientColors,
    super.gradientAngle,
    super.animation,
    super.propertyBindings,
    this.text = '',
    this.fontSizeSp = 14,
    this.fontFamily = ClockFontFamily.sansSerif,
    this.fontWeight = ClockFontWeight.normal,
    this.letterSpacing = 0.0,
    this.glowRadius = 0.0,
  });

  final String text;
  final int fontSizeSp;
  final ClockFontFamily fontFamily;
  final ClockFontWeight fontWeight;

  /// Extra tracking in dp. Wide tracking on small uppercase labels is what
  /// makes them read as chrome rather than content.
  final double letterSpacing;

  /// Ambient bloom in dp; zero disables the effect and its cost.
  final double glowRadius;

  @override
  ElementKind get kind => ElementKind.text;

  @override
  String get displayName => text.isEmpty ? 'Text' : text;

  TextElement copyWith({
    String? text,
    int? fontSizeSp,
    ClockFontFamily? fontFamily,
    ClockFontWeight? fontWeight,
    double? letterSpacing,
    double? glowRadius,
  }) => TextElement(
    id: id,
    xRatio: xRatio,
    yRatio: yRatio,
    color: color,
    opacity: opacity,
    align: align,
    visible: visible,
    locked: locked,
    gradientColors: gradientColors,
    gradientAngle: gradientAngle,
    animation: animation,
    propertyBindings: propertyBindings,
    text: text ?? this.text,
    fontSizeSp: fontSizeSp ?? this.fontSizeSp,
    fontFamily: fontFamily ?? this.fontFamily,
    fontWeight: fontWeight ?? this.fontWeight,
    letterSpacing: letterSpacing ?? this.letterSpacing,
    glowRadius: glowRadius ?? this.glowRadius,
  );

  @override
  TextElement copyBase({
    String? id,
    double? xRatio,
    double? yRatio,
    int? color,
    double? opacity,
    ElementAlignment? align,
    bool? visible,
    bool? locked,
    List<int>? gradientColors,
    double? gradientAngle,
    ElementAnimation? animation,
    Map<String, String>? propertyBindings,
    bool clearAnimation = false,
  }) => TextElement(
    id: id ?? this.id,
    xRatio: xRatio ?? this.xRatio,
    yRatio: yRatio ?? this.yRatio,
    color: color ?? this.color,
    opacity: opacity ?? this.opacity,
    align: align ?? this.align,
    visible: visible ?? this.visible,
    locked: locked ?? this.locked,
    gradientColors: gradientColors ?? this.gradientColors,
    gradientAngle: gradientAngle ?? this.gradientAngle,
    animation: clearAnimation ? null : (animation ?? this.animation),
    propertyBindings: propertyBindings ?? this.propertyBindings,
    text: text,
    fontSizeSp: fontSizeSp,
    fontFamily: fontFamily,
    fontWeight: fontWeight,
    letterSpacing: letterSpacing,
    glowRadius: glowRadius,
  );
}

/// Decorative primitive: circle, ring, rectangle, or divider line.
final class ShapeElement extends ClockElement {
  const ShapeElement({
    super.id = 'element_shape',
    super.xRatio = 0.5,
    super.yRatio = 0.5,
    super.color = 0xFF1A1D28,
    super.opacity,
    super.align,
    super.visible,
    super.locked,
    super.gradientColors,
    super.gradientAngle,
    super.animation,
    super.propertyBindings,
    this.shapeType = ShapeType.ring,
    this.strokeWidthDp = 2.0,
    this.radiusRatio = 0.35,
    this.widthRatio = 0.8,
    this.heightRatio = 0.2,
    this.cornerRadiusRatio = defaultCornerRadiusRatio,
    this.polygonSides = 6,
    this.points = const [],
    this.rotation = 0.0,
    this.scaleX = 1.0,
    this.scaleY = 1.0,
    this.fill,
    this.stroke,
    this.pathData = '',
    this.fillRule = ShapeFillRule.nonZero,
    this.clipPath = '',
    this.cutPath = '',
    this.sweepAngle = 360.0,
    this.blendMode = ShapeBlendMode.normal,
  });

  /// How much of a circle or ring is drawn, in degrees clockwise from twelve
  /// o'clock (before [rotation]): a pie slice or an arc. 360 is the whole.
  final double sweepAngle;

  final ShapeBlendMode blendMode;

  /// The outline of a [ShapeType.path], as path data in the shape's unit box.
  final String pathData;

  final ShapeFillRule fillRule;

  /// Path data bounding where the shape is drawn. Empty means everywhere.
  final String clipPath;

  /// Path data carved out of the shape. Empty means nothing is.
  final String cutPath;

  final ShapeType shapeType;
  final double strokeWidthDp;
  final double radiusRatio;
  final double widthRatio;
  final double heightRatio;

  /// A rectangle's corner radius as a fraction of its shorter side: 0 is
  /// square, 0.5 a pill. Rectangles were always drawn at 0.12, which is why
  /// that is the default — and why a full-bleed stripe used to need a
  /// four-point polygon to reach the canvas edge square.
  final double cornerRadiusRatio;

  static const double defaultCornerRadiusRatio = 0.12;
  final int polygonSides;
  final List<(double, double)> points;
  final double rotation;
  final double scaleX;
  final double scaleY;
  final int? fill;
  final int? stroke;

  @override
  ElementKind get kind => ElementKind.shape;

  @override
  String get displayName => switch (shapeType) {
    ShapeType.circle => 'Circle',
    ShapeType.ring => 'Ring',
    ShapeType.rectangle => 'Rectangle',
    ShapeType.line => 'Divider',
    ShapeType.polygon => 'Polygon',
    ShapeType.path => 'Path',
  };

  ShapeElement copyWith({
    double? xRatio,
    double? yRatio,
    double? opacity,
    ShapeType? shapeType,
    double? strokeWidthDp,
    double? radiusRatio,
    double? widthRatio,
    double? heightRatio,
    double? cornerRadiusRatio,
    int? polygonSides,
    List<(double, double)>? points,
    double? rotation,
    double? scaleX,
    double? scaleY,
    int? fill,
    int? stroke,
    Map<String, String>? propertyBindings,
    String? pathData,
    ShapeFillRule? fillRule,
    String? clipPath,
    String? cutPath,
    double? sweepAngle,
    ShapeBlendMode? blendMode,
  }) => ShapeElement(
    sweepAngle: sweepAngle ?? this.sweepAngle,
    blendMode: blendMode ?? this.blendMode,
    pathData: pathData ?? this.pathData,
    fillRule: fillRule ?? this.fillRule,
    clipPath: clipPath ?? this.clipPath,
    cutPath: cutPath ?? this.cutPath,
    id: id,
    xRatio: xRatio ?? this.xRatio,
    yRatio: yRatio ?? this.yRatio,
    color: color,
    opacity: opacity ?? this.opacity,
    align: align,
    visible: visible,
    locked: locked,
    gradientColors: gradientColors,
    gradientAngle: gradientAngle,
    animation: animation,
    propertyBindings: propertyBindings ?? this.propertyBindings,
    shapeType: shapeType ?? this.shapeType,
    strokeWidthDp: strokeWidthDp ?? this.strokeWidthDp,
    radiusRatio: radiusRatio ?? this.radiusRatio,
    widthRatio: widthRatio ?? this.widthRatio,
    heightRatio: heightRatio ?? this.heightRatio,
    cornerRadiusRatio: cornerRadiusRatio ?? this.cornerRadiusRatio,
    polygonSides: polygonSides ?? this.polygonSides,
    points: points ?? this.points,
    rotation: rotation ?? this.rotation,
    scaleX: scaleX ?? this.scaleX,
    scaleY: scaleY ?? this.scaleY,
    fill: fill ?? this.fill,
    stroke: stroke ?? this.stroke,
  );

  @override
  ShapeElement copyBase({
    String? id,
    double? xRatio,
    double? yRatio,
    int? color,
    double? opacity,
    ElementAlignment? align,
    bool? visible,
    bool? locked,
    List<int>? gradientColors,
    double? gradientAngle,
    ElementAnimation? animation,
    Map<String, String>? propertyBindings,
    bool clearAnimation = false,
  }) => ShapeElement(
    id: id ?? this.id,
    xRatio: xRatio ?? this.xRatio,
    yRatio: yRatio ?? this.yRatio,
    color: color ?? this.color,
    opacity: opacity ?? this.opacity,
    align: align ?? this.align,
    visible: visible ?? this.visible,
    locked: locked ?? this.locked,
    gradientColors: gradientColors ?? this.gradientColors,
    gradientAngle: gradientAngle ?? this.gradientAngle,
    animation: clearAnimation ? null : (animation ?? this.animation),
    propertyBindings: propertyBindings ?? this.propertyBindings,
    shapeType: shapeType,
    strokeWidthDp: strokeWidthDp,
    radiusRatio: radiusRatio,
    widthRatio: widthRatio,
    heightRatio: heightRatio,
    cornerRadiusRatio: cornerRadiusRatio,
    polygonSides: polygonSides,
    points: points,
    rotation: rotation,
    scaleX: scaleX,
    scaleY: scaleY,
    fill: fill,
    stroke: stroke,
    pathData: pathData,
    fillRule: fillRule,
    clipPath: clipPath,
    cutPath: cutPath,
    sweepAngle: sweepAngle,
    blendMode: blendMode,
  );
}

/// Live battery percentage and charging indicator.
final class BatteryElement extends ClockElement {
  const BatteryElement({
    super.id = 'element_battery',
    super.xRatio = 0.5,
    super.yRatio = 0.80,
    super.color = kDefaultAccent,
    super.opacity,
    super.align,
    super.visible,
    super.locked,
    super.gradientColors,
    super.gradientAngle,
    super.animation,
    super.propertyBindings,
    this.showPercentage = true,
    this.showIcon = true,
    this.fontSizeSp = 14,
    this.fontFamily = ClockFontFamily.sansSerif,
    this.fontWeight = ClockFontWeight.medium,
  });

  final bool showPercentage;
  final bool showIcon;
  final int fontSizeSp;
  final ClockFontFamily fontFamily;
  final ClockFontWeight fontWeight;

  @override
  ElementKind get kind => ElementKind.battery;

  @override
  String get displayName => 'Battery';

  BatteryElement copyWith({
    bool? showPercentage,
    bool? showIcon,
    int? fontSizeSp,
    ClockFontFamily? fontFamily,
    ClockFontWeight? fontWeight,
  }) => BatteryElement(
    id: id,
    xRatio: xRatio,
    yRatio: yRatio,
    color: color,
    opacity: opacity,
    align: align,
    visible: visible,
    locked: locked,
    gradientColors: gradientColors,
    gradientAngle: gradientAngle,
    animation: animation,
    propertyBindings: propertyBindings,
    showPercentage: showPercentage ?? this.showPercentage,
    showIcon: showIcon ?? this.showIcon,
    fontSizeSp: fontSizeSp ?? this.fontSizeSp,
    fontFamily: fontFamily ?? this.fontFamily,
    fontWeight: fontWeight ?? this.fontWeight,
  );

  @override
  BatteryElement copyBase({
    String? id,
    double? xRatio,
    double? yRatio,
    int? color,
    double? opacity,
    ElementAlignment? align,
    bool? visible,
    bool? locked,
    List<int>? gradientColors,
    double? gradientAngle,
    ElementAnimation? animation,
    Map<String, String>? propertyBindings,
    bool clearAnimation = false,
  }) => BatteryElement(
    id: id ?? this.id,
    xRatio: xRatio ?? this.xRatio,
    yRatio: yRatio ?? this.yRatio,
    color: color ?? this.color,
    opacity: opacity ?? this.opacity,
    align: align ?? this.align,
    visible: visible ?? this.visible,
    locked: locked ?? this.locked,
    gradientColors: gradientColors ?? this.gradientColors,
    gradientAngle: gradientAngle ?? this.gradientAngle,
    animation: clearAnimation ? null : (animation ?? this.animation),
    propertyBindings: propertyBindings ?? this.propertyBindings,
    showPercentage: showPercentage,
    showIcon: showIcon,
    fontSizeSp: fontSizeSp,
    fontFamily: fontFamily,
    fontWeight: fontWeight,
  );
}

/// Analog dial with independently colored hands.
final class AnalogHandsElement extends ClockElement {
  const AnalogHandsElement({
    super.id = 'element_analog_hands',
    super.xRatio = 0.5,
    super.yRatio = 0.5,
    super.color = kDefaultAccent,
    super.opacity,
    super.align,
    super.visible,
    super.locked,
    super.gradientColors,
    super.gradientAngle,
    super.animation,
    super.propertyBindings,
    this.hourHandColor = 0xFFF0F2F5,
    this.minuteHandColor = kDefaultAccent,
    this.secondHandColor = 0xFFFFC107,
    this.showSeconds = true,
    this.showTicks = true,
    this.strokeWidthDp = 3.0,
    this.radiusRatio = 0.38,
  });

  final int hourHandColor;
  final int minuteHandColor;
  final int secondHandColor;
  final bool showSeconds;

  /// Dial tick marks. Schema-optional; absent means shown.
  final bool showTicks;
  final double strokeWidthDp;
  final double radiusRatio;

  @override
  ElementKind get kind => ElementKind.analogHands;

  @override
  String get displayName => 'Analog Dial';

  AnalogHandsElement copyWith({
    int? hourHandColor,
    int? minuteHandColor,
    int? secondHandColor,
    bool? showSeconds,
    bool? showTicks,
    double? strokeWidthDp,
    double? radiusRatio,
  }) => AnalogHandsElement(
    id: id,
    xRatio: xRatio,
    yRatio: yRatio,
    color: color,
    opacity: opacity,
    align: align,
    visible: visible,
    locked: locked,
    gradientColors: gradientColors,
    gradientAngle: gradientAngle,
    animation: animation,
    propertyBindings: propertyBindings,
    hourHandColor: hourHandColor ?? this.hourHandColor,
    minuteHandColor: minuteHandColor ?? this.minuteHandColor,
    secondHandColor: secondHandColor ?? this.secondHandColor,
    showSeconds: showSeconds ?? this.showSeconds,
    showTicks: showTicks ?? this.showTicks,
    strokeWidthDp: strokeWidthDp ?? this.strokeWidthDp,
    radiusRatio: radiusRatio ?? this.radiusRatio,
  );

  @override
  AnalogHandsElement copyBase({
    String? id,
    double? xRatio,
    double? yRatio,
    int? color,
    double? opacity,
    ElementAlignment? align,
    bool? visible,
    bool? locked,
    List<int>? gradientColors,
    double? gradientAngle,
    ElementAnimation? animation,
    Map<String, String>? propertyBindings,
    bool clearAnimation = false,
  }) => AnalogHandsElement(
    id: id ?? this.id,
    xRatio: xRatio ?? this.xRatio,
    yRatio: yRatio ?? this.yRatio,
    color: color ?? this.color,
    opacity: opacity ?? this.opacity,
    align: align ?? this.align,
    visible: visible ?? this.visible,
    locked: locked ?? this.locked,
    gradientColors: gradientColors ?? this.gradientColors,
    gradientAngle: gradientAngle ?? this.gradientAngle,
    animation: clearAnimation ? null : (animation ?? this.animation),
    propertyBindings: propertyBindings ?? this.propertyBindings,
    hourHandColor: hourHandColor,
    minuteHandColor: minuteHandColor,
    secondHandColor: secondHandColor,
    showSeconds: showSeconds,
    showTicks: showTicks,
    strokeWidthDp: strokeWidthDp,
    radiusRatio: radiusRatio,
  );
}

/// Progress or status scale rendered as a sequence of dots.
final class DotScaleElement extends ClockElement {
  const DotScaleElement({
    super.id = 'element_dot_scale',
    super.xRatio = 0.5,
    super.yRatio = 0.5,
    super.color = 0xFF8FD9E0,
    super.opacity,
    super.align,
    super.visible,
    super.locked,
    super.gradientColors,
    super.gradientAngle,
    super.animation,
    super.propertyBindings,
    this.dotCount = 19,
    this.dotSpacing = 0.05,
    this.dotRadius = 0.006,
    this.orientation = DotScaleOrientation.vertical,
    this.activeColor = 0xFFF4A9A0,
    this.activeDotIndex = 0,
  });

  final int dotCount;
  final double dotSpacing;
  final double dotRadius;
  final DotScaleOrientation orientation;
  final int activeColor;
  final int activeDotIndex;

  @override
  ElementKind get kind => ElementKind.dotScale;

  @override
  String get displayName => 'Dot Scale';

  DotScaleElement copyWith({
    double? xRatio,
    double? yRatio,
    double? opacity,
    int? dotCount,
    double? dotSpacing,
    double? dotRadius,
    DotScaleOrientation? orientation,
    int? activeColor,
    int? activeDotIndex,
  }) => DotScaleElement(
    id: id,
    xRatio: xRatio ?? this.xRatio,
    yRatio: yRatio ?? this.yRatio,
    color: color,
    opacity: opacity ?? this.opacity,
    align: align,
    visible: visible,
    locked: locked,
    gradientColors: gradientColors,
    gradientAngle: gradientAngle,
    animation: animation,
    propertyBindings: propertyBindings,
    dotCount: dotCount ?? this.dotCount,
    dotSpacing: dotSpacing ?? this.dotSpacing,
    dotRadius: dotRadius ?? this.dotRadius,
    orientation: orientation ?? this.orientation,
    activeColor: activeColor ?? this.activeColor,
    activeDotIndex: activeDotIndex ?? this.activeDotIndex,
  );

  @override
  DotScaleElement copyBase({
    String? id,
    double? xRatio,
    double? yRatio,
    int? color,
    double? opacity,
    ElementAlignment? align,
    bool? visible,
    bool? locked,
    List<int>? gradientColors,
    double? gradientAngle,
    ElementAnimation? animation,
    Map<String, String>? propertyBindings,
    bool clearAnimation = false,
  }) => DotScaleElement(
    id: id ?? this.id,
    xRatio: xRatio ?? this.xRatio,
    yRatio: yRatio ?? this.yRatio,
    color: color ?? this.color,
    opacity: opacity ?? this.opacity,
    align: align ?? this.align,
    visible: visible ?? this.visible,
    locked: locked ?? this.locked,
    gradientColors: gradientColors ?? this.gradientColors,
    gradientAngle: gradientAngle ?? this.gradientAngle,
    animation: clearAnimation ? null : (animation ?? this.animation),
    propertyBindings: propertyBindings ?? this.propertyBindings,
    dotCount: dotCount,
    dotSpacing: dotSpacing,
    dotRadius: dotRadius,
    orientation: orientation,
    activeColor: activeColor,
    activeDotIndex: activeDotIndex,
  );
}

/// Parses `#RGB`, `#RRGGBB`, or `#AARRGGBB` into packed ARGB.
/// Returns [fallback] for anything malformed — a bad swatch should never
/// prevent a face from loading.
int parseColorHex(String? hex, {int fallback = kDefaultAccent}) {
  if (hex == null) return fallback;
  var clean = hex.trim();
  if (clean.toLowerCase() == 'transparent') return 0x00000000;
  if (clean.startsWith('#')) clean = clean.substring(1);
  if (clean.startsWith('0x') || clean.startsWith('0X')) {
    clean = clean.substring(2);
  }

  if (clean.length == 3) {
    // #RGB shorthand -> #RRGGBB
    clean = clean.split('').map((c) => '$c$c').join();
  }
  final value = int.tryParse(clean, radix: 16);
  if (value == null) return fallback;
  return switch (clean.length) {
    6 => 0xFF000000 | value,
    8 => value,
    _ => fallback,
  };
}

/// Serializes packed ARGB back to the `#RRGGBB` / `#AARRGGBB` schema form.
String colorToHex(int argb) {
  final alpha = (argb >> 24) & 0xFF;
  final rgb = (argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase();
  if (alpha == 0xFF) return '#$rgb';
  return '#${alpha.toRadixString(16).padLeft(2, '0').toUpperCase()}$rgb';
}
