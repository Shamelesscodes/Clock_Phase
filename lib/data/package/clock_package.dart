import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;

import '../../domain/clock_face.dart';
import '../face_codec.dart';
import '../face_validator.dart';
import '../image_store.dart';

class PackageException implements Exception {
  const PackageException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Reads and writes `.clock` packages — ZIP bundles of `manifest.json` plus
/// `design.json`.
///
/// Every guard in here exists because a `.clock` file is something a user
/// receives from a stranger. The format carries no executable content, so the
/// attack surface is the *archive*, not the design: path traversal on
/// extraction, and decompression bombs. Both are handled before any bytes are
/// written or parsed.
abstract final class ClockPackage {
  static const String extension = 'clock';
  static const String manifestEntry = 'manifest.json';
  static const String designEntry = 'design.json';

  /// Directory inside the archive that carries a face's own images.
  static const String imageFolder = 'images';

  // Raised from 5MB/2MB now that a package may carry a photograph. Still far
  // below what a modern camera produces, which is the point: a clock face is
  // a design, and a design that needs eight megabytes of picture is being
  // asked to be a wallpaper.
  static const int maxPackageBytes = 12 * 1024 * 1024;
  static const int maxEntryBytes = 8 * 1024 * 1024;
  static const int maxEntryCount = 16;
  static const int packageVersion = 1;

  // ── export ──────────────────────────────────────────────────────────────

  /// Writes the package, pulling in any image the face refers to.
  ///
  /// Asynchronous because the image lives on disk. A face without one encodes
  /// identically to before, so an existing `.clock` is bit-for-bit the same
  /// file it always was.
  static Future<List<int>> encodeWithAssets(
    ClockFace face, {
    DateTime? createdAt,
  }) async {
    final background = face.background;
    if (background is! ImageBackground) {
      return encode(face, createdAt: createdAt);
    }

    final bytes = await FaceImageStore.readBytes(background.image);
    return encode(
      face,
      createdAt: createdAt,
      images: bytes == null ? const {} : {background.image: bytes},
    );
  }

  static List<int> encode(
    ClockFace face, {
    DateTime? createdAt,
    Map<String, List<int>> images = const {},
  }) {
    final manifest = {
      'packageVersion': packageVersion,
      'schemaVersion': face.schemaVersion,
      'id': face.id,
      'name': face.name,
      'author': face.author.toJson(),
      'version': face.version,
      'description': face.description,
      'license': face.license,
      'category': face.category,
      'createdAt': (createdAt ?? DateTime.now()).toUtc().toIso8601String(),
      'generator': 'Clock Phase (Flutter)',
    };

    final archive = Archive()
      ..addFile(
        _entry(
          manifestEntry,
          const JsonEncoder.withIndent('  ').convert(manifest),
        ),
      )
      ..addFile(_entry(designEntry, FaceCodec.encode(face)));

    for (final entry in images.entries) {
      // Only names the store itself would have written. An image name that
      // failed this check could not have been read back on the other side
      // anyway, and writing it would put an attacker-chosen path in an archive
      // this app produced.
      if (!FaceImageStore.isSafeName(entry.key)) continue;
      archive.addFile(
        ArchiveFile(
          '$imageFolder/${entry.key}',
          entry.value.length,
          entry.value,
        ),
      );
    }

    final bytes = ZipEncoder().encode(archive);
    if (bytes == null) {
      throw const PackageException('Failed to encode the .clock package.');
    }
    return bytes;
  }

  static ArchiveFile _entry(String name, String content) {
    final data = utf8.encode(content);
    return ArchiveFile(name, data.length, data);
  }

  /// Writes the package to [directory] and returns the file.
  static Future<File> writeTo(
    ClockFace face,
    Directory directory, {
    String? fileName,
  }) async {
    final safeName = _sanitizeFileName(fileName ?? face.name);
    final file = File(p.join(directory.path, '$safeName.$extension'));
    await file.writeAsBytes(await encodeWithAssets(face), flush: true);
    return file;
  }

  // ── import ──────────────────────────────────────────────────────────────

  static Future<ClockFace> readFile(File file) async {
    final length = await file.length();
    if (length > maxPackageBytes) {
      throw PackageException(
        'Package is ${_mb(length)} MB, over the ${_mb(maxPackageBytes)} MB limit.',
      );
    }
    final bytes = await file.readAsBytes();
    final face = decode(bytes);
    await _materializeImages(bytes, face);
    return face;
  }

