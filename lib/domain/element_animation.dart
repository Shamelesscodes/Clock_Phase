/// Declarative motion attached to a single clock element.
///
/// Animations are data, exactly like the rest of a face: a `.clock` package
/// still contains no executable content, so importing a stranger's animated
/// face is no more dangerous than importing a static one. The renderer owns
/// every behaviour listed here; the face only names one.
///
/// Motion is deliberately the most expensive thing a face can ask for — a
/// single animated element promotes the whole element layer from "repaint once
/// a minute" to "repaint every frame". That is why [pauseOnBattery] exists,
/// why `EffectsLevel.minimal` refuses to run animations at all, and why the
/// default for every element is no animation whatsoever.
library;

/// What an animation modulates.
///
/// Each type interprets [ElementAnimation.from] and [ElementAnimation.to] as a
/// range for one property, so a face author only ever supplies two numbers.
enum ElementAnimationType {
  /// Opacity, with a proportional, gentler swell in size — the classic
  /// "breathing" idle. `from`/`to` are the opacity range.
  breathe,

  /// Glow radius. `from`/`to` multiply the element's own `glowRadius`; an
  /// element with no glow of its own is given [kPulseGlowFloorDp] to pulse,
  /// so declaring the animation is never silently a no-op.
  pulseGlow,

  /// Rotation about the element's own origin. `from`/`to` are in turns, and
  /// the cycle wraps rather than reversing — a ping-ponged rotation reads as
  /// a pendulum, not a spin.
  rotate,

  /// Uniform scale about the element's own origin. `from`/`to` are factors.
  scale,

  /// Opacity only. `from`/`to` are the opacity range.
  fade,
}

/// Easing applied across one half-cycle.
enum ElementAnimationCurve {
  linear,
  easeIn,
  easeOut,
  easeInOut,
  elasticOut,
  bounceOut,
  decelerate,
}

/// Glow radius, in dp, assumed for a [ElementAnimationType.pulseGlow] element
/// that has no glow of its own.
const double kPulseGlowFloorDp = 10.0;

// ── enum <-> schema token mapping ───────────────────────────────────────────

const _typeTokens = {
  ElementAnimationType.breathe: 'BREATHE',
  ElementAnimationType.pulseGlow: 'PULSE_GLOW',
  ElementAnimationType.rotate: 'ROTATE',
  ElementAnimationType.scale: 'SCALE',
  ElementAnimationType.fade: 'FADE',
};

const _curveTokens = {
  ElementAnimationCurve.linear: 'LINEAR',
  ElementAnimationCurve.easeIn: 'EASE_IN',
  ElementAnimationCurve.easeOut: 'EASE_OUT',
  ElementAnimationCurve.easeInOut: 'EASE_IN_OUT',
  ElementAnimationCurve.elasticOut: 'ELASTIC_OUT',
  ElementAnimationCurve.bounceOut: 'BOUNCE_OUT',
  ElementAnimationCurve.decelerate: 'DECELERATE',
};

/// Human labels, for a future inspector control.
const animationTypeLabels = {
  ElementAnimationType.breathe: 'Breathe',
  ElementAnimationType.pulseGlow: 'Pulse Glow',
  ElementAnimationType.rotate: 'Rotate',
  ElementAnimationType.scale: 'Scale',
  ElementAnimationType.fade: 'Fade',
};

String animationTypeToken(ElementAnimationType v) => _typeTokens[v]!;
String animationCurveToken(ElementAnimationCurve v) => _curveTokens[v]!;

/// Normalizes a token for comparison.
///
/// The file format writes `EASE_IN_OUT`, matching every other enum in the
/// schema. Hand-written YAML overwhelmingly wants to say `easeInOut`, which is
/// how the property is spelled in Flutter and in most design tools — so both
/// forms (and `ease-in-out`, and `easeinout`) resolve to the same value. The
/// serializer always writes the canonical form back out, which means opening
/// and saving a face quietly normalizes whatever the author typed.
String _normalize(String raw) =>
    raw.trim().toUpperCase().replaceAll(RegExp(r'[_\-\s]'), '');

T? _fromToken<T>(Map<T, String> tokens, String? raw) {
  if (raw == null) return null;
  final needle = _normalize(raw);
  for (final entry in tokens.entries) {
    if (_normalize(entry.value) == needle) return entry.key;
  }
  return null;
}

ElementAnimationType? animationTypeFromToken(String? s) =>
    _fromToken(_typeTokens, s);

/// Falls back to the type's natural default rather than throwing, so a face
/// naming a curve this build does not know still animates.
ElementAnimationCurve animationCurveFromToken(
  String? s, {
  required ElementAnimationCurve fallback,
}) => _fromToken(_curveTokens, s) ?? fallback;

