import 'clock_element.dart';
import 'element_schema.dart';

class Author {
  const Author({required this.name, this.id = ''});

  final String name;
  final String id;

  Map<String, Object?> toJson() => {'name': name, 'id': id};

  @override
  bool operator ==(Object other) =>
      other is Author && other.name == name && other.id == id;

  @override
  int get hashCode => Object.hash(name, id);
}

/// Hint for how a face should be summarized on a preview card. Purely
/// cosmetic — the renderer always draws the real element list.
enum PreviewStyle {
  digital,
  neonAnalog,
  minimalTypo,
  solarDusk,
  matrixGrid,
  analog,
  batteryFocus,
  pastelBubble,
}

const _previewTokens = {
  PreviewStyle.digital: 'DIGITAL',
  PreviewStyle.neonAnalog: 'NEON_ANALOG',
  PreviewStyle.minimalTypo: 'MINIMAL_TYPO',
  PreviewStyle.solarDusk: 'SOLAR_DUSK',
  PreviewStyle.matrixGrid: 'MATRIX_GRID',
  PreviewStyle.analog: 'ANALOG',
  PreviewStyle.batteryFocus: 'BATTERY_FOCUS',
  PreviewStyle.pastelBubble: 'PASTEL_BUBBLE',
};

String previewToken(PreviewStyle v) => _previewTokens[v]!;

PreviewStyle previewFromToken(String? raw) {
  if (raw == null) return PreviewStyle.digital;
  final needle = raw.trim().toUpperCase();
  for (final entry in _previewTokens.entries) {
    if (entry.value == needle) return entry.key;
  }
  return PreviewStyle.digital;
}

/// Canvas backdrop behind a face's elements.
sealed class ClockBackground {
  const ClockBackground();

  /// The color that dominates the canvas. Used to derive on-surface contrast
  /// for preview cards and to estimate OLED power draw.
  int get dominantColor;

  /// The face's characteristic hue, used to tint glass surfaces and glows in
  /// the app chrome so each card feels like it belongs to its face.
  int get accentColor;

  Map<String, Object?> toJson();
}

final class SolidBackground extends ClockBackground {
  const SolidBackground(this.color);

  final int color;

  @override
  int get dominantColor => color;

  @override
  int get accentColor => color;

  @override
  Map<String, Object?> toJson() => {
    'type': 'solid',
    'color': colorToHex(color),
  };
}

final class LinearGradientBackground extends ClockBackground {
  const LinearGradientBackground(this.colors);

  final List<int> colors;

  @override
  int get dominantColor => colors.isEmpty ? 0xFF0B0C10 : colors.first;

  @override
  int get accentColor => colors.isEmpty ? 0xFF0B0C10 : colors.last;

  @override
  Map<String, Object?> toJson() => {
    'type': 'gradient_linear',
    'colors': colors.map(colorToHex).toList(),
  };
}

/// Dark canvas with an ambient radial bloom — the house style, and the
/// cheapest of the three to draw at scale since it is one cached shader.
final class RadialGlowBackground extends ClockBackground {
  const RadialGlowBackground({
    required this.canvasColor,
    required this.surfaceColor,
    required this.accentGlow,
  });

  final int canvasColor;
  final int surfaceColor;
  final int accentGlow;

  @override
  int get dominantColor => canvasColor;

  @override
  int get accentColor => accentGlow;

  @override
  Map<String, Object?> toJson() => {
    'type': 'radial_glow',
    'canvasColor': colorToHex(canvasColor),
    'surfaceColor': colorToHex(surfaceColor),
    'accentGlow': colorToHex(accentGlow),
  };
}

/// How a background image is fitted to a canvas it does not match.
enum ImageFitMode {
  /// Fills the canvas, cropping whatever overflows. The default, because a
  /// clock face has no margins to show letterboxing in.
  cover('COVER', 'Fill', 'Crops to fill the display.'),
  contain('CONTAIN', 'Fit', 'Shows the whole image, letterboxed.'),
  stretch('STRETCH', 'Stretch', 'Distorts to fill exactly.');

  const ImageFitMode(this.token, this.title, this.description);

  final String token;
  final String title;
  final String description;
}

ImageFitMode imageFitFromToken(String? raw) {
  final needle = (raw ?? '').trim().toUpperCase();
  for (final mode in ImageFitMode.values) {
    if (mode.token == needle) return mode;
  }
  return ImageFitMode.cover;
}

/// A photograph behind the face.
///
/// [image] is a bare filename in the app's own image store, never a path. A
/// face is a document that gets exchanged between strangers, so a field that
/// could name an arbitrary location on the filesystem would be a way to make
/// this app read a file its user never offered. The name is validated on the
/// way in and the bytes travel inside the `.clock` package alongside it.
///
/// [canvasColor] is what actually gets painted when the image is missing —
/// which is the normal state for the first frames after a face loads, and the
/// permanent state for a package whose image failed validation.
final class ImageBackground extends ClockBackground {
  const ImageBackground({
    required this.image,
    this.fit = ImageFitMode.cover,
    this.opacity = 1.0,
    this.overlayColor = 0xFF000000,
    this.overlayOpacity = 0.28,
    this.canvasColor = 0xFF000000,
  });

