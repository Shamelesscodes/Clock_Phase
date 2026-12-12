import 'package:flutter/animation.dart';
import 'package:flutter/foundation.dart';

import '../domain/element_animation.dart';

/// What one element's animation evaluates to at a moment in time.
///
/// A plain value object rather than a set of callbacks so the painter can ask
/// "is this element even moving?" ([isRest]) and skip the whole transform and
/// re-colouring path for the overwhelmingly common static element. Sampling
/// runs per element per frame, so it allocates nothing but this.
@immutable
class AnimationSample {
  const AnimationSample({
    this.scale = 1.0,
    this.rotationTurns = 0.0,
    this.opacityFactor = 1.0,
    this.glowFactor = 1.0,
    this.glowFloorDp = 0.0,
  });

  /// Uniform scale about the element's own origin.
  final double scale;

  /// Rotation about the element's own origin, in turns.
  final double rotationTurns;

  /// Multiplied into the element's authored opacity.
  final double opacityFactor;

  /// Multiplied into the element's authored glow radius.
  final double glowFactor;

  /// Glow radius to pulse when the element has none of its own, so
  /// [ElementAnimationType.pulseGlow] is never silently invisible.
  final double glowFloorDp;

  /// The identity sample: what a static element, a paused animation, or a
  /// surface that does not animate at all resolves to.
  static const AnimationSample rest = AnimationSample();

  bool get isRest =>
      scale == 1.0 &&
      rotationTurns == 0.0 &&
      opacityFactor == 1.0 &&
      glowFactor == 1.0 &&
      glowFloorDp == 0.0;

  /// Whether this sample needs a canvas transform, as opposed to only a
  /// change of colour or glow.
  bool get transformsGeometry => scale != 1.0 || rotationTurns != 0.0;

  @override
  bool operator ==(Object other) =>
      other is AnimationSample &&
      other.scale == scale &&
      other.rotationTurns == rotationTurns &&
      other.opacityFactor == opacityFactor &&
      other.glowFactor == glowFactor &&
      other.glowFloorDp == glowFloorDp;

  @override
  int get hashCode =>
      Object.hash(scale, rotationTurns, opacityFactor, glowFactor, glowFloorDp);
}

/// How much of a [ElementAnimationType.breathe]'s opacity swing is echoed as
/// size.
///
/// Breathing that scales as far as it dims reads as a throb; a fraction of it
/// reads as the element being alive. This is the number that makes the
/// difference, so it is named rather than buried in the expression.
const double _breatheScaleShare = 0.35;

/// Evaluates [animation] at [elapsedSeconds] since the ticker started.
///
/// Time is absolute rather than per-element phase, so every animated element
/// on a face shares one clock: two elements with the same duration stay in
/// step, which is what makes a pair of pulsing rings look deliberate instead
/// of accidental.
AnimationSample sampleAnimation(
  ElementAnimation animation,
  double elapsedSeconds,
) {
  final period = animation.durationMs / 1000.0;
  if (period <= 0 || !elapsedSeconds.isFinite) return AnimationSample.rest;

  final cycle = (elapsedSeconds % period) / period;

  // Rotation runs straight through and wraps; everything else runs out and
  // back, so a cycle ends where it started and there is no visible seam.
  final phase = animation.isContinuous
      ? cycle
      : (cycle <= 0.5 ? cycle * 2 : (1 - cycle) * 2);

  final eased = resolveCurve(animation.curve).transform(phase.clamp(0.0, 1.0));
  final value = animation.from + (animation.to - animation.from) * eased;

  return switch (animation.type) {
    ElementAnimationType.fade => AnimationSample(
      opacityFactor: value.clamp(0.0, 1.0),
    ),
    ElementAnimationType.breathe => AnimationSample(
      opacityFactor: value.clamp(0.0, 1.0),
      scale: 1.0 + (value - 1.0) * _breatheScaleShare,
    ),
    // Overshooting curves can drive this below zero, which mirrors the
    // element about its origin rather than shrinking it.
    ElementAnimationType.scale => AnimationSample(
      scale: value < 0.0 ? 0.0 : value,
    ),
    ElementAnimationType.rotate => AnimationSample(rotationTurns: value),
    ElementAnimationType.pulseGlow => AnimationSample(
      glowFactor: value < 0.0 ? 0.0 : value,
      glowFloorDp: kPulseGlowFloorDp,
    ),
  };
}

/// Maps a schema curve token onto the framework curve it names.
Curve resolveCurve(ElementAnimationCurve curve) => switch (curve) {
  ElementAnimationCurve.linear => Curves.linear,
  ElementAnimationCurve.easeIn => Curves.easeIn,
  ElementAnimationCurve.easeOut => Curves.easeOut,
  ElementAnimationCurve.easeInOut => Curves.easeInOut,
  ElementAnimationCurve.elasticOut => Curves.elasticOut,
  ElementAnimationCurve.bounceOut => Curves.bounceOut,
  ElementAnimationCurve.decelerate => Curves.decelerate,
};
