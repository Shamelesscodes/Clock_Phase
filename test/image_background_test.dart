import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openclock/data/face_codec.dart';
import 'package:openclock/data/face_validator.dart';
import 'package:openclock/data/image_store.dart';
import 'package:openclock/data/package/clock_package.dart';
import 'package:openclock/domain/clock_face.dart';
import 'package:openclock/features/standby/widget_pane.dart';

/// A real, decodable PNG, drawn rather than bundled so the repository does not
/// carry a fixture image around.
Future<Uint8List> samplePng({int size = 24, int color = 0xFF3355FF}) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(
    Rect.fromLTWH(0, 0, size.toDouble(), size.toDouble()),
    Paint()..color = Color(color),
  );
  final image = recorder.endRecording().toImageSync(size, size);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}

ClockFace faceWith(ClockBackground background) => ClockFace(
  id: 'photo_face',
  name: 'Photo Face',
  author: const Author(name: 'Test'),
  background: background,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory temp;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('openclock_images');
    FaceImageStore.directoryOverride = temp;
  });

  tearDown(() {
    FaceImageStore.directoryOverride = null;
    if (temp.existsSync()) temp.deleteSync(recursive: true);
  });

  group('image names', () {
    test('a plain filename with a known extension is accepted', () {
      expect(FaceImageStore.isSafeName('a1b2c3d4e5f60718.png'), isTrue);
      expect(FaceImageStore.isSafeName('photo.JPG'), isTrue);
      expect(FaceImageStore.isSafeName('shot.webp'), isTrue);
    });

    test('anything that could reach outside the store is not', () {
      // The one field in the schema that names something on the filesystem, so
      // this is the check that decides whether a stranger's `.clock` can point
      // the app at a file its user never offered.
      for (final name in [
        '../../../etc/passwd',
        '/etc/passwd.png',
        r'C:\Windows\win.ini',
        r'..\secrets.png',
        'nested/photo.png',
        '.hidden.png',
        'photo.png ',
        'my photo.png',
        'photo',
        'photo.svg',
        'photo.gif',
        'script.png.exe',
        '',
      ]) {
        expect(
          FaceImageStore.isSafeName(name),
          isFalse,
          reason: 'accepted "$name"',
        );
      }
    });
  });

  group('importing', () {
    test('a real PNG is stored under a content-derived name', () async {
      final name = await FaceImageStore.importBytes(await samplePng());
      expect(FaceImageStore.isSafeName(name), isTrue);
      expect(name, endsWith('.png'));
      expect(await FaceImageStore.resolve(name), isNotNull);
    });

    test('the same picture twice is stored once', () async {
      final bytes = await samplePng();
      final first = await FaceImageStore.importBytes(bytes);
      final second = await FaceImageStore.importBytes(bytes);
      expect(first, second);
      expect(temp.listSync(), hasLength(1));
    });

    test('different pictures get different names', () async {
      final a = await FaceImageStore.importBytes(await samplePng());
      final b = await FaceImageStore.importBytes(
        await samplePng(color: 0xFFFF0000),
      );
      expect(a, isNot(b));
    });

    test('a file that is not an image is refused', () async {
      // The extension is a claim; the magic number is the fact.
      await expectLater(
        FaceImageStore.importBytes(
          Uint8List.fromList('#!/bin/sh\necho hi\n'.codeUnits),
        ),
        throwsA(isA<ImageRejected>()),
      );
      expect(temp.listSync(), isEmpty);
    });

    test('a correct header over a corrupt body is refused', () async {
      final bytes = Uint8List.fromList([
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, // PNG signature
        ...List.filled(64, 0x00),
      ]);
      await expectLater(
        FaceImageStore.importBytes(bytes),
        throwsA(isA<ImageRejected>()),
      );
    });

    test('an oversized file is refused before anything is written', () async {
      await expectLater(
        FaceImageStore.importBytes(Uint8List(FaceImageStore.maxBytes + 1)),
        throwsA(isA<ImageRejected>()),
      );
      expect(temp.listSync(), isEmpty);
    });

    test('resolving a name the store did not write returns nothing', () async {
      expect(await FaceImageStore.resolve('../escape.png'), isNull);
      expect(await FaceImageStore.resolve('never_written.png'), isNull);
    });
  });

  group('serialization', () {
    test('an image background round-trips through the codec', () {
      const background = ImageBackground(
        image: 'deadbeefdeadbeef.jpg',
        fit: ImageFitMode.contain,
        opacity: 0.8,
        overlayColor: 0xFF102030,
        overlayOpacity: 0.4,
        canvasColor: 0xFF010203,
      );

      final decoded = FaceCodec.decode(FaceCodec.encode(faceWith(background)));
      expect(decoded.background, background);
    });

    test('a background naming no image decodes as its canvas colour', () {
      // What a face looks like after its picture was deleted. Losing the whole
      // design over a missing file would be worse than losing the photograph.
      final decoded = FaceCodec.fromMap({
        'id': 'x',
        'name': 'X',
        'background': {
          'type': 'image',
          'image': '',
          'canvasColor': '#FF112233',
        },
      });
      expect(decoded.background, isA<SolidBackground>());
      expect(decoded.background.dominantColor, 0xFF112233);
    });

    test('out-of-range opacities are clamped on the way in', () {
      final decoded = FaceCodec.fromMap({
        'id': 'x',
        'name': 'X',
        'background': {
          'type': 'image',
          'image': 'abcdefabcdefabcd.png',
          'opacity': 4.0,
          'overlayOpacity': -1.0,
        },
      });
      final background = decoded.background as ImageBackground;
      expect(background.opacity, 1.0);
      expect(background.overlayOpacity, 0.0);
    });
  });

  group('validation', () {
    test('a safe image name passes', () {
      final face = faceWith(
        const ImageBackground(image: 'a1b2c3d4e5f60718.png'),
      );
      expect(FaceValidator.validate(face).errors, isEmpty);
    });

    test('a traversal path is rejected rather than repaired', () {
      final face = faceWith(
        const ImageBackground(image: '../../../etc/passwd'),
      );
      final result = FaceValidator.validate(face);
      expect(result.isValid, isFalse);
      expect(result.errors.single, contains('plain image filename'));
    });

    test('sanitizing drops the image and keeps the canvas', () {
      final face = faceWith(
        const ImageBackground(image: '/etc/shadow', canvasColor: 0xFF223344),
      );
      final safe = FaceValidator.sanitize(face);
      expect(safe.background, isA<SolidBackground>());
      expect(safe.background.dominantColor, 0xFF223344);
    });
  });

  group('packages', () {
    test('a face carries its photograph with it', () async {
      final name = await FaceImageStore.importBytes(await samplePng());
      final face = faceWith(ImageBackground(image: name));

      final bytes = await ClockPackage.encodeWithAssets(face);

      // Round-tripped through a store that has never seen the image, which is
      // what receiving a stranger's `.clock` looks like.
      final other = Directory.systemTemp.createTempSync('openclock_other');
      addTearDown(() => other.deleteSync(recursive: true));
      FaceImageStore.directoryOverride = other;

      final file = File('${other.path}/face.clock')..writeAsBytesSync(bytes);
      final imported = await ClockPackage.readFile(file);

      expect(imported.background, isA<ImageBackground>());
      expect((imported.background as ImageBackground).image, name);
      expect(await FaceImageStore.resolve(name), isNotNull);
    });

    test(
      'a package whose payload is not an image imports without one',
      () async {
        // The design names a picture the archive does not actually carry, or
        // carries as something else. The face still opens; it just has no photo.
        final face = faceWith(
          const ImageBackground(image: 'ffffffffffffffff.png'),
        );
        final bytes = await ClockPackage.encodeWithAssets(face);

        final file = File('${temp.path}/face.clock')..writeAsBytesSync(bytes);
        final imported = await ClockPackage.readFile(file);

        expect(
          (imported.background as ImageBackground).image,
          'ffffffffffffffff.png',
        );
        expect(await FaceImageStore.resolve('ffffffffffffffff.png'), isNull);
      },
    );

    test('a face without an image carries no image entries', () async {
      // A design that has no photograph produces the same two-entry archive it
      // always did, so nothing about the existing format changed underneath.
      final bytes = await ClockPackage.encodeWithAssets(
        faceWith(const SolidBackground(0xFF000000)),
      );
      final file = File('${temp.path}/plain.clock')..writeAsBytesSync(bytes);
      final imported = await ClockPackage.readFile(file);

      expect(imported.background, isA<SolidBackground>());
      expect(temp.listSync().whereType<File>(), hasLength(1));
    });
  });

  group('photo slideshow', () {
    test('the slide is a function of the clock, not a timer', () {
      // Advancing off the tick the ambient screen already runs is what lets
      // the tile cost nothing to hold still between changes.
      expect(PhotosTile.slideIndex(DateTime(2026, 8, 14, 2, 0), 3, 2), 0);
      expect(PhotosTile.slideIndex(DateTime(2026, 8, 14, 2, 1), 3, 2), 0);
      expect(PhotosTile.slideIndex(DateTime(2026, 8, 14, 2, 2), 3, 2), 1);
      expect(PhotosTile.slideIndex(DateTime(2026, 8, 14, 2, 4), 3, 2), 2);
      expect(PhotosTile.slideIndex(DateTime(2026, 8, 14, 2, 6), 3, 2), 0);
    });

    test('a longer interval holds each picture for longer', () {
      // Fifteen minutes a slide, so the picture changes on the quarter hour
      // and not between. Which index a given quarter lands on falls out of the
      // minute of the day, so the assertions are about when it *changes*
      // rather than about a number.
      int at(int hour, int minute) =>
          PhotosTile.slideIndex(DateTime(2026, 8, 14, hour, minute), 3, 15);

      expect(at(2, 14), at(2, 0));
      expect(at(2, 15), isNot(at(2, 14)));
      expect(at(2, 29), at(2, 15));
      expect(at(2, 30), isNot(at(2, 15)));
      // Three pictures, so the fourth quarter is the first one again.
      expect(at(2, 45), at(2, 0));
    });

    test('a one-minute interval advances on every tick', () {
      expect(PhotosTile.slideIndex(DateTime(2026, 8, 14, 2, 0), 3, 1), 0);
      expect(PhotosTile.slideIndex(DateTime(2026, 8, 14, 2, 1), 3, 1), 1);
      expect(PhotosTile.slideIndex(DateTime(2026, 8, 14, 2, 2), 3, 1), 2);
    });

    test('it stays in range whatever it is asked', () {
      expect(PhotosTile.slideIndex(DateTime(2026, 8, 14, 23, 59), 1, 2), 0);
      expect(PhotosTile.slideIndex(DateTime(2026, 8, 14, 23, 59), 0, 2), 0);
      // An interval of zero is reachable from settings written by an older
      // build, and dividing by it would take the whole screen down.
      expect(PhotosTile.slideIndex(DateTime(2026, 8, 14, 23, 59), 3, 0), 2);
      expect(PhotosTile.slideIndex(DateTime(2026, 8, 14, 23, 59), 3, -5), 2);
    });
  });
}
