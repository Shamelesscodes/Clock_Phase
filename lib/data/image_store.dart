import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Thrown when a picked file is not something this app is willing to store.
class ImageRejected implements Exception {
  const ImageRejected(this.message);
  final String message;

  @override
  String toString() => message;
}

/// The app's own copy of every image a face or a widget refers to.
///
/// Faces are shared as `.clock` packages, so an image referenced by absolute
/// path would break the moment the package left the device — and a path
/// pointing anywhere on the filesystem is not something to write into a
/// document that strangers exchange. Instead every image is copied into a
/// directory the app owns and referred to by a bare filename, which is the
/// only form the schema accepts.
///
/// Nothing here trusts the picker. A file arrives as bytes, is checked against
/// the magic numbers of the three formats the engine can decode, is required
/// to actually decode, and is only then written — under a name derived from
/// its own content rather than from whatever it was called.
abstract final class FaceImageStore {
  /// Directory name under the app's documents directory.
  static const String folder = 'face_images';

  /// Refused above this. A nightstand app has no business holding a 40MP
  /// original, and the decoded form is what actually costs memory.
  static const int maxBytes = 8 * 1024 * 1024;

  /// Formats the Flutter engine can decode on every platform this ships to.
  /// GIF and BMP are deliberately absent: animated wallpaper on a display
  /// that stays lit for hours is the opposite of what this app is for.
  static const Map<String, String> allowedExtensions = {
    'jpg': 'image/jpeg',
    'jpeg': 'image/jpeg',
    'png': 'image/png',
    'webp': 'image/webp',
  };

  static Directory? _directory;

  /// Overrides the storage location. Tests set this; nothing else should.
  static set directoryOverride(Directory? value) => _directory = value;

  static Future<Directory> directory() async {
    final cached = _directory;
    if (cached != null) return cached;
    final documents = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(documents.path, folder));
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return _directory = dir;
  }

  /// Whether [name] is a plain filename this store could have written.
  ///
  /// The check a face has to pass on import: no directories, no traversal, no
  /// absolute or drive-qualified paths, and an extension from the list above.
  /// A face that names anything else is rejected rather than repaired,
  /// because a path is the one field in the schema where being lenient would
  /// mean reading a file the user never offered.
  static bool isSafeName(String name) {
    if (name.isEmpty || name.length > 128) return false;
    if (name.contains('/') || name.contains('\\')) return false;
    // Rejected by code unit rather than by literal: whitespace, control
    // characters, and a leading dot are all ways to name something the
    // store did not write. Written as a code-unit range rather than as a
    // set of character literals: a space that turns into some other
    // invisible byte on its way into the source is exactly the kind of
    // edit that silently switches this check off.
    if (name.startsWith('.')) return false;
    for (final unit in name.codeUnits) {
      if (unit <= 0x20 || unit == 0x7F) return false;
    }
    if (name != p.basename(name)) return false;
    final extension = p.extension(name).replaceFirst('.', '').toLowerCase();
    return allowedExtensions.containsKey(extension);
  }

  /// The format [bytes] actually are, from their magic number — not from the
  /// extension, which is a claim rather than a fact.
  static String? sniffExtension(List<int> bytes) {
    if (bytes.length < 12) return null;
    if (bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF) return 'jpg';
    if (bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      return 'png';
    }
    // RIFF....WEBP
    if (bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return 'webp';
    }
    return null;
  }

  /// Copies [source] into the store and returns the name to reference it by.
  static Future<String> importFile(File source) async {
    final length = await source.length();
    if (length > maxBytes) {
      throw ImageRejected(
        'Image is ${_mb(length)} MB, over the ${_mb(maxBytes)} MB limit.',
      );
    }
    return importBytes(await source.readAsBytes());
  }

  /// Validates [bytes] and writes them under a content-derived name.
  ///
  /// Re-importing the same picture returns the same name and writes nothing,
  /// so a photo used as both a background and a widget slide is stored once.
  static Future<String> importBytes(List<int> bytes) async {
    if (bytes.length > maxBytes) {
      throw ImageRejected(
        'Image is ${_mb(bytes.length)} MB, over the ${_mb(maxBytes)} MB limit.',
      );
    }
    final extension = sniffExtension(bytes);
    if (extension == null) {
      throw const ImageRejected('That file is not a JPEG, PNG, or WebP image.');
    }

    // Decoded before it is stored, not when it is first drawn. A file with a
    // correct header and a corrupt body would otherwise be discovered as a
    // blank clock face at three in the morning.
    await _verifyDecodes(bytes);

    final name = '${_digest(bytes)}.$extension';
    final file = File(p.join((await directory()).path, name));
    if (!file.existsSync()) {
      await file.writeAsBytes(bytes, flush: true);
    }
    return name;
  }

  /// The file behind [name], or null when it is unsafe or absent.
  static Future<File?> resolve(String name) async {
    if (!isSafeName(name)) return null;
    final file = File(p.join((await directory()).path, name));
    return file.existsSync() ? file : null;
  }

  static Future<Uint8List?> readBytes(String name) async =>
      (await resolve(name))?.readAsBytes();

  /// Deletes [name] if it is one of ours. Missing files are not an error.
  static Future<void> remove(String name) async {
    await (await resolve(name))?.delete();
  }

  static Future<List<String>> listAll() async {
    final dir = await directory();
    return [
      for (final entity in dir.listSync())
        if (entity is File && isSafeName(p.basename(entity.path)))
          p.basename(entity.path),
    ]..sort();
  }

  static Future<void> _verifyDecodes(List<int> bytes) async {
    try {
      final codec = await ui.instantiateImageCodec(
        Uint8List.fromList(bytes),
        // One pixel is enough to prove the file decodes, and asking for a
        // thumbnail keeps a 12MP import from briefly allocating 48MB just to
        // be validated.
        targetWidth: 8,
      );
      (await codec.getNextFrame()).image.dispose();
      codec.dispose();
    } on Object {
      throw const ImageRejected('That image could not be decoded.');
    }
  }

  /// Two 32-bit FNV-1a passes over the bytes, as 16 hex digits.
  ///
  /// A content hash rather than the original filename, so two imports of the
  /// same picture collapse to one file and no user-supplied string ever
  /// reaches the filesystem. Not a cryptographic digest and not used as one —
  /// this names a file the app itself just wrote, and a collision would show
  /// the wrong picture, not run anything. Two accumulators with different
  /// offsets, and the length folded in, is enough to make an accidental
  /// collision between two photos vanishingly unlikely.
  static String _digest(List<int> bytes) {
    const prime = 0x01000193;
    var forward = 0x811c9dc5;
    var reverse = 0x01000193;
    for (var i = 0; i < bytes.length; i++) {
      forward = ((forward ^ bytes[i]) * prime) & 0xFFFFFFFF;
      reverse = ((reverse ^ bytes[bytes.length - 1 - i]) * prime) & 0xFFFFFFFF;
    }
    forward = ((forward ^ bytes.length) * prime) & 0xFFFFFFFF;
    return forward.toRadixString(16).padLeft(8, '0') +
        reverse.toRadixString(16).padLeft(8, '0');
  }

  static String _mb(int bytes) => (bytes / (1024 * 1024)).toStringAsFixed(1);
}