  final String image;
  final ImageFitMode fit;

  /// How strongly the photograph itself is painted, 0–1.
  final double opacity;

  /// A wash over the photograph, and the reason a face on top of one stays
  /// readable. Photographs have bright regions wherever they like; a scrim is
  /// the only thing that makes white type over an arbitrary picture legible.
  final int overlayColor;
  final double overlayOpacity;

  /// Painted under the image, and alone when there is no image to paint.
  final int canvasColor;

  @override
  int get dominantColor => canvasColor;

  /// Nothing here knows what colour the photograph is, so the app's own accent
  /// stands in rather than a colour sampled per frame.
  @override
  int get accentColor => kDefaultAccent;

  ImageBackground copyWith({
    String? image,
    ImageFitMode? fit,
    double? opacity,
    int? overlayColor,
    double? overlayOpacity,
    int? canvasColor,
  }) => ImageBackground(
    image: image ?? this.image,
    fit: fit ?? this.fit,
    opacity: opacity ?? this.opacity,
    overlayColor: overlayColor ?? this.overlayColor,
    overlayOpacity: overlayOpacity ?? this.overlayOpacity,
    canvasColor: canvasColor ?? this.canvasColor,
  );

  @override
  Map<String, Object?> toJson() => {
    'type': 'image',
    'image': image,
    'fit': fit.token,
    'opacity': opacity,
    'overlayColor': colorToHex(overlayColor),
    'overlayOpacity': overlayOpacity,
    'canvasColor': colorToHex(canvasColor),
  };

  @override
  bool operator ==(Object other) =>
      other is ImageBackground &&
      other.image == image &&
      other.fit == fit &&
      other.opacity == opacity &&
      other.overlayColor == overlayColor &&
      other.overlayOpacity == overlayOpacity &&
      other.canvasColor == canvasColor;

  @override
  int get hashCode => Object.hash(
    image,
    fit,
    opacity,
    overlayColor,
    overlayOpacity,
    canvasColor,
  );
}

const ClockBackground kDefaultBackground = RadialGlowBackground(
  canvasColor: 0xFF0B0C10,
  surfaceColor: 0xFF12141C,
  accentGlow: kDefaultAccent,
);

/// A complete declarative clock face. Contains no executable content — only
/// layout data — which is what makes importing a stranger's `.clock` safe.
class ClockFace {
  const ClockFace({
    this.schemaVersion = 1,
    required this.id,
    required this.name,
    required this.author,
    this.version = '1.0.0',
    this.description = '',
    this.license = 'MIT',
    this.previewStyle = PreviewStyle.digital,
    this.background = kDefaultBackground,
    this.elements = const [],
    this.metadata = const {},
    this.variables = const {},
    this.paths = const {},
  });

  /// Named expressions, read in any binding as `var.name`.
  ///
  /// What stops a design from repeating the same sizing formula in every
  /// element that uses it: written once here, and changed in one place.
  final Map<String, String> variables;

  /// Named path data, spliced into any path, `clipPath` or `cutPath` as
  /// `@name`. See `path_data.dart`.
  final Map<String, String> paths;

  final int schemaVersion;
  final String id;
  final String name;
  final Author author;
  final String version;
  final String description;
  final String license;
  final PreviewStyle previewStyle;
  final ClockBackground background;
  final List<ClockElement> elements;
  final Map<String, String> metadata;

  ClockFace copyWith({
    int? schemaVersion,
    String? id,
    String? name,
    Author? author,
    String? version,
    String? description,
    String? license,
    PreviewStyle? previewStyle,
    ClockBackground? background,
    List<ClockElement>? elements,
    Map<String, String>? metadata,
    Map<String, String>? variables,
    Map<String, String>? paths,
  }) => ClockFace(
    variables: variables ?? this.variables,
    paths: paths ?? this.paths,
    schemaVersion: schemaVersion ?? this.schemaVersion,
    id: id ?? this.id,
    name: name ?? this.name,
    author: author ?? this.author,
    version: version ?? this.version,
    description: description ?? this.description,
    license: license ?? this.license,
    previewStyle: previewStyle ?? this.previewStyle,
    background: background ?? this.background,
    elements: elements ?? this.elements,
    metadata: metadata ?? this.metadata,
  );

  Map<String, Object?> toJson() => {
    'schemaVersion': schemaVersion,
    'id': id,
    'name': name,
    'author': author.toJson(),
    'version': version,
    'description': description,
    'license': license,
    'previewStyle': previewToken(previewStyle),
    'background': background.toJson(),
    // Written only when used, so a face without them serializes exactly as it
    // did before they existed.
    if (variables.isNotEmpty) 'variables': variables,
    if (paths.isNotEmpty) 'paths': paths,
    'elements': elements.map((e) => e.toJson()).toList(),
    'metadata': metadata,
  };

