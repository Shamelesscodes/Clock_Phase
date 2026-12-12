import 'dart:collection';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import '../data/image_store.dart';

/// Decoded background photographs, keyed by their name in [FaceImageStore].
///
/// A [CustomPainter] cannot await a file, so the decode has to happen before
/// the frame that draws it. One cache for the whole app means paging between
/// faces in ambient mode — or scrolling a library grid where several faces
/// share a photograph — decodes each picture once rather than once per view.
///
/// Decoding is bounded on purpose. A modern phone camera produces images that
/// cost 50MB fully decoded, and nothing on this screen is looked at closely
/// enough to tell the difference: [maxDimension] is roughly a display's worth
/// of pixels on the long side.
abstract final class FaceImageCache {
  static const int maxDimension = 1440;
  static const int maxEntries = 6;

  static final LinkedHashMap<String, ui.Image> _images = LinkedHashMap();
  static final Map<String, Future<ui.Image?>> _pending = {};

  /// The decoded image for [name], or null when it is missing or unreadable.
  ///
  /// Concurrent callers for the same name share one decode: a two-pane ambient
  /// screen and its thumbnail can easily ask at the same instant.
  static Future<ui.Image?> load(String name) {
    final hit = _images.remove(name);
    if (hit != null) {
      _images[name] = hit; // most-recently used
      return SynchronousFuture(hit);
    }
    return _pending[name] ??= _decode(name).whenComplete(() {
      _pending.remove(name);
    });
  }

  /// The image for [name] if it is already decoded, without starting a decode.
  /// Lets a widget paint the right thing on its very first frame.
  static ui.Image? peek(String name) {
    final hit = _images.remove(name);
    if (hit != null) _images[name] = hit;
    return hit;
  }

  static Future<ui.Image?> _decode(String name) async {
    final bytes = await FaceImageStore.readBytes(name);
    if (bytes == null) return null;

    try {
      final descriptor = await ui.ImageDescriptor.encoded(
        await ui.ImmutableBuffer.fromUint8List(bytes),
      );
      final longest = descriptor.width > descriptor.height
          ? descriptor.width
          : descriptor.height;
      final scale = longest > maxDimension ? maxDimension / longest : 1.0;

      final codec = await descriptor.instantiateCodec(
        targetWidth: (descriptor.width * scale).round(),
        targetHeight: (descriptor.height * scale).round(),
      );
      final frame = await codec.getNextFrame();
      codec.dispose();
      descriptor.dispose();

      _remember(name, frame.image);
      return frame.image;
    } on Object {
      // A file that passed validation on import can still fail here if it was
      // truncated on disk. The face falls back to its canvas colour.
      return null;
    }
  }

  static void _remember(String name, ui.Image image) {
    _images[name] = image;
    // Evicted entries are dropped but not disposed. A painter built for an
    // earlier frame may still hold the handle, and disposing an image out from
    // under one is a crash rather than a missing picture. They are released
    // together in [evict], which runs when the app is backgrounded and nothing
    // is painting.
    while (_images.length > maxEntries) {
      _images.remove(_images.keys.first);
    }
  }

  /// Releases every decoded image. Called alongside the text cache when the
  /// app leaves the foreground.
  static void evict() {
    for (final image in _images.values) {
      image.dispose();
    }
    _images.clear();
  }

  /// Drops [name] so the next request re-reads it from disk. Used when an
  /// image is replaced or deleted while a face is still pointing at it.
  static void forget(String name) {
    _images.remove(name)?.dispose();
    _pending.remove(name);
  }
}
