import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import '../data/image_store.dart';

/// The colour a photograph lends to the chrome around it.
///
/// Every other kind of face background states its accent outright — a solid
/// says its colour, a gradient its last stop, a radial glow its bloom — so the
/// widget pane can take its hue from the clock beside it. A photograph states
/// nothing, and the class that models one has no choice but to hand back the
/// app's own default. That made "follow the face" mean the same teal for every
/// image face on the device, which is the same as the setting not working.
///
/// So the colour is read out of the picture instead: once per image, from a
/// thumbnail, and cached for as long as the app runs.
///
/// ## Why it is a thumbnail and not the decoded background
///
/// The face's background is decoded at up to 1440px. Pulling its pixels back
/// with `toByteData` would copy several megabytes off the GPU to count them,
/// and it would only be available once the face had already been drawn. A
/// separate 24×24 decode costs almost nothing, can run before anything is on
/// screen, and answers the same question: no hue survives to a fifth of a
/// percent of the frame and then fails to show up in a 576-pixel average.
abstract final class ImageAccent {
  /// Wide enough for a hue histogram, small enough that the decode and the
  /// pixel walk are both irrelevant.
  static const int sampleSize = 24;

  /// Hue buckets, 20° each. Finer than this and a gradient sky splits its own
  /// vote across neighbouring bins; coarser and teal and green land together.
  static const int _bins = 18;

  /// Below this much accumulated colour the picture is treated as having no
  /// hue at all — a black-and-white photograph, or a near-black night shot.
  /// Expressed as a share of the pixels examined, so it does not depend on
  /// [sampleSize].
  static const double _minColourfulShare = 0.02;

  static final Map<String, int?> _accents = {};
  static final Map<String, Future<int?>> _pending = {};

  /// The accent for the stored image [name], or null when there is no file, it
  /// cannot be read, or it holds no colour worth calling an accent.
  ///
  /// Concurrent callers share one decode: the ambient screen and its thumbnail
  /// can easily ask in the same frame.
  static Future<int?> of(String name) {
    if (_accents.containsKey(name)) return SynchronousFuture(_accents[name]);
    return _pending[name] ??= _sample(name).then((accent) {
      _accents[name] = accent;
      // Cleared here rather than in a `whenComplete`, whose callback body must
      // then be a block: `remove` hands back the very future being completed,
      // and an arrow body would return it — which makes the future wait on
      // itself and never resolve.
      _pending.remove(name);
      return accent;
    });
  }

  /// The accent for [name] if it has already been worked out, without starting
  /// any work. Lets a widget paint the right colour on its very first frame.
  static int? peek(String name) => _accents[name];

  /// Drops [name] so the next request re-reads it. Used when an image is
  /// replaced or deleted while a face still points at it.
  static void forget(String name) {
    _accents.remove(name);
    _pending.remove(name);
  }

  @visibleForTesting
  static void clearCache() {
    _accents.clear();
    _pending.clear();
  }

  static Future<int?> _sample(String name) async {
    ui.Codec? codec;
    ui.Image? image;
    try {
      // Inside the guard, not before it. Reading the file is as capable of
      // failing as decoding it — a store that has not been opened yet, a
      // platform with no documents directory — and an accent is never worth
      // an unhandled error on a screen that is only trying to pick a tint.
      final bytes = await FaceImageStore.readBytes(name);
      if (bytes == null) return null;

      codec = await ui.instantiateImageCodec(
        bytes,
        targetWidth: sampleSize,
        targetHeight: sampleSize,
      );
      image = (await codec.getNextFrame()).image;
      final pixels = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (pixels == null) return null;
      return fromRgba(pixels.buffer.asUint8List());
    } on Object {
      // A file that passed validation on import can still fail here if it was
      // truncated on disk. The face keeps its declared accent.
      return null;
    } finally {
      image?.dispose();
      codec?.dispose();
    }
  }

