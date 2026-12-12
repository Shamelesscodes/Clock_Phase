import 'dart:collection';
import 'dart:math' as math;
import 'dart:ui' as ui show Image;

import 'package:flutter/animation.dart' show Cubic, Curves;
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
// intl exports its own bidi `TextDirection`, which would shadow dart:ui's.
import 'package:intl/intl.dart' hide TextDirection;

import '../domain/app_settings.dart';
import '../domain/clock_element.dart';
import '../domain/clock_face.dart';
import '../domain/element_schema.dart';
import '../domain/evaluation_context.dart';
import '../domain/expression_evaluator.dart';
import 'element_animator.dart';
import 'face_image_cache.dart';
import 'shape_paths.dart';

/// Live values a face needs that are not derivable from the design itself.
@immutable
class ClockSnapshot {
  const ClockSnapshot({
    required this.now,
    this.batteryPercent,
    this.isCharging = false,
    this.durationHour,
    this.fixedTime = false,
  });

  final DateTime now;
  final int? batteryPercent;
  final bool isCharging;

  /// Leading duration field, which can exceed the range of a civil hour.
  final int? durationHour;
  final bool fixedTime;

  /// Preview and thumbnail rendering uses a fixed, flattering time rather
  /// than the real one, so cards read as design samples.
  static ClockSnapshot preview() =>
      ClockSnapshot(now: DateTime(2024, 1, 9, 9, 41, 0), batteryPercent: 87);

  @override
  bool operator ==(Object other) =>
      other is ClockSnapshot &&
      other.now == now &&
      other.durationHour == durationHour &&
      other.fixedTime == fixedTime &&
      other.batteryPercent == batteryPercent &&
      other.isCharging == isCharging;

  @override
  int get hashCode =>
      Object.hash(now, batteryPercent, isCharging, durationHour, fixedTime);
}

/// Presentation knobs applied on top of a face's own design.
@immutable
class FaceRenderOptions {
  const FaceRenderOptions({
    this.sizeScale = 1.0,
    this.is24Hour = true,
    this.effects = EffectsLevel.full,
    this.luminance = 1.0,
    this.nightTint = 0.0,
    this.animationsPaused = false,
    this.inkOverride,
  });

  /// Multiplier on top of the automatic canvas-relative scaling. The ambient
  /// screen pushes this above 1 so a face designed for a portrait phone reads
  /// correctly from across a room.
  final double sizeScale;

  final bool is24Hour;
  final EffectsLevel effects;

  /// Software luminance factor, 0–1. Distinct from backlight: on OLED,
  /// driving a pixel darker draws less current, so this is a real saving
  /// rather than a simulated one.
  final double luminance;

  /// Warm-tint strength, 0–1. Suppresses the blue and green sub-pixels,
  /// which is both easier on dark-adapted eyes and cheaper to light.
  final double nightTint;

  /// Whether the device is running on battery, as far as animations are
  /// concerned.
  ///
  /// Only elements whose animation sets `pauseOnBattery` are affected — this
  /// is the power *state*, not a global off switch, and it is the face author
  /// who decides which of their animations are worth the current. The ambient
  /// screen is the only surface that sets it; the editor always previews
  /// motion, or the flag would be an invisible control.
  final bool animationsPaused;

  /// Recolours every glyph on the face, or null to leave each element the
  /// colour its author chose.
  ///
  /// Type only — the digits, the date, a label, the battery readout. Shapes,
  /// hands and dot scales keep their own colours, because a face's geometry is
  /// its design in a way its ink is not: a red bar behind white numerals is
  /// the drawing, and recolouring both would flatten it to nothing.
  ///
  /// The element's own alpha survives, so a numeral the author set at 40% is
  /// still at 40% in the new colour and the design's depth is preserved.
  final int? inkOverride;

  static const FaceRenderOptions preview = FaceRenderOptions();

  /// The colour type should actually be drawn in.
  ///
  /// Applied before [transform], so the user's choice is dimmed and warmed by
  /// ambient exactly as an authored colour would be — the override picks the
  /// hue, it does not escape the night tint.
  Color ink(Color authored) {
    final override = inkOverride;
    if (override == null) return authored;
    return Color(override).withValues(alpha: authored.a);
  }

  /// The same options with [sizeScale] multiplied by [factor].
  ///
  /// Every other field is presentation the host has already decided; only how
  /// large the face is drawn depends on how much room the host is giving it,
  /// and that is a per-surface answer rather than a per-screen one.
  FaceRenderOptions scaled(double factor) => FaceRenderOptions(
    sizeScale: sizeScale * factor,
    is24Hour: is24Hour,
    effects: effects,
    luminance: luminance,
    nightTint: nightTint,
    animationsPaused: animationsPaused,
    inkOverride: inkOverride,
  );

  @override
  bool operator ==(Object other) =>
      other is FaceRenderOptions &&
      other.sizeScale == sizeScale &&
      other.is24Hour == is24Hour &&
      other.effects == effects &&
      other.luminance == luminance &&
      other.nightTint == nightTint &&
      other.animationsPaused == animationsPaused &&
      other.inkOverride == inkOverride;

  @override
  int get hashCode => Object.hash(
    sizeScale,
    is24Hour,
    effects,
    luminance,
    nightTint,
    animationsPaused,
    inkOverride,
  );

  /// Applies luminance and night tint to any color the face wants to paint.
  ///
  /// Both are channel arithmetic — no `saveLayer`, no color filter layer, no
  /// extra compositing pass. That is deliberate: the obvious implementation
  /// (wrapping the subtree in a `ColorFiltered`) would force an offscreen
  /// buffer for the whole display on every repaint.
  Color transform(Color input) {
    var r = input.r;
    var g = input.g;
    var b = input.b;

    if (nightTint > 0) {
      g *= 1.0 - (0.45 * nightTint);
      b *= 1.0 - (0.80 * nightTint);
    }
    if (luminance < 1.0) {
      r *= luminance;
      g *= luminance;
      b *= luminance;
    }
    if (r == input.r && g == input.g && b == input.b) return input;
    return Color.from(alpha: input.a, red: r, green: g, blue: b);
  }
}

/// Reference canvas width in logical pixels that `fontSizeSp` values were
/// authored against. Scaling everything off the canvas's shorter side against
/// this constant is what lets one design render identically as a 150 px
/// thumbnail and a full landscape display.
const double _referenceShortSide = 360.0;

// ── Background ──────────────────────────────────────────────────────────────

/// Paints only the canvas backdrop. Kept as its own painter behind its own
/// [RepaintBoundary] so gradient shaders are rasterized once per face and
/// never re-run on a clock tick.
class FaceBackgroundPainter extends CustomPainter {
  const FaceBackgroundPainter({
    required this.background,
    required this.options,
    this.image,
  });

  final ClockBackground background;
  final FaceRenderOptions options;

  /// The decoded photograph for an [ImageBackground], once it has loaded.
  ///
  /// A painter cannot wait for a file, so the host resolves this and hands it
  /// over; until then the canvas colour is painted alone. That is also what a
  /// face whose image went missing looks like, deliberately — the two cases
  /// are indistinguishable and neither is an error worth showing at 3am.
  final ui.Image? image;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;

    // Minimal mode ignores the design's backdrop entirely: a true-black
    // canvas means those pixels are switched off on an OLED panel. A
    // photograph is the most expensive backdrop there is, so this matters
    // most precisely when there is one.
    if (options.effects == EffectsLevel.minimal) {
      canvas.drawRect(rect, Paint()..color = const Color(0xFF000000));
      return;
    }

    switch (background) {
      case SolidBackground(:final color):
        canvas.drawRect(rect, Paint()..color = options.transform(Color(color)));

      case LinearGradientBackground(:final colors):
        final shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [for (final c in colors) options.transform(Color(c))],
        ).createShader(rect);
        canvas.drawRect(rect, Paint()..shader = shader);

      case ImageBackground(
        :final fit,
        :final opacity,
        :final overlayColor,
        :final overlayOpacity,
        :final canvasColor,
      ):
        canvas.drawRect(
          rect,
          Paint()..color = options.transform(Color(canvasColor)),
        );