/// A looping property animation on one element.
///
/// Immutable, like every other part of a face. Values are clamped at
/// construction rather than at render time: an animation is sampled up to 120
/// times a second, and re-validating a duration on every frame to defend
/// against a number the parser could have fixed once is wasted work.
class ElementAnimation {
  ElementAnimation({
    required this.type,
    int durationMs = 2000,
    ElementAnimationCurve? curve,
    double? from,
    double? to,
    this.pauseOnBattery = false,
  }) : durationMs = durationMs.clamp(minDurationMs, maxDurationMs),
       curve = curve ?? defaultCurveFor(type),
       from = _clampRange(from ?? defaultRangeFor(type).$1),
       to = _clampRange(to ?? defaultRangeFor(type).$2);

  final ElementAnimationType type;

  /// One full cycle, in milliseconds. For everything but
  /// [ElementAnimationType.rotate] a cycle is `from -> to -> from`, so a
  /// 2000 ms breathe spends a second brightening and a second dimming.
  final int durationMs;

  final ElementAnimationCurve curve;
  final double from;
  final double to;

  /// Pauses this animation whenever the device is running on battery.
  ///
  /// Off by default: a face that opts in is telling the renderer it would
  /// rather be still than costly, which is the right default only for the
  /// author to decide. The ambient screen is what supplies the power state —
  /// the editor always previews motion so the control is not invisible.
  final bool pauseOnBattery;

  /// Floors chosen so a runaway value cannot stall the raster thread with a
  /// 1 ms cycle, and a "paused" animation cannot masquerade as a ten-minute one.
  static const int minDurationMs = 100;
  static const int maxDurationMs = 60000;

  /// Bounds on `from`/`to`. Generous enough for several full rotations and a
  /// 6x scale, tight enough that a typo cannot blow an element off the canvas.
  static const double minValue = -8.0;
  static const double maxValue = 8.0;

  static double _clampRange(double v) =>
      v.isNaN ? 1.0 : v.clamp(minValue, maxValue);

  /// Rotation reverses badly, so its cycle wraps instead of ping-ponging.
  bool get isContinuous => type == ElementAnimationType.rotate;

  /// A continuous cycle with easing applied jumps at the wrap point, so
  /// rotation defaults to linear and everything else to a symmetric ease.
  static ElementAnimationCurve defaultCurveFor(ElementAnimationType type) =>
      type == ElementAnimationType.rotate
      ? ElementAnimationCurve.linear
      : ElementAnimationCurve.easeInOut;

  /// The `(from, to)` a type uses when the face does not say.
  ///
  /// Tuned to be visible but not distracting — these are the values the
  /// editor's snippet button emits, so they are what most animated faces will
  /// actually ship with.
  static (double, double) defaultRangeFor(ElementAnimationType type) =>
      switch (type) {
        ElementAnimationType.breathe => (0.75, 1.0),
        ElementAnimationType.pulseGlow => (0.35, 1.5),
        ElementAnimationType.rotate => (0.0, 1.0),
        ElementAnimationType.scale => (0.9, 1.1),
        ElementAnimationType.fade => (0.35, 1.0),
      };

  ElementAnimation copyWith({
    ElementAnimationType? type,
    int? durationMs,
    ElementAnimationCurve? curve,
    double? from,
    double? to,
    bool? pauseOnBattery,
  }) => ElementAnimation(
    type: type ?? this.type,
    durationMs: durationMs ?? this.durationMs,
    curve: curve ?? this.curve,
    from: from ?? this.from,
    to: to ?? this.to,
    pauseOnBattery: pauseOnBattery ?? this.pauseOnBattery,
  );

  Map<String, Object?> toJson() => {
    'type': animationTypeToken(type),
    'durationMs': durationMs,
    'curve': animationCurveToken(curve),
    'from': from,
    'to': to,
    // Only emitted when opted in, so an unanimated majority of faces stay as
    // terse as they were before animations existed.
    if (pauseOnBattery) 'pauseOnBattery': true,
  };

  /// Reads an `animation` block.
  ///
  /// Returns null for anything without a recognisable `type` — an unknown
  /// animation kind should leave the element static, never fail the face.
  static ElementAnimation? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final type = animationTypeFromToken(_str(raw['type']));
    if (type == null) return null;

    return ElementAnimation(
      type: type,
      durationMs: _int(raw['durationMs']) ?? 2000,
      curve: animationCurveFromToken(
        _str(raw['curve']),
        fallback: defaultCurveFor(type),
      ),
      from: _double(raw['from']),
      to: _double(raw['to']),
      pauseOnBattery: _bool(raw['pauseOnBattery']) ?? false,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ElementAnimation &&
      other.type == type &&
      other.durationMs == durationMs &&
      other.curve == curve &&
      other.from == from &&
      other.to == to &&
      other.pauseOnBattery == pauseOnBattery;

  @override
  int get hashCode =>
      Object.hash(type, durationMs, curve, from, to, pauseOnBattery);
}

// ── primitive coercion ──────────────────────────────────────────────────────
// Duplicated from FaceCodec rather than shared: this file is the domain and
// must not depend on the data layer, and it is six lines.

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