  /// Copies a package's images into the app's store, if it brought any.
  ///
  /// Every byte goes through [FaceImageStore.importBytes], which is the same
  /// gate a hand-picked file passes: magic-number check, decode check, and a
  /// name derived from the content rather than from the archive. So a package
  /// cannot choose where its picture lands or what it is called, and the name
  /// it recorded in the design has to be the one the content produces — a
  /// package whose design points at bytes it did not carry simply renders
  /// without a photograph.
  static Future<void> _materializeImages(
    List<int> bytes,
    ClockFace face,
  ) async {
    final background = face.background;
    if (background is! ImageBackground) return;
    if (await FaceImageStore.resolve(background.image) != null) return;

    final Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(bytes, verify: true);
    } on Object {
      return;
    }

    for (final entry in archive.files) {
      if (!entry.isFile) continue;
      if (p.dirname(entry.name.replaceAll('\\', '/')) != imageFolder) continue;
      if (p.basename(entry.name) != background.image) continue;
      if (entry.size > maxEntryBytes) continue;

      final content = entry.content;
      if (content is! List<int>) continue;
      try {
        final stored = await FaceImageStore.importBytes(content);
        // A mismatch means the archive's design named one picture and its
        // payload was another. Nothing is rewritten to paper over that; the
        // face keeps the name it declared and renders without the image.
        if (stored != background.image) {
          await FaceImageStore.remove(stored);
        }
      } on Object {
        // Not an image, or not a decodable one. The face still imports.
      }
      return;
    }
  }

  static ClockFace decode(List<int> bytes) {
    if (bytes.length > maxPackageBytes) {
      throw PackageException(
        'Package is ${_mb(bytes.length)} MB, over the ${_mb(maxPackageBytes)} MB limit.',
      );
    }

    final Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(bytes, verify: true);
    } on Object {
      throw const PackageException('File is not a readable .clock archive.');
    }

    if (archive.files.length > maxEntryCount) {
      throw PackageException(
        'Package contains ${archive.files.length} entries, over the '
        'limit of $maxEntryCount.',
      );
    }

    String? designJson;
    for (final entry in archive.files) {
      // Reject traversal on *every* entry, even ones we do not intend to
      // read. Refusing the whole archive is the safe response to a package
      // that contains a malicious path at all.
      if (!isSafeEntryPath(entry.name)) {
        throw PackageException(
          'Package contains an unsafe path: ${entry.name}',
        );
      }
      if (!entry.isFile) continue;

      // Checked against the *declared* uncompressed size before touching the
      // content, so a zip bomb is rejected without being inflated.
      if (entry.size > maxEntryBytes) {
        throw PackageException(
          'Entry "${entry.name}" is ${_mb(entry.size)} MB, over the '
          '${_mb(maxEntryBytes)} MB per-entry limit.',
        );
      }

      if (p.basename(entry.name) == designEntry) {
        final content = entry.content;
        if (content is List<int>) {
          designJson = utf8.decode(content, allowMalformed: true);
        }
      }
    }

    if (designJson == null) {
      throw const PackageException('Package is missing $designEntry.');
    }

    final result = FaceValidator.validateJson(designJson);
    if (result case ValidationFailure(:final messages)) {
      throw PackageException('Invalid design: ${messages.first}');
    }
    return FaceValidator.sanitize(FaceCodec.decode(designJson));
  }

  /// Rejects absolute paths, drive letters, and any `..` segment.
  ///
  /// The classic Zip-Slip is an entry named `../../../etc/passwd`; on Windows
  /// the equivalents are `C:\...` and backslash separators, so both slash
  /// styles are normalized before the check.
  static bool isSafeEntryPath(String name) {
    if (name.isEmpty) return false;
    final normalized = name.replaceAll('\\', '/');

    if (normalized.startsWith('/')) return false;
    if (RegExp(r'^[A-Za-z]:').hasMatch(normalized)) return false;
    if (normalized.contains('\u0000')) return false;

    for (final segment in normalized.split('/')) {
      if (segment == '..') return false;
    }
    return true;
  }

  static String _sanitizeFileName(String raw) {
    final cleaned = raw
        .replaceAll(RegExp(r'[^A-Za-z0-9 _-]'), '')
        .trim()
        .replaceAll(RegExp(r'\s+'), '_');
    return cleaned.isEmpty ? 'clockface' : cleaned;
  }

  static String _mb(int bytes) => (bytes / (1024 * 1024)).toStringAsFixed(1);
}