        final photo = image;
        if (photo != null && opacity > 0) {
          canvas.save();
          canvas.clipRect(rect);
          canvas.drawImageRect(
            photo,
            Rect.fromLTWH(
              0,
              0,
              photo.width.toDouble(),
              photo.height.toDouble(),
            ),
            _fitRect(fit, photo, size),
            Paint()
              ..filterQuality = FilterQuality.medium
              // Dimming and the night tint apply to a photograph exactly as
              // they do to everything else the face draws. A picture that
              // ignored them would be the one bright rectangle on a display
              // the user asked to be dark.
              ..colorFilter = ColorFilter.mode(
                options
                    .transform(const Color(0xFFFFFFFF))
                    .withValues(alpha: opacity),
                BlendMode.modulate,
              ),
          );
          canvas.restore();
        }

        // The scrim goes on whether or not the photograph loaded, so type
        // laid out against it does not shift in contrast as the image arrives.
        if (overlayOpacity > 0) {
          canvas.drawRect(
            rect,
            Paint()
              ..color = options
                  .transform(Color(overlayColor))
                  .withValues(alpha: overlayOpacity),
          );
        }

      case RadialGlowBackground(
        :final canvasColor,
        :final surfaceColor,
        :final accentGlow,
      ):
        canvas.drawRect(
          rect,
          Paint()..color = options.transform(Color(canvasColor)),
        );

        // A soft lift toward the surface colour in the middle of the canvas.
        //
        // This used to paint the surface colour at full alpha over a 0.95
        // radius, which covered essentially the whole canvas — so changing
        // `canvasColor` in the editor did nothing visible and the control
        // looked broken. Capping the centre alpha keeps the depth effect
        // while letting the canvas colour genuinely read through.
        final surface = options.transform(Color(surfaceColor));
        canvas.drawRect(
          rect,
          Paint()
            ..shader = RadialGradient(
              center: const Alignment(0, -0.25),
              radius: 0.85,
              colors: [
                surface.withValues(alpha: 0.72),
                surface.withValues(alpha: 0.30),
                surface.withValues(alpha: 0.0),
              ],
              stops: const [0.0, 0.55, 1.0],
            ).createShader(rect),
        );

        if (options.effects.allowsGradients) {
          final glow = options.transform(Color(accentGlow));
          canvas.drawRect(
            rect,
            Paint()
              ..shader = RadialGradient(
                center: const Alignment(-0.55, -0.75),
                radius: 1.1,
                colors: [
                  glow.withValues(alpha: 0.16),
                  glow.withValues(alpha: 0.04),
                  glow.withValues(alpha: 0.0),
                ],
                stops: const [0.0, 0.35, 1.0],
              ).createShader(rect),
          );
        }
    }
  }

  /// Where a photograph of [photo]'s proportions lands on a [size] canvas.
  static Rect _fitRect(ImageFitMode fit, ui.Image photo, Size size) {
    if (fit == ImageFitMode.stretch) return Offset.zero & size;

    final imageAspect = photo.width / photo.height;
    final canvasAspect = size.width / size.height;
    // Cover takes the larger scale and lets the overflow be clipped; contain
    // takes the smaller and leaves the canvas colour showing at the edges.
    final matchWidth = fit == ImageFitMode.cover
        ? imageAspect < canvasAspect
        : imageAspect > canvasAspect;

    final width = matchWidth ? size.width : size.height * imageAspect;
    final height = matchWidth ? size.width / imageAspect : size.height;
    return Rect.fromCenter(
      center: size.center(Offset.zero),
      width: width,
      height: height,
    );
  }

  @override
  bool shouldRepaint(FaceBackgroundPainter old) =>
      old.background != background ||
      old.options != options ||
      !identical(old.image, image);
}

// ── Elements ────────────────────────────────────────────────────────────────

/// Paints every element of a face, in list order.
///
/// All elements share one painter rather than being split into "static" and
/// "live" layers. Splitting would break z-order — a decorative ring authored
/// above the time would sink behind it — and buys nothing in the default
/// configuration, where this painter runs once per minute. Faces that opt into
/// a seconds display pay 1 Hz here, which the settings screen is explicit about.
class FaceElementsPainter extends CustomPainter {
  const FaceElementsPainter({
    required this.face,
    required this.snapshot,
    required this.options,
    this.animationClock,
    this.previousSnapshot,
    this.sinceChange,
    Listenable? repaint,
  }) : super(repaint: repaint ?? animationClock);

  final ClockFace face;
  final ClockSnapshot snapshot;
  final FaceRenderOptions options;

  /// What the face showed before the time last changed, for elements with a
  /// [TimeTransition] to animate away from.
  final ClockSnapshot? previousSnapshot;

  /// Milliseconds since [previousSnapshot] gave way to [snapshot], while a
  /// transition is in flight. Infinite — or null, on a surface that never
  /// transitions — means at rest.
  ///
  /// Owned by the host because a painter keeps no state between frames: the
  /// host knows when the time moved, the painter only knows what it is now.
  final ValueListenable<double>? sinceChange;

  /// Seconds elapsed since the host started animating, or null on a surface
  /// that does not animate at all.
  ///
  /// Passed to `CustomPainter.repaint` as well as read during paint, which is
  /// the whole trick: a frame of animation repaints this painter without
  /// rebuilding a single widget. Driving it through `setState` instead would
  /// rebuild the element tree — and the background painter with it — sixty
  /// times a second to change a number that only the canvas reads.
  final ValueListenable<double>? animationClock;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final scale = (size.shortestSide / _referenceShortSide) * options.sizeScale;
    final elapsed = animationClock?.value ?? 0.0;

    // Built at most once per frame, and only if some element on the face
    // actually binds a property — an unbound face never pays for it.
    EvaluationContext? evalContext;

