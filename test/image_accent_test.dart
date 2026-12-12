import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:openclock/data/image_store.dart';
import 'package:openclock/render/image_accent.dart';

/// A run-length painted RGBA buffer, which is all the sampler ever sees.
Uint8List pixels(List<(int count, int r, int g, int b, int a)> runs) {
  final out = <int>[];
  for (final (count, r, g, b, a) in runs) {
    for (var i = 0; i < count; i++) {
      out.addAll([r, g, b, a]);
    }
  }
  return Uint8List.fromList(out);
}

/// Hue in degrees, saturation and value 0–1, from a packed ARGB accent.
({double hue, double saturation, double value}) hsv(int argb) {
  final r = ((argb >> 16) & 0xFF) / 255;
  final g = ((argb >> 8) & 0xFF) / 255;
  final b = (argb & 0xFF) / 255;

  final max = [r, g, b].reduce((a, b) => a > b ? a : b);
  final min = [r, g, b].reduce((a, b) => a < b ? a : b);
  final chroma = max - min;

  var hue = 0.0;
  if (chroma > 0) {
    if (max == r) {
      hue = (((g - b) / chroma) % 6) * 60;
    } else if (max == g) {
      hue = (((b - r) / chroma) + 2) * 60;
    } else {
      hue = (((r - g) / chroma) + 4) * 60;
    }
  }
  if (hue < 0) hue += 360;

  return (hue: hue, saturation: max == 0 ? 0 : chroma / max, value: max);
}

/// Shortest distance between two hues, which wrap at 360.
double hueGap(double a, double b) {
  final gap = (a - b).abs() % 360;
  return gap > 180 ? 360 - gap : gap;
}

void main() {
  // Reading a stored image goes through the store, which resolves a directory.
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory temp;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('openclock_accent');
    FaceImageStore.directoryOverride = temp;
    ImageAccent.clearCache();
  });

  tearDown(() {
    FaceImageStore.directoryOverride = null;
    ImageAccent.clearCache();
    if (temp.existsSync()) temp.deleteSync(recursive: true);
  });

  group('sampling a hue out of a picture', () {
    test('a small vivid region beats a large dark one', () {
      // The case the whole feature exists for: a night photograph is mostly
      // near-black, and the colour a person would name is the neon in the
      // corner of it. An average would return the black.
      final accent = ImageAccent.fromRgba(
        pixels([
          (900, 8, 9, 14, 255), // near-black sky
          (100, 255, 122, 26, 255), // orange sign, ~30°
        ]),
      );

      expect(accent, isNotNull);
      expect(hueGap(hsv(accent!).hue, 30), lessThan(20));
    });

    test('a vivid minority beats a washed-out majority', () {
      // Weighted by saturation squared, so a broad dusty wash does not
      // out-vote a smaller region that is actually a colour.
      final accent = ImageAccent.fromRgba(
        pixels([
          (700, 150, 140, 130, 255), // barely-there warm grey, ~26°
          (300, 40, 90, 230, 255), // decisive blue, ~224°
        ]),
      );

      expect(accent, isNotNull);
      expect(hueGap(hsv(accent!).hue, 224), lessThan(20));
    });

    test('the hue survives even when the picture is dark and dull', () {
      // A dusty 20%-brightness teal is a real answer about the picture and a
      // useless tint on a black display, so the hue is kept and the other two
      // axes are pushed into the range the app's accents live in.
      final accent = ImageAccent.fromRgba(pixels([(600, 18, 46, 44, 255)]));

      expect(accent, isNotNull);
      final colour = hsv(accent!);
      expect(hueGap(colour.hue, 176), lessThan(20));
      expect(colour.saturation, greaterThanOrEqualTo(0.55));
      expect(colour.value, greaterThanOrEqualTo(0.72));
      expect(colour.value, lessThanOrEqualTo(0.96));
    });

    test('an already vivid picture is not dulled to fit the range', () {
      final accent = ImageAccent.fromRgba(pixels([(600, 240, 40, 60, 255)]));

      expect(accent, isNotNull);
      expect(hsv(accent!).saturation, greaterThan(0.75));
    });

    test('the alpha channel is always opaque', () {
      final accent = ImageAccent.fromRgba(pixels([(400, 200, 60, 30, 255)]));
      expect(accent! >> 24 & 0xFF, 0xFF);
    });
  });

  group('pictures with no hue to give', () {
    test('a greyscale photograph has none', () {
      // A real answer rather than a failure: the caller falls back to the
      // background's own declared accent.
      expect(
        ImageAccent.fromRgba(
          pixels([
            (300, 20, 20, 20, 255),
            (300, 128, 128, 128, 255),
            (300, 240, 240, 240, 255),
          ]),
        ),
        isNull,
      );
    });

    test('a nearly black frame has none', () {
      expect(ImageAccent.fromRgba(pixels([(900, 4, 4, 6, 255)])), isNull);
    });

    test('transparent pixels do not vote', () {
      // A vivid colour behind full transparency is not in the picture.
      expect(
        ImageAccent.fromRgba(
          pixels([(500, 255, 0, 0, 0), (500, 30, 30, 30, 255)]),
        ),
        isNull,
      );
    });

    test('an empty buffer is not an error', () {
      expect(ImageAccent.fromRgba(Uint8List(0)), isNull);
      expect(ImageAccent.fromRgba(Uint8List(3)), isNull);
    });
  });

  group('reading a stored image', () {
    test('a missing file resolves to no accent rather than throwing', () async {
      expect(await ImageAccent.of('not-a-stored-image.png'), isNull);
    });

    test('a file that is not an image resolves the same way', () async {
      File('${temp.path}/broken.png').writeAsBytesSync([1, 2, 3, 4, 5]);
      expect(await ImageAccent.of('broken.png'), isNull);
    });

    test('an unsafe name never reaches the filesystem', () async {
      expect(await ImageAccent.of('../../etc/passwd'), isNull);
    });

    test('concurrent callers share one answer', () async {
      final answers = await Future.wait([
        ImageAccent.of('absent.png'),
        ImageAccent.of('absent.png'),
        ImageAccent.of('absent.png'),
      ]);
      expect(answers, [isNull, isNull, isNull]);
    });

    test('peek reports nothing before the answer is known', () async {
      expect(ImageAccent.peek('absent.png'), isNull);
      await ImageAccent.of('absent.png');
      // Still null, but now cached *as* null rather than as "not asked yet",
      // which is what stops a missing file being re-read on every rebuild.
      expect(ImageAccent.peek('absent.png'), isNull);
    });
  });
}