  /// The dominant *saturated* hue in [rgba], as packed ARGB.
  ///
  /// Not the average colour, which for any real photograph is a brown-grey: the
  /// mean of a sunset and its silhouette is mud. Pixels vote for a hue bucket
  /// weighted by how colourful they are, the fullest bucket wins, and its own
  /// weighted mean is what comes back — so a photo that is four-fifths dark sky
  /// and one-fifth neon sign yields the neon.
  ///
  /// Returns null when nothing in the picture is colourful enough to have a
  /// hue, which is a real answer for a monochrome shot rather than a failure.
  @visibleForTesting
  static int? fromRgba(Uint8List rgba) {
    if (rgba.length < 4) return null;

    final weights = List<double>.filled(_bins, 0);
    final reds = List<double>.filled(_bins, 0);
    final greens = List<double>.filled(_bins, 0);
    final blues = List<double>.filled(_bins, 0);

    final pixels = rgba.length ~/ 4;
    var total = 0.0;

    for (var i = 0; i + 3 < rgba.length; i += 4) {
      final alpha = rgba[i + 3];
      if (alpha < 128) continue;

      final r = rgba[i] / 255.0;
      final g = rgba[i + 1] / 255.0;
      final b = rgba[i + 2] / 255.0;

      final max = r > g ? (r > b ? r : b) : (g > b ? g : b);
      final min = r < g ? (r < b ? r : b) : (g < b ? g : b);
      final chroma = max - min;
      if (max <= 0 || chroma <= 0) continue;

      // Saturation squared, times value. Squaring is what stops a large wash
      // of nearly-grey out-voting a small genuinely coloured region; the value
      // term keeps a dark corner from carrying the same weight as a lit one.
      final weight = (chroma / max) * (chroma / max) * max;
      if (weight <= 0) continue;

      final hue = _hueDegrees(r, g, b, max, chroma);
      final bin = ((hue / 360.0) * _bins).floor() % _bins;

      weights[bin] += weight;
      reds[bin] += r * weight;
      greens[bin] += g * weight;
      blues[bin] += b * weight;
      total += weight;
    }

    if (pixels == 0 || total / pixels < _minColourfulShare) return null;

    var best = 0;
    for (var i = 1; i < _bins; i++) {
      if (weights[i] > weights[best]) best = i;
    }
    if (weights[best] <= 0) return null;

    final weight = weights[best];
    return _asAccent(
      reds[best] / weight,
      greens[best] / weight,
      blues[best] / weight,
    );
  }

  static double _hueDegrees(
    double r,
    double g,
    double b,
    double max,
    double chroma,
  ) {
    final hue = switch (max) {
      _ when max == r => ((g - b) / chroma) % 6,
      _ when max == g => ((b - r) / chroma) + 2,
      _ => ((r - g) / chroma) + 4,
    };
    final degrees = hue * 60;
    return degrees < 0 ? degrees + 360 : degrees;
  }

  /// Takes the sampled hue and makes it usable as an accent.
  ///
  /// The colour that wins the vote is still a colour from a photograph: it may
  /// be a dusty 30% saturation at 20% brightness, which as a tint on a near
  /// black ambient display is indistinguishable from grey. The hue is what was
  /// worth learning from the picture, so the hue is kept and the other two axes
  /// are pushed into the range every other accent in this app lives in.
  static int _asAccent(double r, double g, double b) {
    final max = r > g ? (r > b ? r : b) : (g > b ? g : b);
    final min = r < g ? (r < b ? r : b) : (g < b ? g : b);
    final chroma = max - min;
    if (max <= 0 || chroma <= 0) return 0xFF000000 | _pack(r, g, b);

    const minSaturation = 0.55;
    const minValue = 0.72;
    const maxValue = 0.95;

    final saturation = chroma / max;
    final targetSaturation = saturation < minSaturation
        ? minSaturation
        : saturation;
    final targetValue = max.clamp(minValue, maxValue);

    // Rebuilt from the same hue: each channel keeps its distance below the
    // maximum, rescaled to the saturation being asked for.
    double lift(double channel) {
      final drop = (max - channel) / chroma; // 0 at the peak, 1 at the floor
      return targetValue * (1 - targetSaturation * drop);
    }

    return 0xFF000000 | _pack(lift(r), lift(g), lift(b));
  }

  static int _pack(double r, double g, double b) =>
      ((r * 255).round().clamp(0, 255) << 16) |
      ((g * 255).round().clamp(0, 255) << 8) |
      (b * 255).round().clamp(0, 255);
}