    for (final rawElement in face.elements) {
      ClockElement element = rawElement;

      if (rawElement.propertyBindings.isNotEmpty) {
        final ctx = evalContext ??= EvaluationContext(
          snapshot: snapshot,
          frameTime: animationClock != null && !snapshot.fixedTime
              ? DateTime.now()
              : null,
          // Lets a face read its own aspect and lay itself out accordingly,
          // which is the only way one design can suit both a landscape dock
          // and an upright phone.
          canvas: size,
          // The same number the text styles below are built with, so a shape
          // can be sized against the type it surrounds rather than guessing.
          textScale: scale,
          is24Hour: options.is24Hour,
          variables: face.variables,
        );
        // Checked before the rest is resolved: an element bound out of sight
        // should not cost the evaluation of its other properties.
        if (_bind(rawElement, 'visible', ctx, rawElement.visible ? 1.0 : 0.0) <=
            0.0) {
          continue;
        }
        element = _resolveBindings(rawElement, ctx);
      } else if (!rawElement.visible) {
        continue;
      }

      if (element.opacity <= 0.0) continue;
      final origin = Offset(
        element.xRatio * size.width,
        element.yRatio * size.height,
      );

      final motion = _sample(element, elapsed);

      // Opacity is folded in by rebuilding the element rather than threaded
      // through every paint method: `resolvedColor`, the gradient stops, the
      // per-digit tints and the analog hands all derive their alpha from it,
      // and there is exactly one place that is true.
      final target = motion.opacityFactor == 1.0
          ? element
          : element.copyBase(opacity: element.opacity * motion.opacityFactor);

      final hasElementTransform =
          (target is ShapeElement &&
              (target.rotation != 0.0 ||
                  target.scaleX != 1.0 ||
                  target.scaleY != 1.0)) ||
          (target is TimeElement && target.scaleX != 1.0);
      final transformed = motion.transformsGeometry || hasElementTransform;

      if (transformed) {
        canvas.save();
        // Rotate and scale about the element's own origin, so an animated
        // or transformed element stays where the author put it.
        canvas.translate(origin.dx, origin.dy);
        if (motion.rotationTurns != 0.0) {
          canvas.rotate(motion.rotationTurns * 2 * math.pi);
        }
        if (motion.scale != 1.0) canvas.scale(motion.scale);
        if (target is ShapeElement) {
          if (target.rotation != 0.0) {
            canvas.rotate(target.rotation * math.pi / 180.0);
          }
          if (target.scaleX != 1.0 || target.scaleY != 1.0) {
            canvas.scale(target.scaleX, target.scaleY);
          }
        }
        if (target is TimeElement && target.scaleX != 1.0) {
          canvas.scale(target.scaleX, 1.0);
        }
        canvas.translate(-origin.dx, -origin.dy);
      }

      switch (target) {
        case TimeElement():
          _paintTime(canvas, target, origin, size, scale, motion);
        case DateElement():
          _paintDate(canvas, target, origin, scale);
        case TextElement():
          _paintText(canvas, target, origin, scale, motion);
        case BatteryElement():
          _paintBattery(canvas, target, origin, scale);
        case ShapeElement():
          _paintShape(canvas, target, origin, size, scale);
        case AnalogHandsElement():
          _paintAnalog(canvas, target, origin, size, scale);
        case DotScaleElement():
          _paintDotScale(canvas, target, origin, size);
      }

      if (transformed) canvas.restore();
    }
  }

  // ── property bindings ─────────────────────────────────────────────────

  /// Evaluates the expression bound to [property], or [fallback] when the
  /// element does not bind it — or binds something that does not evaluate.
  ///
  /// A binding that fails falls back to the authored value rather than to
  /// zero. A typo in an expression should leave the element where its author
  /// put it, not collapse it into the top-left corner.
  static double _bind(
    ClockElement element,
    String property,
    EvaluationContext context,
    double fallback,
  ) {
    final expression = element.propertyBindings[property];
    if (expression == null) return fallback;
    return ExpressionEvaluator.evaluate(expression, context) ?? fallback;
  }

  /// Rebuilds [raw] with every bound property resolved for this frame.
  ///
  /// Which properties a type applies is its schema's answer, not this
  /// painter's: the same table the codec reads the bindings with. Text content
  /// and colours are not among them — the expression language returns a
  /// number.
  static ClockElement _resolveBindings(
    ClockElement raw,
    EvaluationContext ctx,
  ) => ElementSchema.of(raw.kind).resolveBindings(
    raw,
    (expression) => ExpressionEvaluator.evaluate(expression, ctx),
  );

  /// Evaluates [element]'s animation for this frame, or [AnimationSample.rest]
  /// if it has none — or is not allowed one.
  ///
  /// Three separate gates, each meaning something different: no clock means a
  /// deliberately static surface (a thumbnail); minimal effects means the user
  /// has asked the app not to spend power on motion at all; and
  /// `animationsPaused` means the device is on battery and *this* animation
  /// asked to yield when it is.
  AnimationSample _sample(ClockElement element, double elapsed) {
    final animation = element.animation;
    if (animation == null || animationClock == null) {
      return AnimationSample.rest;
    }
    if (!options.effects.allowsAnimation) return AnimationSample.rest;
    if (options.animationsPaused && animation.pauseOnBattery) {
      return AnimationSample.rest;
    }
    return sampleAnimation(animation, elapsed);
  }

  /// Applies a pulse to an element's glow radius.
  ///
  /// An element with no glow of its own gets the sample's floor to pulse, so
  /// attaching `PULSE_GLOW` to a plain text element does something visible
  /// rather than multiplying zero.
  static double _animatedGlow(double authored, AnimationSample motion) {
    if (motion.glowFloorDp == 0.0) return authored * motion.glowFactor;
    return (authored > 0 ? authored : motion.glowFloorDp) * motion.glowFactor;
  }

  // ── text-family elements ──────────────────────────────────────────────

  void _paintTime(
    Canvas canvas,
    TimeElement e,
    Offset origin,
    Size size,
    double scale,
    AnimationSample motion,
  ) {
    // The element decides 12 vs 24 hour; the app-wide preference is only the
    // fallback for elements set to follow the system.
    final pattern = e.resolvePattern(systemIs24Hour: options.is24Hour);
    final text = e.selectGlyph(_formatTime(pattern, snapshot));
    final change = _changeInFlight(e, pattern, text);

    final color = options.transform(options.ink(e.resolvedColor));

    if (e.hasCell) {
      _paintCellTime(canvas, e, origin, size, text, color, change);
      return;
    }

    final style = _textStyle(
      family: e.fontFamily,
      weight: e.fontWeight,
      sizeSp: e.fontSizeSp,
      scale: scale,
      color: color,
      letterSpacing: e.letterSpacing * scale,
    );

    final perGlyph = e.digitColors.isNotEmpty;
    final glowRadius = _animatedGlow(e.glowRadius, motion) * scale;

    // One reading of the element, drawn where it rests. That is all an
    // unanimated time element is, and each half of a transition.
    void draw(String value) {
      final painter = perGlyph
          ? _multiColorPainter(value, style, e.digitColors, e.opacity)
          : _cachedPainter(value, style);

      _drawAligned(
        canvas,
        painter,
        origin,
        e.align,
        glowRadius: glowRadius,
        glowColor: perGlyph
            ? options.transform(Color(e.digitColors.first))
            : color,
        // Per-glyph colours and a gradient are mutually exclusive fills; the
        // explicit digit colours win because they are the more specific
        // choice.
        gradient: perGlyph ? null : e,
        style: style,
        text: value,
      );

      // A per-glyph painter is laid out fresh every frame and never enters
      // the shared cache, so nothing else will release the paragraph it owns.
      // Left undisposed this is a native-memory leak that grows for as long
      // as an animated multi-colour face is on screen.
      if (perGlyph) painter.dispose();
    }

    if (change == null) {
      draw(text);
      return;
    }

    // Without a cell, the transition's window is the text's own line box —
    // wide enough for whichever reading is wider, with room for its glow — and
    // a flip hinges on the middle of the figures' ink, where a card showing
    // them would split.
    final (previous, t) = change;
    final now = _lineBox(text, style, origin, e.align);
    final before = _lineBox(previous, style, origin, e.align);
    final cap = (_capHeights[style.fontFamily] ?? 0.7) * style.fontSize!;
    _paintTransition(
      canvas,
      e.transition,
      region: now.box.expandToInclude(before.box).inflate(glowRadius),
      hinge: now.box.top + now.baseline - cap / 2,
      t: t,
      drawOld: () => draw(previous),
      drawNew: () => draw(text),
    );
  }

  /// Where [text] rests when drawn at [origin], and its baseline within that.
  ({Rect box, double baseline}) _lineBox(
    String text,
    TextStyle style,
    Offset origin,
    ElementAlignment align,
  ) {
    final painter = _cachedPainter(text, style);
    final dx = switch (align) {
      ElementAlignment.start => 0.0,
      ElementAlignment.center => -painter.width / 2,
      ElementAlignment.end => -painter.width,
    };
    return (
      box: Rect.fromLTWH(
        origin.dx + dx,
        origin.dy - painter.height / 2,
        painter.width,
        painter.height,
      ),
      baseline: painter.computeDistanceToActualBaseline(
        TextBaseline.alphabetic,
      ),
    );
  }

  /// A time readout fitted to its own cell: sized so round figures overrun
  /// the cell, centred on the figure's ink, and clipped at the cell's edges.
  ///
  /// Flat colour only. Glow would be clipped into a hard-edged box, and
  /// per-glyph tints mean nothing to an element that shows one glyph.
  void _paintCellTime(
    Canvas canvas,
    TimeElement e,
    Offset origin,
    Size size,
    String text,
    Color color,
    (String, double)? change,
  ) {
    final cell = Rect.fromCenter(
      center: origin,
      width: e.cellWidthRatio * size.width,
      height: e.cellHeightRatio * size.height,
    );
    if (cell.isEmpty) return;

    final figure = _figureMetrics(
      _resolveFamily(e.fontFamily),
      _resolveWeight(e.fontWeight),
    );
    // Not multiplied by the face-size preference: the cell is already all of
    // the room the element has, so larger type would only be cropped harder.
    final fontSize = math.max(
      1.0,
      math.min(
        e.cellOverrun * cell.width / figure.advance,
        e.cellFill * cell.height / figure.cap,
      ),
    );
    final style = _textStyle(
      family: e.fontFamily,
      weight: e.fontWeight,
      sizeSp: e.fontSizeSp,
      scale: 1.0,
      color: color,
      fontSize: fontSize,
    );

    canvas.save();
    canvas.clipRect(cell);
    if (change == null) {
      _paintFigure(canvas, text, style, cell, figure);
    } else {
      final (previous, t) = change;
      _paintTransition(
        canvas,
        e.transition,
        region: cell,
        // Figures are centred on their ink, so the cell's middle is theirs.
        hinge: cell.center.dy,
        t: t,
        drawOld: () => _paintFigure(canvas, previous, style, cell, figure),
        drawNew: () => _paintFigure(canvas, text, style, cell, figure),
      );
    }
    canvas.restore();
  }

  /// The text [e] is changing away from and how far through the change it
  /// is, or null when nothing is in flight for this element.
  (String, double)? _changeInFlight(
    TimeElement e,
    String pattern,
    String text,
  ) {
    if (e.transition == TimeTransition.none) return null;
    if (!options.effects.allowsAnimation) return null;
    final previous = previousSnapshot;
    final since = sinceChange?.value;
    if (previous == null || since == null || !since.isFinite) return null;

    final t = since / e.transitionDurationMs;
    if (t >= 1.0) return null;

    final before = e.selectGlyph(_formatTime(pattern, previous));
    // Only text that actually changed moves. At 21:39 -> 21:40 both minute
    // digits of Column Face drop and the hours hold still, which is the whole
    // reason each of its digits is its own element.
    if (before == text) return null;
    return (before, t < 0 ? 0.0 : t);
  }

  /// One frame of a change from [drawOld] to [drawNew] within [region].
  ///
  /// Both callbacks draw their reading exactly where it rests. Every movement
  /// here is a clip or a transform around them, so one implementation serves
  /// a fitted cell and a free-standing readout alike — gradient, per-digit
  /// colours, glow and all.
  void _paintTransition(
    Canvas canvas,
    TimeTransition kind, {
    required Rect region,
    required double hinge,
    required double t,
    required VoidCallback drawOld,
    required VoidCallback drawNew,
  }) {
    switch (kind) {
      case TimeTransition.none:
        drawNew();

      case TimeTransition.drop:
        // One strip, two frames: the old reading sits exactly one window
        // below the new one, so they travel together.
        final dy = dropOffset(t) * region.height;
        canvas.save();
        canvas.clipRect(region);
        _shifted(canvas, dy + region.height, drawOld);
        _shifted(canvas, dy, drawNew);
        canvas.restore();

      case TimeTransition.fade:
        final k = Curves.easeInOut.transform(t);
        // Glow reaches past the window, so the layers get room for it.
        final layer = region.inflate(region.shortestSide);
        _faded(canvas, layer, 1.0 - k, drawOld);
        _faded(canvas, layer, k, drawNew);

      case TimeTransition.flip:
        _flip(canvas, region, hinge, t, drawOld, drawNew);
    }
  }

  /// A split-flap card turning over at [hinge]: the old top half folds down
  /// onto the hinge, then the new bottom half folds down from it.
  ///
  /// There is no card behind the figures to hide what a flap covers, so the
  /// covering is done with clips: the part a flap has not reached shows
  /// through, and the part it has is cut away.
  void _flip(
    Canvas canvas,
    Rect region,
    double hinge,
    double t,
    VoidCallback drawOld,
    VoidCallback drawNew,
  ) {
    // A flap falls, so it gathers speed all the way over.
    final angle = Curves.easeIn.transform(t) * math.pi;
    final squash = math.cos(angle).abs();
    final l = region.left;
    final r = region.right;

    if (angle < math.pi / 2) {
      final edge = hinge - (hinge - region.top) * squash;
      _clipped(canvas, Rect.fromLTRB(l, region.top, r, edge), drawNew);
      _clipped(canvas, Rect.fromLTRB(l, hinge, r, region.bottom), drawOld);
      _flap(canvas, Rect.fromLTRB(l, edge, r, hinge), hinge, squash, drawOld);
    } else {
      final edge = hinge + (region.bottom - hinge) * squash;
      _clipped(canvas, Rect.fromLTRB(l, region.top, r, hinge), drawNew);
      _clipped(canvas, Rect.fromLTRB(l, edge, r, region.bottom), drawOld);
      _flap(canvas, Rect.fromLTRB(l, hinge, r, edge), hinge, squash, drawNew);
    }
  }

  /// One half of a reading, squashed toward [hinge] and cut to [window].
  void _flap(
    Canvas canvas,
    Rect window,
    double hinge,
    double squash,
    VoidCallback draw,
  ) {
    // Edge-on, a flap is a line: nothing to draw, and a zero scale is a
    // singular transform best not handed to the rasterizer.
    if (squash < 0.01 || window.isEmpty) return;
    canvas.save();
    canvas.clipRect(window);
    // A flap turning away catches less light. Dimming it as it folds is what
    // makes a vertical squash read as a rotation.
    canvas.saveLayer(
      window,
      Paint()..color = Color.fromRGBO(0, 0, 0, 0.55 + 0.45 * squash),
    );
    canvas.translate(0, hinge);
    canvas.scale(1, squash);
    canvas.translate(0, -hinge);
    draw();
    canvas.restore();
    canvas.restore();
  }

  static void _shifted(Canvas canvas, double dy, VoidCallback draw) {
    canvas.save();
    canvas.translate(0, dy);
    draw();
    canvas.restore();
  }

  static void _clipped(Canvas canvas, Rect window, VoidCallback draw) {
    if (window.isEmpty) return;
    canvas.save();
    canvas.clipRect(window);
    draw();
    canvas.restore();
  }

  /// Draws at [alpha] through an offscreen layer, which is the only way to
  /// fade a gradient or a multi-colour reading as one object. Costly, and
  /// paid only for the few frames a fade runs.
  static void _faded(
    Canvas canvas,
    Rect bounds,
    double alpha,
    VoidCallback draw,
  ) {
    if (alpha <= 0.0) return;
    if (alpha >= 1.0) {
      draw();
      return;
    }
    canvas.saveLayer(bounds, Paint()..color = Color.fromRGBO(0, 0, 0, alpha));
    draw();
    canvas.restore();
  }

  /// Draws [text] centred in [cell] on its ink rather than its line box.
  ///
  /// A line box carries the descender below the baseline, so centring it puts
  /// a figure — which has no descender — visibly high. At type this large that
  /// error is tens of pixels.
  void _paintFigure(
    Canvas canvas,
    String text,
    TextStyle style,
    Rect cell,
    _FigureMetrics figure,
  ) {
    if (text.isEmpty) return;
    final painter = _cachedPainter(text, style);
    final baseline = painter.computeDistanceToActualBaseline(
      TextBaseline.alphabetic,
    );
    final inkCentre = baseline - figure.cap * style.fontSize! / 2;
    painter.paint(
      canvas,
      Offset(cell.center.dx - painter.width / 2, cell.center.dy - inkCentre),
    );
  }

  void _paintDate(Canvas canvas, DateElement e, Offset origin, double scale) {
    final text = _formatDate(e.dateFormat, snapshot.now);
    final style = _textStyle(
      family: e.fontFamily,
      weight: e.fontWeight,
      sizeSp: e.fontSizeSp,
      scale: scale,
      color: options.transform(options.ink(e.resolvedColor)),
    );
    _drawAligned(
      canvas,
      _cachedPainter(text, style),
      origin,
      e.align,
      gradient: e,
      style: style,
      text: text,
    );
  }

  void _paintText(
    Canvas canvas,
    TextElement e,
    Offset origin,
    double scale,
    AnimationSample motion,
  ) {
    if (e.text.isEmpty) return;
    final color = options.transform(options.ink(e.resolvedColor));
    final style = _textStyle(
      family: e.fontFamily,
      weight: e.fontWeight,
      sizeSp: e.fontSizeSp,
      scale: scale,
      color: color,
      letterSpacing: e.letterSpacing * scale,
    );
    _drawAligned(
      canvas,
      _cachedPainter(e.text, style),
      origin,
      e.align,
      glowRadius: _animatedGlow(e.glowRadius, motion) * scale,
      glowColor: color,
      gradient: e,
      style: style,
      text: e.text,
    );
  }

  void _paintBattery(
    Canvas canvas,
    BatteryElement e,
    Offset origin,
    double scale,
  ) {
    final percent = snapshot.batteryPercent;
    final color = options.transform(options.ink(e.resolvedColor));
    final fontSize = e.fontSizeSp * scale;

    final label = switch ((e.showPercentage, percent)) {
      (true, final int p) => '$p%',
      (true, null) => '--%',
      (false, _) => '',
    };

    final painter = label.isEmpty
        ? null
        : _cachedPainter(
            label,
            _textStyle(
              family: e.fontFamily,
              weight: e.fontWeight,
              sizeSp: e.fontSizeSp,
              scale: scale,
              color: color,
            ),
          );

    final iconWidth = e.showIcon ? fontSize * 1.5 : 0.0;
    final gap = (e.showIcon && painter != null) ? fontSize * 0.35 : 0.0;
    final totalWidth = (painter?.width ?? 0) + iconWidth + gap;

    final startX = switch (e.align) {
      ElementAlignment.start => origin.dx,
      ElementAlignment.center => origin.dx - totalWidth / 2,
      ElementAlignment.end => origin.dx - totalWidth,
    };

    var cursor = startX;
    if (e.showIcon) {
      _drawBatteryGlyph(
        canvas,
        Rect.fromLTWH(
          cursor,
          origin.dy - fontSize * 0.32,
          iconWidth,
          fontSize * 0.64,
        ),
        color,
        percent,
        snapshot.isCharging,
      );
      cursor += iconWidth + gap;
    }
    if (painter != null) {
      painter.paint(canvas, Offset(cursor, origin.dy - painter.height / 2));
    }
  }

  /// Hand-drawn battery pill. Drawn as paths rather than an icon font so the
  /// fill level can track the real charge instead of snapping to a few
  /// discrete glyphs.
  void _drawBatteryGlyph(
    Canvas canvas,
    Rect rect,
    Color color,
    int? percent,
    bool charging,
  ) {
    final stroke = math.max(1.0, rect.height * 0.09);
    final bodyWidth = rect.width * 0.86;
    final body = Rect.fromLTWH(rect.left, rect.top, bodyWidth, rect.height);
    final radius = Radius.circular(rect.height * 0.28);

    canvas.drawRRect(
      RRect.fromRectAndRadius(body.deflate(stroke / 2), radius),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..color = color.withValues(alpha: color.a * 0.55),
    );

    // Terminal nub.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          body.right + stroke * 0.6,
          rect.top + rect.height * 0.3,
          rect.width * 0.1,
          rect.height * 0.4,
        ),
        Radius.circular(stroke),
      ),
      Paint()..color = color.withValues(alpha: color.a * 0.55),
    );

    if (percent != null) {
      final inner = body.deflate(stroke * 1.8);
      final fillWidth = inner.width * (percent.clamp(0, 100) / 100);
      if (fillWidth > 0) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(inner.left, inner.top, fillWidth, inner.height),
            Radius.circular(rect.height * 0.16),
          ),
          Paint()..color = color,
        );
      }
    }

    if (charging) {
      // Lightning bolt over the cell.
      final cx = body.center.dx;
      final cy = body.center.dy;
      final h = rect.height * 0.62;
      final w = rect.height * 0.30;
      final bolt = Path()
        ..moveTo(cx + w * 0.15, cy - h / 2)
        ..lineTo(cx - w * 0.45, cy + h * 0.08)
        ..lineTo(cx - w * 0.02, cy + h * 0.08)
        ..lineTo(cx - w * 0.15, cy + h / 2)
        ..lineTo(cx + w * 0.48, cy - h * 0.1)
        ..lineTo(cx + w * 0.03, cy - h * 0.1)
        ..close();
      canvas.drawPath(
        bolt,
        Paint()..color = const Color(0xFF000000).withValues(alpha: 0.75),
      );
      canvas.drawPath(
        bolt,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke * 0.8
          ..strokeJoin = StrokeJoin.round
          ..color = color,
      );
    }
  }

  // ── geometry elements ─────────────────────────────────────────────────

  void _paintShape(
    Canvas canvas,
    ShapeElement e,
    Offset origin,
    Size size,
    double scale,
  ) {
    final baseColor = options.transform(e.resolvedColor);
    final stroke = math.max(0.5, e.strokeWidthDp * scale);
    final radius = e.radiusRatio * size.shortestSide;

    // `color` folds the element's opacity in through `resolvedColor`, but
    // `fill` and `stroke` are raw hex and do not — so without this an element
    // that names its colours the explicit way silently ignores its own
    // `opacity`, and an animation fading it out does nothing at all.
    //
    // Multiplied rather than assigned, so an eight-digit hex keeps the alpha
    // it declared instead of having it overwritten.
    final alpha = e.opacity.clamp(0.0, 1.0);
    Color? shapeColor(int? argb) {
      if (argb == null) return null;
      final raw = Color(argb);
      return options.transform(raw.withValues(alpha: raw.a * alpha));
    }

    final fillColor = shapeColor(e.fill);
    final strokeColor = shapeColor(e.stroke);

    final bounds = switch (e.shapeType) {
      ShapeType.circle ||
      ShapeType.ring ||
      ShapeType.polygon ||
      ShapeType.path => Rect.fromCenter(
        center: origin,
        width: e.widthRatio * size.width > 0
            ? e.widthRatio * size.width
            : radius * 2,
        height: e.heightRatio * size.height > 0
            ? e.heightRatio * size.height
            : radius * 2,
      ),
      ShapeType.rectangle => Rect.fromCenter(
        center: origin,
        width: e.widthRatio * size.width,
        height: e.heightRatio * size.height,
      ),
      ShapeType.line => Rect.fromLTRB(
        origin.dx - (e.widthRatio * size.width) / 2,
        origin.dy - stroke,
        origin.dx + (e.widthRatio * size.width) / 2,
        origin.dy + stroke,
      ),
    };

    final Paint? fillPaint;
    final Paint? strokePaint;

    if (fillColor != null || strokeColor != null) {
      fillPaint = fillColor != null ? _fillPaint(e, bounds, fillColor) : null;
      strokePaint = strokeColor != null
          ? (_fillPaint(e, bounds, strokeColor)
              ..style = PaintingStyle.stroke
              ..strokeWidth = stroke)
          : null;
    } else {
      // Backward compatibility fallback using `color`:
      final base = _fillPaint(e, bounds, baseColor);
      if (e.shapeType == ShapeType.ring || e.shapeType == ShapeType.line) {
        fillPaint = null;
        strokePaint = base
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke;
      } else {
        fillPaint = base;
        strokePaint = null;
      }
    }

    // Clip and cut apply to every shape type, in the same unit box as a
    // polygon's points or a path's outline. A cut is carved out of the
    // drawing itself, so what shows through it is whatever is underneath.
    final region = e.clipPath.isEmpty && e.cutPath.isEmpty
        ? null
        : ShapePaths.region(e.clipPath, e.cutPath, face.paths);
    if (region != null) {
      canvas.save();
      canvas.clipPath(ShapePaths.fit(region, bounds));
    }

    // A blended shape is drawn normally into a layer of its own, and the layer
    // is blended once. Blending each draw instead lets the renderer's seams
    // show: a large fill is tessellated into triangles whose antialiased edges
    // overlap by a pixel, and where they do a DIFFERENCE is applied twice and
    // cancels — a hairline across the screen that a normal fill hides.
    final layered = e.blendMode != ShapeBlendMode.normal;
    if (layered) {
      canvas.saveLayer(
        null,
        Paint()
          ..blendMode = switch (e.blendMode) {
            ShapeBlendMode.normal => BlendMode.srcOver,
            ShapeBlendMode.multiply => BlendMode.multiply,
            ShapeBlendMode.screen => BlendMode.screen,
            ShapeBlendMode.difference => BlendMode.difference,
          },
      );
    }

    // A circle or ring short of a full turn is a pie slice or an arc, measured
    // clockwise from twelve o'clock.
    final sweep = e.sweepAngle.clamp(0.0, 360.0);
    final partial = sweep < 360.0;

    switch (e.shapeType) {
      case ShapeType.circle:
        if (sweep <= 0.0) break;
        final disc = Rect.fromCircle(center: origin, radius: radius);
        for (final paint in [?fillPaint, ?strokePaint]) {
          if (partial) {
            canvas.drawArc(
              disc,
              -math.pi / 2,
              sweep * math.pi / 180.0,
              true,
              paint,
            );
          } else {
            canvas.drawCircle(origin, radius, paint);
          }
        }

      case ShapeType.ring:
        final rPaint = strokePaint ?? fillPaint;
        if (rPaint != null && sweep > 0.0) {
          rPaint
            ..style = PaintingStyle.stroke
            ..strokeWidth = stroke;
          if (partial) {
            canvas.drawArc(
              Rect.fromCircle(center: origin, radius: radius),
              -math.pi / 2,
              sweep * math.pi / 180.0,
              false,
              rPaint,
            );
          } else {
            canvas.drawCircle(origin, radius, rPaint);
          }
        }

      case ShapeType.rectangle:
        final rrect = RRect.fromRectAndRadius(
          bounds,
          Radius.circular(
            math.min(bounds.width, bounds.height) *
                e.cornerRadiusRatio.clamp(0.0, 0.5),
          ),
        );
        if (fillPaint != null) canvas.drawRRect(rrect, fillPaint);
        if (strokePaint != null) canvas.drawRRect(rrect, strokePaint);

      case ShapeType.line:
        final half = (e.widthRatio * size.width) / 2;
        final lineP = strokePaint ?? fillPaint;
        if (lineP != null) {
          canvas.drawLine(
            Offset(origin.dx - half, origin.dy),
            Offset(origin.dx + half, origin.dy),
            lineP
              ..strokeWidth = stroke
              ..strokeCap = StrokeCap.round,
          );
        }

      case ShapeType.path:
        final unit = ShapePaths.unit(
          e.pathData,
          face.paths,
          fillRule: e.fillRule,
        );
        if (unit != null) {
          final path = ShapePaths.fit(unit, bounds);
          if (fillPaint != null) canvas.drawPath(path, fillPaint);
          if (strokePaint != null) canvas.drawPath(path, strokePaint);
        }

      case ShapeType.polygon:
        final path = Path()
          ..fillType = e.fillRule == ShapeFillRule.evenOdd
              ? PathFillType.evenOdd
              : PathFillType.nonZero;
        if (e.points.length >= 3) {
          final left = origin.dx - bounds.width / 2;
          final top = origin.dy - bounds.height / 2;
          for (var i = 0; i < e.points.length; i++) {
            final pt = e.points[i];
            final px = left + pt.$1 * bounds.width;
            final py = top + pt.$2 * bounds.height;
            if (i == 0) {
              path.moveTo(px, py);
            } else {
              path.lineTo(px, py);
            }
          }
          path.close();
        } else {
          final sides = e.polygonSides.clamp(3, 12);
          final angleStep = (math.pi * 2) / sides;
          for (var i = 0; i < sides; i++) {
            final a = -math.pi / 2 + i * angleStep;
            final px = origin.dx + radius * math.cos(a);
            final py = origin.dy + radius * math.sin(a);
            if (i == 0) {
              path.moveTo(px, py);
            } else {
              path.lineTo(px, py);
            }
          }
          path.close();
        }

        if (fillPaint != null) canvas.drawPath(path, fillPaint);
        if (strokePaint != null) canvas.drawPath(path, strokePaint);
    }

    if (layered) canvas.restore();
    if (region != null) canvas.restore();
  }

  /// Takes no `scale`: every dimension here is a ratio of the canvas, which is
  /// already the scaling, and applying the font scale on top would size the
  /// dots against a reference they were never authored in.
  void _paintDotScale(
    Canvas canvas,
    DotScaleElement e,
    Offset origin,
    Size size,
  ) {
    if (e.dotCount <= 0) return;
    final dotRadius = e.dotRadius * size.shortestSide;
    final spacing = e.dotSpacing * size.shortestSide;
    final totalSpan = (e.dotCount - 1) * spacing;

    final basePaint = Paint()
      ..color = options.transform(e.resolvedColor)
      ..style = PaintingStyle.fill;

    final activePaint = Paint()
      ..color = options.transform(
        Color(e.activeColor).withValues(alpha: e.opacity.clamp(0.0, 1.0)),
      )
      ..style = PaintingStyle.fill;

    final isHoriz = e.orientation == DotScaleOrientation.horizontal;

    final startX = switch (e.align) {
      ElementAlignment.start => origin.dx,
      ElementAlignment.center =>
        isHoriz ? origin.dx - totalSpan / 2 : origin.dx,
      ElementAlignment.end => isHoriz ? origin.dx - totalSpan : origin.dx,
    };

    final startY = switch (e.align) {
      ElementAlignment.start => origin.dy,
      ElementAlignment.center =>
        !isHoriz ? origin.dy - totalSpan / 2 : origin.dy,
      ElementAlignment.end => !isHoriz ? origin.dy - totalSpan : origin.dy,
    };

    for (var i = 0; i < e.dotCount; i++) {
      final cx = isHoriz ? startX + i * spacing : startX;
      final cy = !isHoriz ? startY + i * spacing : startY;
      final paint = (i == e.activeDotIndex) ? activePaint : basePaint;
      canvas.drawCircle(Offset(cx, cy), dotRadius, paint);
    }
  }

  void _paintAnalog(
    Canvas canvas,
    AnalogHandsElement e,
    Offset origin,
    Size size,
    double scale,
  ) {
    final radius = e.radiusRatio * size.shortestSide;
    if (radius <= 0) return;
    final stroke = math.max(1.0, e.strokeWidthDp * scale);
    final alpha = e.opacity.clamp(0.0, 1.0);

    Color tint(int argb) =>
        options.transform(Color(argb).withValues(alpha: alpha));

    if (e.showTicks) {
      final tickPaint = Paint()
        ..strokeCap = StrokeCap.round
        ..color = tint(e.color).withValues(alpha: alpha * 0.5);
      for (var i = 0; i < 12; i++) {
        final angle = (i * 30) * math.pi / 180 - math.pi / 2;
        final isMajor = i % 3 == 0;
        final inner = radius * (isMajor ? 0.86 : 0.92);
        tickPaint.strokeWidth = stroke * (isMajor ? 0.7 : 0.4);
        canvas.drawLine(
          origin + Offset(math.cos(angle) * inner, math.sin(angle) * inner),
          origin + Offset(math.cos(angle) * radius, math.sin(angle) * radius),
          tickPaint,
        );
      }
    }

    final now = snapshot.now;
    final second = now.second.toDouble();
    final minute = now.minute + second / 60.0;
    final hour = (now.hour % 12) + minute / 60.0;

    void hand(
      double turns,
      double lengthFactor,
      double widthFactor,
      Color color,
    ) {
      final angle = turns * 2 * math.pi - math.pi / 2;
      canvas.drawLine(
        origin - Offset(math.cos(angle), math.sin(angle)) * (radius * 0.12),
        origin +
            Offset(math.cos(angle), math.sin(angle)) * (radius * lengthFactor),
        Paint()
          ..strokeWidth = stroke * widthFactor
          ..strokeCap = StrokeCap.round
          ..color = color,
      );
    }

    hand(hour / 12.0, 0.52, 1.3, tint(e.hourHandColor));
    hand(minute / 60.0, 0.76, 0.9, tint(e.minuteHandColor));
    if (e.showSeconds) {
      hand(second / 60.0, 0.86, 0.4, tint(e.secondHandColor));
    }

    canvas.drawCircle(
      origin,
      stroke * 0.9,
      Paint()..color = tint(e.hourHandColor),
    );
  }

  // ── helpers ───────────────────────────────────────────────────────────

  TextStyle _textStyle({
    required ClockFontFamily family,
    required ClockFontWeight weight,
    required int sizeSp,
    required double scale,
    required Color color,
    double letterSpacing = 0.0,
    // Set by elements that are fitted to a box rather than sized in sp.
    double? fontSize,
  }) {
    final resolvedWeight = _resolveWeight(weight);
    final resolvedFamily = _resolveFamily(family);
    return TextStyle(
      color: color,
      fontSize: fontSize ?? math.max(1.0, sizeSp * scale),
      fontFamily: resolvedFamily,
      fontWeight: resolvedWeight,
      // Variable families ship as one file, so the weight has to be driven
      // through the `wght` axis — `fontWeight` alone would render every weight
      // at the font's default instance. Applied only to those families:
      // pushing an axis a static font does not have can trigger a synthesised
      // fake bold instead of the real one.
      fontVariations: _variableFamilies.contains(resolvedFamily)
          ? [FontVariation('wght', resolvedWeight.value.toDouble())]
          : null,
      letterSpacing: letterSpacing == 0 ? null : letterSpacing,
      height: 1.0,
    );
  }

  /// Ambient bloom behind a text run.
  ///
  /// The obvious implementation is a `Shadow` with a blur radius, which is
  /// what this used to be. That turns out to be genuinely expensive — a large
  /// blur over big glyphs is slow enough to stall a software rasterizer
  /// outright, and it re-runs on every repaint of the element.
  ///
  /// This draws the halo as a single elliptical gradient behind the glyphs
  /// instead: one draw call, one shader, no blur filter and no `saveLayer`.
  /// It reads as the same effect at a fraction of the cost — the same trade
  /// the glass surfaces make.
  void _paintBloom(Canvas canvas, Rect textRect, Color color, double radius) {
    if (radius <= 0 || textRect.isEmpty) return;

    final bloom = textRect.inflate(radius);
    final halfWidth = bloom.width / 2;
    final halfHeight = bloom.height / 2;
    if (halfWidth <= 0 || halfHeight <= 0) return;

    // Scale a circular gradient into an ellipse so a wide time readout gets a
    // halo that follows its shape rather than a circle sized to its height.
    canvas.save();
    canvas.translate(bloom.center.dx, bloom.center.dy);
    canvas.scale(halfWidth / halfHeight, 1.0);

    final unit = Rect.fromCircle(center: Offset.zero, radius: halfHeight);
    canvas.drawCircle(
      Offset.zero,
      halfHeight,
      Paint()
        ..shader = RadialGradient(
          colors: [
            color.withValues(alpha: color.a * 0.30),
            color.withValues(alpha: color.a * 0.09),
            color.withValues(alpha: 0.0),
          ],
          stops: const [0.0, 0.45, 1.0],
        ).createShader(unit),
    );
    canvas.restore();
  }

  TextPainter _multiColorPainter(
    String text,
    TextStyle base,
    List<int> digitColors,
    double opacity,
  ) {
    // Per-glyph tinting cannot use the shared cache: the span tree differs
    // per face, and these faces are rare enough that laying out fresh is
    // cheaper than growing the cache key.
    final spans = <TextSpan>[];
    var colorIndex = 0;
    for (final char in text.characters()) {
      final isSeparator = char == ':' || char == ' ' || char == '.';
      final Color color;
      if (isSeparator) {
        // Pulled toward neutral rather than merely dimmed. A faded tint of a
        // saturated digit colour reads as a muddy version of that colour;
        // separators should recede, not look like a mistake.
        final base0 = base.color!;
        color = Color.lerp(
          base0,
          const Color(0xFFBFBFBF),
          0.72,
        )!.withValues(alpha: base0.a * 0.55);
      } else {
        color = options.transform(
          Color(
            digitColors[colorIndex % digitColors.length],
          ).withValues(alpha: opacity.clamp(0.0, 1.0)),
        );
        colorIndex++;
      }
      spans.add(
        TextSpan(
          text: char,
          style: base.copyWith(color: color),
        ),
      );
    }

    return TextPainter(
      text: TextSpan(style: base, children: spans),
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.center,
    )..layout();
  }

  void _drawAligned(
    Canvas canvas,
    TextPainter painter,
    Offset origin,
    ElementAlignment align, {
    double glowRadius = 0.0,
    Color? glowColor,
    ClockElement? gradient,
    TextStyle? style,
    String? text,
  }) {
    final dx = switch (align) {
      ElementAlignment.start => 0.0,
      ElementAlignment.center => -painter.width / 2,
      ElementAlignment.end => -painter.width,
    };
    var position = origin + Offset(dx, -painter.height / 2);
    var target = painter;

    // A gradient fill has to be a shader on the text's foreground paint, and
    // a shader needs the text's bounds — which are only known after layout.
    // So measure with the flat style first, then re-lay-out with the shader.
    // Only gradient elements pay for the second pass.
    if (gradient != null &&
        gradient.hasGradient &&
        style != null &&
        text != null) {
      final bounds = position & Size(painter.width, painter.height);
      target = _shadedPainter(text, style, gradient, bounds);
      position =
          origin +
          Offset(switch (align) {
            ElementAlignment.start => 0.0,
            ElementAlignment.center => -target.width / 2,
            ElementAlignment.end => -target.width,
          }, -target.height / 2);
    }

    if (glowRadius > 0 && glowColor != null && options.effects.allowsGlow) {
      _paintBloom(
        canvas,
        position & Size(target.width, target.height),
        glowColor,
        glowRadius,
      );
    }
    target.paint(canvas, position);

    // `paint` has already recorded the glyphs into the canvas, so the layout
    // is finished with. Released here for the same reason as the per-glyph
    // painter above: a shaded painter is bound to a rect that moves with the
    // element, so it can never be cached and would otherwise be dropped on the
    // floor once a frame.
    if (!identical(target, painter)) target.dispose();
  }

  /// Lays out [text] with a gradient shader as its fill.
  ///
  /// Not cached: the shader is bound to a specific rect, so a cache entry
  /// would be wrong the moment the element moved.
  TextPainter _shadedPainter(
    String text,
    TextStyle style,
    ClockElement element,
    Rect bounds,
  ) {
    final shaded = style.copyWith(
      color: null,
      foreground: Paint()..shader = _gradientShader(element, bounds),
    );
    return TextPainter(
      text: TextSpan(text: text, style: shaded),
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.center,
    )..layout();
  }

  /// Builds the element's gradient shader across [bounds].
  Shader _gradientShader(ClockElement element, Rect bounds) {
    final radians = element.gradientAngle * math.pi / 180.0;
    // Unit vector for the requested angle, projected onto the bounds so the
    // gradient always spans the whole element regardless of direction.
    final dx = math.cos(radians);
    final dy = math.sin(radians);
    return LinearGradient(
      begin: Alignment(-dx, -dy),
      end: Alignment(dx, dy),
      colors: [for (final c in element.resolvedGradient) options.transform(c)],
    ).createShader(bounds);
  }

  /// Paint for a shape or dial, honouring a gradient fill when present.
  Paint _fillPaint(ClockElement element, Rect bounds, Color flat) {
    final paint = Paint();
    if (element.hasGradient) {
      paint.shader = _gradientShader(element, bounds);
    } else {
      paint.color = flat;
    }
    return paint;
  }

  @override
  bool shouldRepaint(FaceElementsPainter old) =>
      old.snapshot != snapshot ||
      old.options != options ||
      old.face != face ||
      // Frames within one animation arrive through `repaint`; this only
      // catches the host swapping the clock out — starting or stopping
      // animating altogether.
      old.animationClock != animationClock ||
      old.previousSnapshot != previousSnapshot ||
      old.sinceChange != sinceChange;
}