  // ── Community & fork metadata ─────────────────────────────────────────
  // Parsed and preserved even though publishing is out of scope, so faces
  // stay forward-compatible when the catalog lands.

  String get category => metadata['category'] ?? 'Minimal';
  String? get parentClockId => metadata['parentClockId'];
  String? get originalCreator => metadata['originalCreator'];
  bool get isForked => (parentClockId ?? '').isNotEmpty;

  List<String> get tags => (metadata['tags'] ?? '')
      .split(',')
      .map((t) => t.trim())
      .where((t) => t.isNotEmpty)
      .toList();

  /// True when this face shipped with the app and must not be overwritten
  /// in place — editing one forks it into the user's library instead.
  bool get isBuiltIn => metadata['builtIn'] == 'true';

  /// Whether any visible element ticks every second. Drives the ambient
  /// ticker's decision to wake once a second or once a minute.
  bool get needsSecondTicks => elements.any(
    (e) =>
        e.visible &&
        ((switch (e) {
              TimeElement(:final showSeconds) => showSeconds,
              AnalogHandsElement(:final showSeconds) => showSeconds,
              _ => false,
            }) ||
            _hasSecondBindings(_applied(e))),
  );

  /// Whether any visible element declares motion or continuous property bindings.
  bool get hasAnimations => elements.any(
    (e) =>
        e.visible &&
        (e.animation != null || _hasContinuousBindings(_applied(e))),
  );

  /// Whether motion still runs once the power guard is applied.
  bool hasAnimationsWhile({required bool onBattery}) => elements.any(
    (e) =>
        e.visible &&
        (_hasContinuousBindings(_applied(e)) ||
            (e.animation != null &&
                !(onBattery && e.animation!.pauseOnBattery))),
  );

  Iterable<TimeElement> get _transitioning => elements
      .whereType<TimeElement>()
      .where((e) => e.visible && e.transition != TimeTransition.none);

  /// Whether any visible time element animates when its text changes.
  ///
  /// Deliberately not part of [hasAnimations]: a transition runs for a few
  /// hundred milliseconds after the time moves and costs nothing otherwise,
  /// so it must not put the face on the every-frame path.
  bool get hasTransitions => _transitioning.isNotEmpty;

  /// Whether a transitioning element can change every second rather than
  /// every minute — the granularity at which the host should start one.
  bool get hasSecondTransitions => _transitioning.any(
    (e) => e.format24h.contains('s') || e.format12h.contains('s'),
  );

  /// The longest transition on the face, so the host knows when to stop.
  int get longestTransitionMs => _transitioning.fold(
    0,
    (longest, e) =>
        e.transitionDurationMs > longest ? e.transitionDurationMs : longest,
  );

  /// The expressions that actually drive [e]. A binding its type never
  /// evaluates must not wake the display every second, or every frame.
  ///
  /// Includes the definition of every face variable they read, however
  /// indirectly — `var.sweep` built on `time.second` ticks every second just
  /// as `time.second` written out would.
  Iterable<String> _applied(ClockElement e) {
    final direct = ElementSchema.of(e.kind).appliedExpressions(e);
    if (variables.isEmpty) return direct;
    final out = <String>[];
    final seen = <String>{};
    void visit(String expression) {
      out.add(expression);
      for (final match in _variableReference.allMatches(expression)) {
        final name = match.group(1)!;
        final definition = variables[name];
        if (definition != null && seen.add(name)) visit(definition);
      }
    }

    direct.forEach(visit);
    return out;
  }

  static final RegExp _variableReference = RegExp(
    r'var\.([A-Za-z_][A-Za-z0-9_]*)',
  );

  static bool _hasSecondBindings(Iterable<String> expressions) {
    for (final expr in expressions) {
      if (expr.contains('time.second') ||
          expr.contains('time.secondTens') ||
          expr.contains('time.secondOnes')) {
        return true;
      }
    }
    return false;
  }

  static bool _hasContinuousBindings(Iterable<String> expressions) {
    for (final expr in expressions) {
      if (expr.contains('time.progressThroughSecond') ||
          expr.contains('time.progressThroughMinute') ||
          expr.contains('time.progressThroughHour') ||
          expr.contains('time.progressThroughDay') ||
          expr.contains('time.millisecond')) {
        return true;
      }
    }
    return false;
  }

  ClockFace fork(Author forkedBy, {required int nowMillis}) => copyWith(
    id: 'fork_${id}_$nowMillis',
    name: '$name — Remix',
    author: forkedBy,
    metadata: {
      ...metadata,
      'parentClockId': id,
      'originalCreator': author.name,
      'originalCreatorId': author.id,
    }..remove('builtIn'),
  );

  /// Duplicate for the user's own library, dropping the built-in marker so
  /// the copy is freely editable.
  ClockFace duplicate({required int nowMillis, String? newName}) => copyWith(
    id: '${id}_copy_$nowMillis',
    name: newName ?? '$name Copy',
    metadata: {...metadata}..remove('builtIn'),
  );
}
