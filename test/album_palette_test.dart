import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openclock/features/standby/album_palette.dart';

/// Encodes a solid square as PNG bytes, which is what a media session hands
/// over — the palette has to go through a real decode to be worth testing.
Future<Uint8List> solid(Color color, {int size = 32}) async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawRect(
    Rect.fromLTWH(0, 0, size.toDouble(), size.toDouble()),
    Paint()..color = color,
  );
  final image = await recorder.endRecording().toImage(size, size);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('nothing to read gives the neutral surface', () async {
    expect(await AlbumPalette.of(null), AlbumPalette.neutral);
    expect(await AlbumPalette.of(Uint8List(0)), AlbumPalette.neutral);
  });

  test('bytes that are not an image do not take the transport down', () async {
    // Players do send broken thumbnails, and an unpainted panel would be a
    // worse answer than a plain one.
    expect(
      await AlbumPalette.of(Uint8List.fromList([1, 2, 3, 4, 5])),
      AlbumPalette.neutral,
    );
  });

  test('a cover keeps its hue', () async {
    final palette = await AlbumPalette.of(await solid(const Color(0xFF1E88E5)));
    final base = HSLColor.fromColor(palette.base);
    final accent = HSLColor.fromColor(palette.accent);

    // Blue in, blue out — both roles, since a panel and the controls on it
    // have to look like they came from the same picture.
    expect(base.hue, closeTo(210, 20));
    expect(accent.hue, closeTo(210, 20));
  });

  test('a bright sleeve still yields a dark surface', () async {
    // The panel is held on a lit display for as long as someone leaves it
    // open, so however bright the artwork is, the surface it produces must not
    // be — and the controls on it must stay light enough to read.
    for (final cover in [
      const Color(0xFFFFFFFF),
      const Color(0xFFFFEB3B),
      const Color(0xFFFF1744),
    ]) {
      final palette = await AlbumPalette.of(await solid(cover));
      expect(
        HSLColor.fromColor(palette.base).lightness,
        lessThan(0.2),
        reason: '$cover produced a bright panel',
      );
      expect(
        HSLColor.fromColor(palette.accent).lightness,
        greaterThan(0.6),
        reason: '$cover produced unreadable controls',
      );
    }
  });

  test('a black sleeve still yields a surface you can see', () async {
    final palette = await AlbumPalette.of(await solid(const Color(0xFF000000)));
    expect(HSLColor.fromColor(palette.base).lightness, greaterThan(0.0));
    expect(HSLColor.fromColor(palette.accent).lightness, greaterThan(0.6));
  });

  test('the same cover is only read once', () async {
    // Artwork arrives as a fresh byte list on every playback tick; decoding it
    // each time would be the expensive way to learn the same answer.
    final bytes = await solid(const Color(0xFF43A047));
    final first = await AlbumPalette.of(bytes);
    final again = await AlbumPalette.of(Uint8List.fromList(bytes));

    expect(identical(first, again), isTrue);
  });
}
