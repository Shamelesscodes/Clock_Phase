import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openclock/data/face_codec.dart';
import 'package:openclock/data/package/clock_package.dart';
import 'package:openclock/domain/clock_element.dart';
import 'package:openclock/domain/clock_face.dart';

const sampleFace = ClockFace(
  id: 'sample',
  name: 'Sample Face',
  author: Author(name: 'Tester', id: 't1'),
  elements: [
    TimeElement(id: 't'),
    DateElement(id: 'd'),
  ],
  metadata: {'category': 'Test'},
);

List<int> zipOf(Map<String, String> entries) {
  final archive = Archive();
  for (final entry in entries.entries) {
    final data = utf8.encode(entry.value);
    archive.addFile(ArchiveFile(entry.key, data.length, data));
  }
  return ZipEncoder().encode(archive)!;
}

void main() {
  group('round trip', () {
    test('encodes and decodes a face', () {
      final decoded = ClockPackage.decode(ClockPackage.encode(sampleFace));
      expect(decoded.id, 'sample');
      expect(decoded.name, 'Sample Face');
      expect(decoded.author.name, 'Tester');
      expect(decoded.elements, hasLength(2));
    });

    test('the bundle contains both a manifest and a design', () {
      final archive = ZipDecoder().decodeBytes(ClockPackage.encode(sampleFace));
      expect(archive.files.map((f) => f.name).toSet(), {
        ClockPackage.manifestEntry,
        ClockPackage.designEntry,
      });
    });

    test('the manifest carries the metadata a catalog would index', () {
      final archive = ZipDecoder().decodeBytes(ClockPackage.encode(sampleFace));
      final entry = archive.files.firstWhere(
        (f) => f.name == ClockPackage.manifestEntry,
      );
      final manifest =
          jsonDecode(utf8.decode(entry.content as List<int>))
              as Map<String, Object?>;

      expect(manifest['packageVersion'], ClockPackage.packageVersion);
      expect(manifest['id'], 'sample');
      expect(manifest['category'], 'Test');
      expect(manifest['license'], 'MIT');
    });
  });

  group('Zip-Slip protection', () {
    test('isSafeEntryPath rejects traversal and absolute paths', () {
      expect(ClockPackage.isSafeEntryPath('design.json'), isTrue);
      expect(ClockPackage.isSafeEntryPath('nested/design.json'), isTrue);

      expect(ClockPackage.isSafeEntryPath('../design.json'), isFalse);
      expect(ClockPackage.isSafeEntryPath('a/../../etc/passwd'), isFalse);
      expect(ClockPackage.isSafeEntryPath('/etc/passwd'), isFalse);
      expect(ClockPackage.isSafeEntryPath(r'..\windows\system32'), isFalse);
      expect(ClockPackage.isSafeEntryPath(r'C:\windows\system32'), isFalse);
      expect(ClockPackage.isSafeEntryPath(''), isFalse);
    });

    test('a package containing a traversal path is refused entirely', () {
      final bytes = zipOf({
        '../../evil.txt': 'pwned',
        ClockPackage.designEntry: FaceCodec.encode(sampleFace),
      });
      expect(
        () => ClockPackage.decode(bytes),
        throwsA(
          isA<PackageException>().having(
            (e) => e.message,
            'message',
            contains('unsafe'),
          ),
        ),
      );
    });

    test('an absolute-path entry is refused even alongside a valid design', () {
      final bytes = zipOf({
        '/etc/passwd': 'root',
        ClockPackage.designEntry: FaceCodec.encode(sampleFace),
      });
      expect(
        () => ClockPackage.decode(bytes),
        throwsA(isA<PackageException>()),
      );
    });
  });

  group('resource limits', () {
    test('rejects a package over the total size cap', () {
      final oversized = List.filled(ClockPackage.maxPackageBytes + 1, 0);
      expect(
        () => ClockPackage.decode(oversized),
        throwsA(
          isA<PackageException>().having(
            (e) => e.message,
            'message',
            contains('limit'),
          ),
        ),
      );
    });

    test('rejects an entry over the per-entry cap', () {
      // Highly compressible, so the archive stays small while the declared
      // uncompressed size is large — the shape of a zip bomb.
      final bytes = zipOf({
        ClockPackage.designEntry: FaceCodec.encode(sampleFace),
        'payload.txt': 'A' * (ClockPackage.maxEntryBytes + 10),
      });
      expect(bytes.length, lessThan(ClockPackage.maxPackageBytes));
      expect(
        () => ClockPackage.decode(bytes),
        throwsA(
          isA<PackageException>().having(
            (e) => e.message,
            'message',
            contains('per-entry'),
          ),
        ),
      );
    });

    test('rejects a package with too many entries', () {
      final entries = {
        ClockPackage.designEntry: FaceCodec.encode(sampleFace),
        for (var i = 0; i < ClockPackage.maxEntryCount; i++) 'pad$i.txt': 'x',
      };
      expect(
        () => ClockPackage.decode(zipOf(entries)),
        throwsA(isA<PackageException>()),
      );
    });
  });

  group('malformed input', () {
    test('rejects bytes that are not a ZIP archive', () {
      expect(
        () => ClockPackage.decode(utf8.encode('this is not a zip file at all')),
        throwsA(
          isA<PackageException>().having(
            (e) => e.message,
            'message',
            contains('readable'),
          ),
        ),
      );
    });

    test('rejects an archive with no design.json', () {
      final bytes = zipOf({ClockPackage.manifestEntry: '{}'});
      expect(
        () => ClockPackage.decode(bytes),
        throwsA(
          isA<PackageException>().having(
            (e) => e.message,
            'message',
            contains('missing'),
          ),
        ),
      );
    });

    test('rejects a design that fails validation', () {
      final bytes = zipOf({ClockPackage.designEntry: '{"id":"","name":""}'});
      expect(
        () => ClockPackage.decode(bytes),
        throwsA(isA<PackageException>()),
      );
    });

    test(
      'sanitizes a design with out-of-range geometry rather than failing',
      () {
        const messy = ClockFace(
          id: 'messy',
          name: 'Messy',
          author: Author(name: 'Tester'),
          elements: [TimeElement(id: 't', xRatio: 0.99, yRatio: 0.99)],
        );
        final decoded = ClockPackage.decode(ClockPackage.encode(messy));
        expect(decoded.elements.single.xRatio, inInclusiveRange(0.0, 1.0));
      },
    );
  });
}
