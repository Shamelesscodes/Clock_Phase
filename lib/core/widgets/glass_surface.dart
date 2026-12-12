import 'package:flutter/widgets.dart';

import '../../domain/app_settings.dart';
import '../theme/tokens.dart';

/// Makes the current [EffectsLevel] available to every decorative widget
/// without threading it through constructors.
class EffectsScope extends InheritedWidget {
  const EffectsScope({super.key, required this.level, required super.child});

  final EffectsLevel level;

  static EffectsLevel of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<EffectsScope>()?.level ??
      EffectsLevel.full;

  @override
  bool updateShouldNotify(EffectsScope oldWidget) => oldWidget.level != level;
}

/// A frosted-glass panel that never actually blurs anything.
///
/// A real glass effect means a `BackdropFilter`, which forces the compositor
/// to allocate an offscreen buffer, read back the pixels underneath, and run a
/// two-pass gaussian blur on them — every frame the panel is on screen. On a
/// display that stays lit for hours, that is the single most expensive thing
/// this UI could do.
///
/// So the sheen is faked: a diagonal translucent-white gradient reads as light
/// catching a surface, a hairline border gives it an edge, and an optional
/// accent bloom underneath supplies the color bleed. All of it is one
/// [BoxDecoration] — cheaper to draw than a solid image, and it rasterizes
/// once rather than per frame.
///
/// Under [EffectsLevel.reduced] the gradients collapse to a flat fill; under
/// [EffectsLevel.minimal] only the hairline survives.
class GlassSurface extends StatelessWidget {
  const GlassSurface({
    super.key,
    required this.child,
    this.borderRadius = Tokens.cardRadius,
    this.padding,
    this.tint,
    this.tintStrength = 1.0,
    this.elevated = false,
    this.opaque = false,
    this.baseColor,
    this.onTap,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final EdgeInsetsGeometry? padding;

  /// Color bled behind the panel, usually taken from the face it represents
  /// so each card carries its own subject's hue.
  final Color? tint;
  final double tintStrength;

  /// Raises contrast for surfaces that sit on top of other surfaces.
  final bool elevated;

  /// Whether the panel gets a solid base rather than only a sheen.
  ///
  /// Off by default, because most of this app's surfaces are meant to be seen
  /// through: a settings card sits on the ambient backdrop, and the tab bar has
  /// a real blur behind it. Two places need the opposite, and for the same
  /// reason — they sit directly on a clock face rather than on a background:
  ///
  /// - the **media transport**, which is unreadable with a clock showing
  ///   through the middle of it,
  /// - the **ambient widget tiles**, whose colour the user picks and therefore
  ///   has to be able to see. A 20% bloom in one corner is not a tile colour,
  ///   and at anything below full effects there was no bloom at all — which is
  ///   what made the picker look broken rather than subtle.
  ///
  /// The base stays dark whatever the tint: this is drawn on an OLED panel that
  /// stays lit for hours, so the colour is carried by blending [tint] *into*
  /// a near-black surface rather than by lighting one up.
  final bool opaque;

  /// An exact fill for an [opaque] panel, used instead of blending [tint] into
  /// the app's own surface colour.
  ///
  /// The blend is right when the tint is an accent — a bright teal at a fifth
  /// strength is a tinted tile. It is wrong when the caller has already worked
  /// out the colour the surface should *be*, because blending a dark colour
  /// into a dark colour barely moves it. The media transport, whose panel is
  /// read out of the album cover, is that case.
  ///
  /// Ignored unless [opaque] is set, and ignored at [EffectsLevel.minimal],
  /// which keeps its true black regardless.
  final Color? baseColor;

  final VoidCallback? onTap;

  /// How much of [tint] the opaque base carries. Enough to name the colour
  /// across a dark room, not enough to fight the content on top of it.
  static const double _baseTint = 0.22;

  @override
  Widget build(BuildContext context) {
    final level = EffectsScope.of(context);
    final tintColor = tint ?? Tokens.accent;

    Widget surface = DecoratedBox(
      decoration: _decoration(level, tintColor),
      child: Padding(padding: padding ?? EdgeInsets.zero, child: child),
    );

    if (level.allowsGlass && tint != null) {
      // Nested rather than stacked. A Stack hands *loose* constraints to its
      // non-positioned children even when the Stack itself is tightly
      // constrained, so layering the bloom that way would make the whole
      // panel shrink-wrap its content instead of filling its slot.
      // DecoratedBox forwards constraints untouched, so nesting keeps the
      // sizing behaviour of a plain container.
      surface = DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: borderRadius,
          gradient: RadialGradient(
            center: const Alignment(-0.7, -0.9),
            radius: 1.4,
            colors: [
              tintColor.withValues(alpha: 0.20 * tintStrength),
              tintColor.withValues(alpha: 0.0),
            ],
          ),
        ),
        child: surface,
      );
    }

    // Outermost of the three, so the sheen and the bloom both sit on top of it
    // and nothing behind the panel shows through.
    final base = _baseColor(level, tintColor);
    if (base != null) {
      surface = DecoratedBox(
        decoration: BoxDecoration(borderRadius: borderRadius, color: base),
        child: surface,
      );
    }

    if (onTap != null) {
      surface = _PressableSurface(
        onTap: onTap!,
        borderRadius: borderRadius,
        child: surface,
      );
    }

    return ClipRRect(borderRadius: borderRadius, child: surface);
  }

