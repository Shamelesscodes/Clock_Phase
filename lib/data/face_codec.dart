import 'dart:convert';

import '../domain/clock_element.dart';
import '../domain/clock_face.dart';
import '../domain/element_schema.dart';

/// Thrown when a payload cannot be read as a schema v1 clock face.
class FaceFormatException implements Exception {
  const FaceFormatException(this.message);
  final String message;

  @override
  String toString() => 'FaceFormatException: $message';
}

/// Reads and writes the `design.json` payload of schema v1.
///
/// Deliberately lenient about *missing* optional fields and strict about
/// *structural* errors: a face authored by a newer version should still open
/// with sensible defaults, but garbage should fail loudly rather than render
/// as an empty screen.
abstract final class FaceCodec {
  static const int supportedSchemaVersion = 1;

  static ClockFace decode(String source) => fromMap(decodeMap(source));

  /// Parses [source] as far as a document, without reading it as a face — for
  /// callers that also want to check the document itself.
  static Map<String, Object?> decodeMap(String source) {
    final Object? root;
    try {
      root = jsonDecode(source);
    } on FormatException catch (e) {
      throw FaceFormatException('Malformed JSON: ${e.message}');
    }
    if (root is! Map<String, Object?>) {
      throw const FaceFormatException('Root of design.json must be an object');
    }
    return root;
  }

  static String encode(ClockFace face, {bool pretty = true}) {
    final encoder = pretty
        ? const JsonEncoder.withIndent('  ')
        : const JsonEncoder();
    return encoder.convert(face.toJson());
  }

  static ClockFace fromMap(Map<String, Object?> root) {
    final id = _str(root['id']);
    final name = _str(root['name']);
    if (id == null || id.isEmpty) {
      throw const FaceFormatException('Missing required field: id');
    }
    if (name == null || name.isEmpty) {
      throw const FaceFormatException('Missing required field: name');
    }

    final schemaVersion = _int(root['schemaVersion']) ?? 1;
    if (schemaVersion > supportedSchemaVersion) {
      throw FaceFormatException(
        'Unsupported schema version $schemaVersion (this build reads v$supportedSchemaVersion)',
      );
    }

    return ClockFace(
      schemaVersion: schemaVersion,
      id: id,
      name: name,
      author: _author(root['author']),
      version: _str(root['version']) ?? '1.0.0',
      description: _str(root['description']) ?? '',
      license: _str(root['license']) ?? 'MIT',
      previewStyle: previewFromToken(_str(root['previewStyle'])),
      background: _background(root['background']),
      elements: _elements(root['elements']),
      metadata: _metadata(root['metadata']),
      variables: _namedStrings(root['variables'], expressions: true),
      paths: _namedStrings(root['paths']),
    );
  }

  /// A `name: value` block. A number is accepted where an expression is
  /// expected, and the optional leading `=` of an expression is dropped, so
  /// `cell: 0.2` and `cell: '=0.2'` mean the same thing.
  static Map<String, String> _namedStrings(
    Object? raw, {
    bool expressions = false,
  }) {
    if (raw is! Map) return const {};
    final out = <String, String>{};
    raw.forEach((key, value) {
      if (key is! String) return;
      var text = switch (value) {
        String() => value.trim(),
        num() when expressions => value.toString(),
        _ => null,
      };
      if (text == null) return;
      if (expressions && text.startsWith('=')) text = text.substring(1).trim();
      out[key] = text;
    });
    return Map.unmodifiable(out);
  }

  // ── field readers ───────────────────────────────────────────────────────

  static Author _author(Object? raw) {
    // Accepts both the object form and the legacy bare-string form.
    if (raw is Map<String, Object?>) {
      return Author(
        name: _str(raw['name']) ?? 'Unknown',
        id: _str(raw['id']) ?? '',
      );
    }
    if (raw is String && raw.isNotEmpty) return Author(name: raw);
    return const Author(name: 'Unknown');
  }

  static ClockBackground _background(Object? raw) {
    if (raw is! Map<String, Object?>) return kDefaultBackground;
    final type = (_str(raw['type']) ?? 'radial_glow').toLowerCase();

    switch (type) {
      case 'solid':
        return SolidBackground(
          parseColorHex(_str(raw['color']), fallback: 0xFF0B0C10),
        );

      case 'gradient_linear':
        final list = raw['colors'];
        final colors = <int>[
          if (list is List)
            for (final item in list)
              if (item is String) parseColorHex(item, fallback: 0xFF0B0C10),
        ];
        if (colors.length < 2) {
          return const LinearGradientBackground([0xFF0B0C10, 0xFF12141C]);
        }
        return LinearGradientBackground(colors);

      case 'image':
        final name = _str(raw['image'])?.trim() ?? '';
        // A background naming no image is a solid canvas, not an error: it is
        // what a face looks like after its picture was deleted, and losing the
        // whole design over a missing file would be worse than losing the
        // photograph. The *name* is left to the validator, which rejects
        // anything that is not a plain filename.
        if (name.isEmpty) {
          return SolidBackground(
            parseColorHex(_str(raw['canvasColor']), fallback: 0xFF000000),
          );
        }
        return ImageBackground(
          image: name,
          fit: imageFitFromToken(_str(raw['fit'])),
          opacity: (_double(raw['opacity']) ?? 1.0).clamp(0.0, 1.0),
          overlayColor: parseColorHex(
            _str(raw['overlayColor']),
            fallback: 0xFF000000,
          ),
          overlayOpacity: (_double(raw['overlayOpacity']) ?? 0.28).clamp(
            0.0,
            1.0,
          ),
          canvasColor: parseColorHex(
            _str(raw['canvasColor']),
            fallback: 0xFF000000,
          ),
        );

      default:
        return RadialGlowBackground(
          canvasColor: parseColorHex(
            _str(raw['canvasColor']),
            fallback: 0xFF0B0C10,
          ),
          surfaceColor: parseColorHex(
            _str(raw['surfaceColor']),
            fallback: 0xFF12141C,
          ),
          accentGlow: parseColorHex(_str(raw['accentGlow'])),
        );
    }
  }

  static List<ClockElement> _elements(Object? raw) {
    if (raw is! List) return const [];
    final out = <ClockElement>[];
    for (var i = 0; i < raw.length; i++) {
      final item = raw[i];
      if (item is! Map<String, Object?>) continue;
      final element = _element(item, i);
      // Unknown element types are skipped rather than fatal, so a face using
      // a future element kind still shows everything else it contains.
      if (element != null) out.add(element);
    }
    return out;
  }

  /// Reads one element through its type's schema, which owns every default,
  /// alias and binding rule — the codec only picks the type and the id.
  static ClockElement? _element(Map<String, Object?> obj, int index) {
    final kind = kindFromToken(_str(obj['type']));
    if (kind == null) return null;
    return ElementSchema.of(
      kind,
    ).decode(obj, id: _str(obj['id']) ?? 'element_$index');
  }

  static Map<String, String> _metadata(Object? raw) {
    if (raw is! Map) return const {};
    final out = <String, String>{};
    raw.forEach((key, value) {
      if (key is String && value != null) out[key] = value.toString();
    });
    return out;
  }

  // ── primitive coercion ──────────────────────────────────────────────────

  static String? _str(Object? v) => v is String ? v : null;
  static int? _int(Object? v) => switch (v) {
    int() => v,
    double() => v.round(),
    String() => int.tryParse(v),
    _ => null,
  };
  static double? _double(Object? v) => switch (v) {
    double() => v,
    int() => v.toDouble(),
    String() => double.tryParse(v),
    _ => null,
  };
}
