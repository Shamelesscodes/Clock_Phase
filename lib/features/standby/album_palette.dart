import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

/// A colour read out of cover art, for surfaces that sit around it.
///
/// The transport behind a circular cover looks like a hole cut in the screen
/// unless the panel shares the picture's colour, so the picture has to be asked
/// what colour it is. There is no dependency for this and there does not need
/// to be: the whole answer is one average over a thumbnail.
@immutable
class AlbumPalette {
  const AlbumPalette({required this.base, required this.accent});

  /// The surface colour — the cover's hue, dragged down to something a panel
  /// can be without lighting up an OLED display at three in the morning.
  final Color base;

  /// The same hue with its saturation kept, for the controls drawn on top.
  final Color accent;

  /// What a cover that gave nothing away is worth: the app's own dark surface.
  static const AlbumPalette neutral = AlbumPalette(
    base: Color(0xFF14161C),
    accent: Color(0xFFE9EDF5),
  );

  /// Decoded thumbnails keyed by the artwork itself.
  ///
  /// Album art arrives on every playback tick as a fresh byte list, so the work
  /// has to be keyed on something stable and cheap to compare — see the note on
  /// [_key]. Bounded because a night of shuffle is a lot of covers, and each
  /// entry is two ints.
  static final Map<int, AlbumPalette> _cache = {};
  static const int _cacheLimit = 32;

  /// A cheap, stable identity for a byte list.
  ///
  /// Hashing the whole of a 200 KB cover on every media update would cost more
  /// than the decode this is meant to avoid. Length plus a scattering of bytes
  /// distinguishes any two covers that are actually different, and the only
  /// cost of a collision is one album borrowing another's colour.
  static int _key(Uint8List bytes) {
    var hash = bytes.length;
    final step = (bytes.length ~/ 32).clamp(1, bytes.length);
    for (var i = 0; i < bytes.length; i += step) {
      hash = 0x1fffffff & (hash * 31 + bytes[i]);
    }
    return hash;
  }

  /// Reads [bytes] and returns the palette, or the cached one.
  ///
  /// Returns [neutral] for anything that will not decode — a player that sent
  /// a broken thumbnail is not a reason to leave the transport unpainted.
  static Future<AlbumPalette> of(Uint8List? bytes) async {
    if (bytes == null || bytes.isEmpty) return neutral;

    final key = _key(bytes);
    final cached = _cache[key];
    if (cached != null) return cached;

    try {
      // Decoded at a thumbnail size on purpose. An average is an average
      // whatever the resolution, and this way the work is a few thousand
      // pixels rather than a quarter of a million.
      final codec = await ui.instantiateImageCodec(
        bytes,
        targetWidth: _sampleSize,
        targetHeight: _sampleSize,
      );
      final frame = await codec.getNextFrame();
      final data = await frame.image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      frame.image.dispose();
      codec.dispose();

      final palette = data == null ? neutral : _average(data);
      if (_cache.length >= _cacheLimit) _cache.clear();
      _cache[key] = palette;
      return palette;
    } on Object {
      return neutral;
    }
  }

  static const int _sampleSize = 24;

  /// Averages the thumbnail, weighting each pixel by how much colour it has.
  ///
  /// A flat mean is what makes every cover come out the same muddy grey: most
  /// album art is mostly dark background and near-white text, and those cancel.
  /// Weighting by saturation lets the part of the picture a person would call
  /// "its colour" decide the answer.
  static AlbumPalette _average(ByteData data) {
    final pixels = data.buffer.asUint8List();
    var r = 0.0, g = 0.0, b = 0.0, total = 0.0;

    for (var i = 0; i + 3 < pixels.length; i += 4) {
      if (pixels[i + 3] < 128) continue; // transparent
      final pr = pixels[i] / 255,
          pg = pixels[i + 1] / 255,
          pb = pixels[i + 2] / 255;

      final maxC = pr > pg ? (pr > pb ? pr : pb) : (pg > pb ? pg : pb);
      final minC = pr < pg ? (pr < pb ? pr : pb) : (pg < pb ? pg : pb);
      final saturation = maxC <= 0 ? 0.0 : (maxC - minC) / maxC;

      // A floor, so a genuinely monochrome cover still averages to something
      // rather than dividing by zero.
      final weight = 0.15 + saturation * maxC;
      r += pr * weight;
      g += pg * weight;
      b += pb * weight;
      total += weight;
    }

    if (total <= 0) return neutral;
    final mean = HSLColor.fromColor(
      Color.from(alpha: 1, red: r / total, green: g / total, blue: b / total),
    );

    return AlbumPalette(
      // Held to a narrow band of lightness whatever the cover was. This panel
      // is shown on a display that stays lit for hours, so a bright sleeve must
      // not become a bright surface — and a black one must still be visible
      // against the face behind it.
      base: mean
          .withLightness(0.13)
          .withSaturation(mean.saturation.clamp(0.18, 0.55))
          .toColor(),
      accent: mean
          .withLightness(mean.lightness.clamp(0.68, 0.86))
          .withSaturation(mean.saturation.clamp(0.25, 0.75))
          .toColor(),
    );
  }
}