  /// The solid fill behind an [opaque] panel, or null when the panel is meant
  /// to be seen through.
  ///
  /// One layer owns the fill, which is why [_decoration] stops painting its own
  /// as soon as this returns something: a `BoxDecoration` given both a `color`
  /// and a `gradient` builds a single `Paint` and the shader wins, so the two
  /// cannot be stacked inside one decoration however much it looks like they
  /// can.
  Color? _baseColor(EffectsLevel level, Color tintColor) {
    if (!opaque) return null;

    // Minimal keeps its true black even here: switching those pixels off is
    // the entire point of the level, and a tinted fill would light every one
    // of them. The chosen colour shows in the hairline instead.
    if (level == EffectsLevel.minimal) return Tokens.ambientBlack;

    // The caller already knows what colour the surface should be.
    if (baseColor != null) return baseColor;

    final under = elevated ? Tokens.surfaceRaised : Tokens.surface;
    if (tint == null) return under;
    return Color.alphaBlend(
      tintColor.withValues(alpha: _baseTint * tintStrength),
      under,
    );
  }

  BoxDecoration _decoration(EffectsLevel level, Color tintColor) {
    final border = Border.all(
      color: opaque && tint != null && level == EffectsLevel.minimal
          ? tintColor.withValues(alpha: 0.55)
          : (elevated ? Tokens.hairlineStrong : Tokens.hairline),
      width: 1,
    );

    // Left to the base layer when there is one.
    final fill = opaque
        ? null
        : (elevated ? Tokens.surfaceRaised : Tokens.surface);

    return switch (level) {
      EffectsLevel.full => BoxDecoration(
        borderRadius: borderRadius,
        border: border,
        // Translucent whatever is underneath, so the sheen still reads as light
        // catching a surface rather than as a grey band across it.
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            const Color(0xFFFFFFFF).withValues(alpha: elevated ? 0.10 : 0.07),
            const Color(0xFFFFFFFF).withValues(alpha: 0.025),
            const Color(0xFFFFFFFF).withValues(alpha: elevated ? 0.055 : 0.04),
          ],
          stops: const [0.0, 0.55, 1.0],
        ),
      ),
      EffectsLevel.reduced => BoxDecoration(
        borderRadius: borderRadius,
        border: border,
        color: fill,
      ),
      EffectsLevel.minimal => BoxDecoration(
        borderRadius: borderRadius,
        border: border,
        color: opaque ? null : Tokens.ambientBlack,
      ),
    };
  }
}

/// Press feedback without an ink ripple.
///
/// Material's ripple animates for ~400 ms and repaints a growing circle every
/// frame. A scale-and-dim on the already-composited layer costs one property
/// animation and reads as more precise besides.
class _PressableSurface extends StatefulWidget {
  const _PressableSurface({
    required this.child,
    required this.onTap,
    required this.borderRadius,
  });

  final Widget child;
  final VoidCallback onTap;
  final BorderRadius borderRadius;

  @override
  State<_PressableSurface> createState() => _PressableSurfaceState();
}

class _PressableSurfaceState extends State<_PressableSurface> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _pressed ? 0.975 : 1.0,
        duration: Tokens.motionFast,
        curve: Tokens.motionCurve,
        child: widget.child,
      ),
    );
  }
}

/// Wide-tracked uppercase section label.
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: Tokens.spaceSm),
      child: Row(
        children: [
          Expanded(child: Text(text.toUpperCase(), style: Tokens.overline)),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

/// Full-bleed ambient bloom used behind screen content.
///
/// One radial gradient over the whole viewport, painted below everything and
/// never animated. It supplies the sense of a lit room that the flat palette
/// would otherwise lack, for the cost of a single shader.
class AmbientBackdrop extends StatelessWidget {
  const AmbientBackdrop({
    super.key,
    required this.child,
    this.tint,
    this.alignment = const Alignment(-0.6, -0.85),
  });

  final Widget child;
  final Color? tint;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    final level = EffectsScope.of(context);
    if (!level.allowsGradients) {
      return ColoredBox(color: Tokens.ambientBlack, child: child);
    }

    final tintColor = tint ?? Tokens.accent;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Tokens.base,
        gradient: RadialGradient(
          center: alignment,
          radius: 1.25,
          colors: [
            tintColor.withValues(alpha: level.allowsGlass ? 0.13 : 0.06),
            tintColor.withValues(alpha: 0.02),
            const Color(0x00000000),
          ],
          stops: const [0.0, 0.4, 1.0],
        ),
      ),
      child: child,
    );
  }
}
