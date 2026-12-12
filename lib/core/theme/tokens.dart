import 'package:flutter/widgets.dart';

/// The app's visual constants.
///
/// The palette is built around a near-black base so that on an OLED panel the
/// majority of the screen draws almost no current, with a single vivid accent
/// doing the work that a broader palette would normally do.
abstract final class Tokens {
  // ── surfaces ────────────────────────────────────────────────────────────
  /// App background. Not pure black — a few points of lift keeps elevated
  /// surfaces readable as *surfaces* rather than floating shapes. Ambient
  /// mode drops to true `#000000`, where that tradeoff flips.
  static const Color base = Color(0xFF07080B);
  static const Color surface = Color(0xFF0F1117);
  static const Color surfaceRaised = Color(0xFF161923);
  static const Color ambientBlack = Color(0xFF000000);

  // ── ink ─────────────────────────────────────────────────────────────────
  static const Color inkPrimary = Color(0xFFF2F4F8);
  static const Color inkSecondary = Color(0xFF9BA3B4);
  static const Color inkTertiary = Color(0xFF5F6878);
  static const Color inkDisabled = Color(0xFF3A4150);

  // ── accents ─────────────────────────────────────────────────────────────
  /// Carried over from the original faces so existing designs still feel like
  /// they belong to this app. Still the accent until the user picks another.
  static const Color defaultAccent = Color(0xFF4EECD5);

  /// The UI accent, chosen in settings.
  ///
  /// The one token that is not a constant. Every screen reads it through here
  /// rather than being handed it, so a new choice reaches the whole app
  /// without threading a colour through hundreds of constructors — the cost is
  /// that `ClockPhaseApp` has to rebuild the tree when it changes, since nothing
  /// else would notice.
  static Color get accent => _accent;
  static Color _accent = defaultAccent;

  /// Sets [accent] from packed ARGB, or back to [defaultAccent] for null.
  static void useAccent(int? argb) =>
      _accent = argb == null ? defaultAccent : Color(argb);
  static const Color accentWarm = Color(0xFFFFB877);
  static const Color danger = Color(0xFFFF6B6B);

  /// Ambient night tint target.
  static const Color nightAmber = Color(0xFFFF9E5E);

  // ── hairlines ───────────────────────────────────────────────────────────
  static const Color hairline = Color(0x14FFFFFF);
  static const Color hairlineStrong = Color(0x24FFFFFF);

  // ── geometry ────────────────────────────────────────────────────────────
  static const double radiusSm = 12;
  static const double radiusMd = 18;
  static const double radiusLg = 24;
  static const double radiusXl = 32;

  static const double spaceXs = 4;
  static const double spaceSm = 8;
  static const double spaceMd = 16;
  static const double spaceLg = 24;
  static const double spaceXl = 32;

  static const BorderRadius cardRadius = BorderRadius.all(
    Radius.circular(radiusLg),
  );
  static const BorderRadius tileRadius = BorderRadius.all(
    Radius.circular(radiusMd),
  );

  // ── motion ──────────────────────────────────────────────────────────────
  // Short by design. Long transitions on a screen that lives on a nightstand
  // are both irritating and, in aggregate, real GPU time.
  static const Duration motionFast = Duration(milliseconds: 120);
  static const Duration motionBase = Duration(milliseconds: 200);
  static const Duration motionSlow = Duration(milliseconds: 320);
  static const Curve motionCurve = Curves.easeOutCubic;

  // ── type ────────────────────────────────────────────────────────────────
  static const String fontMono = 'JetBrainsMono';
  static const String fontSerif = 'InstrumentSerif';
  static const String fontSans = 'Figtree';

  /// Variable-font weight axis. Figtree ships as one file, so `fontWeight`
  /// alone would render everything at the default instance.
  static List<FontVariation> wght(FontWeight weight) => [
    FontVariation('wght', weight.value.toDouble()),
  ];

  /// Oversized editorial heading.
  static const TextStyle display = TextStyle(
    fontFamily: fontSans,
    fontSize: 34,
    height: 1.1,
    letterSpacing: -0.9,
    fontWeight: FontWeight.w600,
    fontVariations: [FontVariation('wght', 600)],
    color: inkPrimary,
  );

  static const TextStyle title = TextStyle(
    fontFamily: fontSans,
    fontSize: 20,
    height: 1.2,
    letterSpacing: -0.3,
    fontWeight: FontWeight.w600,
    fontVariations: [FontVariation('wght', 600)],
    color: inkPrimary,
  );

  static const TextStyle body = TextStyle(
    fontFamily: fontSans,
    fontSize: 15,
    height: 1.35,
    fontVariations: [FontVariation('wght', 400)],
    color: inkPrimary,
  );

  static const TextStyle secondary = TextStyle(
    fontFamily: fontSans,
    fontSize: 13.5,
    height: 1.35,
    fontVariations: [FontVariation('wght', 400)],
    color: inkSecondary,
  );

  /// Wide-tracked uppercase used for section headers and chips. The tracking
  /// is what makes small text read as chrome rather than content.
  static const TextStyle overline = TextStyle(
    fontFamily: fontSans,
    fontSize: 11,
    height: 1.2,
    letterSpacing: 1.6,
    fontWeight: FontWeight.w600,
    fontVariations: [FontVariation('wght', 600)],
    color: inkTertiary,
  );

  static const TextStyle mono = TextStyle(
    fontFamily: fontMono,
    fontSize: 13,
    height: 1.3,
    color: inkSecondary,
  );
}

extension TextStyleWeight on TextStyle {
  /// Sets the weight on both the static and variable axes.
  ///
  /// Plain `copyWith(fontWeight: …)` silently does nothing visible on a
  /// variable font: the engine picks the file by `fontWeight`, but there is
  /// only one file, and it renders at whatever `wght` the style asks for.
  /// Always change weight through this.
  TextStyle weighted(FontWeight weight) => copyWith(
    fontWeight: weight,
    fontVariations: [FontVariation('wght', weight.value.toDouble())],
  );
}