// ── cell figures ────────────────────────────────────────────────────────────

/// The two numbers a cell needs to fit a figure, both per em.
@immutable
class _FigureMetrics {
  const _FigureMetrics({required this.advance, required this.cap});

  /// Advance width of an `8`, the reference figure a cell's overrun is set
  /// against. Round, and in proportional families about as wide as a digit
  /// gets; a `1` is far narrower, which is what lets it clear the cut.
  final double advance;

  /// Height of a figure standing on the baseline.
  final double cap;
}

final Map<String, _FigureMetrics> _figureCache = {};

/// Cap height per em for each bundled family, read from the OS/2 table of the
/// font files themselves. Figures match it to within their few units of
/// overshoot. A text layout reports ascent and descent but never cap height,
/// and without it a figure cannot be centred on its ink.
const Map<String, double> _capHeights = {
  'Figtree': 0.700,
  'Fredoka': 0.700,
  'Nunito': 0.705,
  'Outfit': 0.676,
  'Rubik': 0.700,
  'BebasNeue': 0.700,
  'JetBrainsMono': 0.730,
  'InstrumentSerif': 0.720,
};

/// Measured once per family and weight — a layout is cheap, but not cheap
/// enough to repeat for every cell on every frame of a transition.
_FigureMetrics _figureMetrics(String? family, FontWeight weight) =>
    _figureCache.putIfAbsent('$family|${weight.value}', () {
      const probe = 100.0;
      final painter = TextPainter(
        text: TextSpan(
          text: '8',
          style: TextStyle(
            fontFamily: family,
            fontWeight: weight,
            fontSize: probe,
            fontVariations: _variableFamilies.contains(family)
                ? [FontVariation('wght', weight.value.toDouble())]
                : null,
            height: 1.0,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final advance = painter.width / probe;
      painter.dispose();
      return _FigureMetrics(
        advance: advance > 0 ? advance : 0.6,
        cap: _capHeights[family] ?? 0.7,
      );
    });

/// Overshoot of the drop's landing, as a fraction of the cell height.
const double _dropOvershoot = 0.026;

/// Share of the drop spent falling; the rest is the recoil.
const double _dropFallShare = 0.7;

/// Leaves with momentum, arrives with weight.
const Cubic _dropFall = Cubic(0.25, 0.6, 0.3, 1.0);

/// The recoil back up from the overshoot.
const Cubic _dropSettle = Cubic(0.4, 0.0, 0.25, 1.0);

/// Where a dropping figure is at progress [t], as a fraction of its cell's
/// height: -1 is one whole cell above (where the new figure starts), 0 is at
/// rest, and the old figure is always exactly one cell below the new one.
///
/// Two segments: the fall covers the distance plus a small overshoot, then
/// the settle recoils from it. The overshoot is what reads as landing rather
/// than as sliding to a stop.
@visibleForTesting
double dropOffset(double t) {
  if (t <= 0) return -1.0;
  if (t >= 1) return 0.0;
  if (t < _dropFallShare) {
    return -1.0 +
        (1.0 + _dropOvershoot) * _dropFall.transform(t / _dropFallShare);
  }
  final settle = (t - _dropFallShare) / (1.0 - _dropFallShare);
  return _dropOvershoot * (1.0 - _dropSettle.transform(settle));
}

// ── shared caches ───────────────────────────────────────────────────────────

const int _maxCachedPainters = 96;
final LinkedHashMap<String, TextPainter> _painterCache = LinkedHashMap();

/// Lays out a string once and reuses the result.
///
/// Text layout is the most expensive part of drawing a clock, and the same
/// strings recur constantly — the minute only changes one glyph, and a grid
/// of preview cards renders the identical sample time in every cell.
TextPainter _cachedPainter(String text, TextStyle style) {
  final key =
      '$text|${style.fontSize}|${style.fontFamily}|'
      '${style.fontWeight?.index}|${style.color?.toARGB32()}|'
      '${style.letterSpacing}';

  final hit = _painterCache.remove(key);
  if (hit != null) {
    // Reinsert to mark as most-recently used.
    _painterCache[key] = hit;
    return hit;
  }

  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
    textAlign: TextAlign.center,
  )..layout();

  if (_painterCache.length >= _maxCachedPainters) {
    final oldest = _painterCache.keys.first;
    _painterCache.remove(oldest)?.dispose();
  }
  _painterCache[key] = painter;
  return painter;
}

/// Drops every cached layout. Called when the app is backgrounded so an
/// idle nightstand app is not holding laid-out paragraphs.
void evictTextCache() {
  for (final painter in _painterCache.values) {
    painter.dispose();
  }
  _painterCache.clear();
  // The compiled-expression cache and any decoded backdrop photographs are the
  // other things a face leaves behind, dropped from here so the app has one
  // lifecycle hook to call rather than three.
  ExpressionEvaluator.evictCache();
  FaceImageCache.evict();
  ShapePaths.evict();
}

final Map<String, DateFormat> _formatCache = {};

DateFormat _dateFormat(String pattern) =>
    _formatCache.putIfAbsent(pattern, () => DateFormat(pattern));

/// Formats using the schema's Java-style pattern strings. ICU and
/// `SimpleDateFormat` agree on every token the format uses (`HH`, `hh`, `mm`,
/// `ss`, `a`, `EEEE`, `MMMM`, `d`, `yyyy`), so patterns authored in the
/// original app render identically here.
String _formatTime(String pattern, ClockSnapshot snapshot) {
  final now = snapshot.now;
  final leading = snapshot.durationHour;
  if (leading != null) {
    // Preserve quoted literals and authored layouts such as one glyph per card.
    pattern = pattern.replaceAllMapped(RegExp("'(?:''|[^'])*'|[hHKk]+|a+"), (
      m,
    ) {
      final token = m[0]!;
      if (token.startsWith("'")) return token;
      if (token.startsWith('a')) return '';
      return token.length > 1 ? '②' : '①';
    });
  }
  try {
    final text = _dateFormat(pattern.trim()).format(now);
    return leading == null
        ? text
        : text
              .replaceAll('①', '$leading')
              .replaceAll('②', leading.toString().padLeft(2, '0'));
  } on Exception {
    // A face may carry a hand-edited pattern intl cannot parse; showing the
    // wrong format beats showing nothing where a clock should be.
    return _dateFormat('HH:mm').format(now);
  }
}

String _formatDate(String pattern, DateTime now) {
  try {
    return _dateFormat(pattern).format(now);
  } on Exception {
    return _dateFormat('EEEE, MMMM d').format(now);
  }
}

extension on String {
  /// Splits into user-perceived characters. Adequate for clock glyphs, which
  /// are digits and separators.
  Iterable<String> characters() sync* {
    for (var i = 0; i < length; i++) {
      yield this[i];
    }
  }
}

FontWeight _resolveWeight(ClockFontWeight w) => switch (w) {
  ClockFontWeight.thin => FontWeight.w200,
  ClockFontWeight.light => FontWeight.w300,
  ClockFontWeight.normal => FontWeight.w400,
  ClockFontWeight.medium => FontWeight.w500,
  ClockFontWeight.bold => FontWeight.w700,
  ClockFontWeight.black => FontWeight.w900,
};

String? _resolveFamily(ClockFontFamily f) => switch (f) {
  // Constant digit advance width means the time never shuffles sideways
  // as the numbers change — very visible on a clock you glance at.
  ClockFontFamily.monospace => 'JetBrainsMono',
  ClockFontFamily.serif => 'InstrumentSerif',
  ClockFontFamily.rounded => 'Fredoka',
  ClockFontFamily.soft => 'Nunito',
  ClockFontFamily.geometric => 'Outfit',
  ClockFontFamily.condensed => 'BebasNeue',
  ClockFontFamily.sturdy => 'Rubik',
  // Bundled rather than left to the platform font, so a face looks the
  // same on every device and matches its preview exactly.
  ClockFontFamily.sansSerif => 'Figtree',
  ClockFontFamily.defaultFamily => 'Figtree',
};

/// Families that ship as a single variable file and therefore need the weight
/// driven through the `wght` axis. The static families ignore it harmlessly,
/// but Bebas Neue has exactly one weight and applying an axis it does not have
/// can make the engine synthesise a fake bold, so it is excluded.
const _variableFamilies = {'Figtree', 'Fredoka', 'Nunito', 'Outfit', 'Rubik'};
