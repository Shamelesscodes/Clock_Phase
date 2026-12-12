import '../domain/clock_element.dart';
import '../domain/clock_face.dart';
import '../domain/element_schema.dart';
import '../domain/expression_evaluator.dart';
import '../domain/path_data.dart';
import 'face_codec.dart';
import 'image_store.dart';

/// Outcome of validating an untrusted face payload.
sealed class ValidationResult {
  const ValidationResult({this.warnings = const []});

  bool get isValid => this is ValidationSuccess;
  List<String> get errors => switch (this) {
    ValidationSuccess() => const [],
    ValidationFailure(:final messages) => messages,
  };

  /// Things that do not stop a face from loading but are almost certainly not
  /// what its author meant: a misspelled key, an expression on a property that
  /// ignores it. Never a reason to reject a face — a stranger's design with a
  /// harmless typo should still open — only something to tell whoever is
  /// editing it.
  final List<String> warnings;
}

final class ValidationSuccess extends ValidationResult {
  const ValidationSuccess({super.warnings});
}

final class ValidationFailure extends ValidationResult {
  const ValidationFailure(this.messages, {super.warnings});
  final List<String> messages;
}

/// Structural safety checks applied to every face that crosses a trust
/// boundary — imported `.clock` packages, pasted JSON, or anything read off
/// disk that the editor did not just produce.
///
/// Faces are pure data, so the risk here is resource exhaustion rather than
/// code execution: a face with 100k elements or a 10MB string would freeze
/// the render loop. These caps mirror `docs/security.md`.
abstract final class FaceValidator {
  static const int maxElementCount = 200;
  static const int maxStringLength = 500;
  static const int maxPolygonPoints = 256;
  static const int maxDesignBytes = 500 * 1024;
  static const int supportedSchemaVersion = 1;
  static const int maxNamedPaths = 128;
  static const int maxVariables = 64;

  static final RegExp _hexColor = RegExp(r'^#([A-Fa-f0-9]{6}|[A-Fa-f0-9]{8})$');

  static bool isValidHexColor(String value) => _hexColor.hasMatch(value.trim());

  /// Validates raw JSON, including the size guard that must run *before*
  /// parsing so an oversized payload never reaches the decoder.
  static ValidationResult validateJson(String source) {
    if (source.trim().isEmpty) {
      return const ValidationFailure(['Design payload is empty.']);
    }
    if (source.length > maxDesignBytes) {
      return ValidationFailure([
        'Design size (${source.length} bytes) exceeds the '
            '${maxDesignBytes ~/ 1024}KB safety limit.',
      ]);
    }

    final Map<String, Object?> document;
    final ClockFace face;
    try {
      document = FaceCodec.decodeMap(source);
      face = FaceCodec.fromMap(document);
    } on FaceFormatException catch (e) {
      return ValidationFailure(['Malformed design: ${e.message}']);
    }
    return _withWarnings(validate(face), lint(document));
  }

  /// Problems in a raw face document that parsing tolerates without a word:
  /// keys an element's type does not have (with the key it probably meant),
  /// expressions on properties that only take literals, and elements of a
  /// type this build does not know.
  ///
  /// Works on the document rather than the parsed face because by then the
  /// evidence is gone — an unknown key is simply not in a [ClockFace].
  static List<String> lint(Map<String, Object?> document) {
    final elements = document['elements'];
    if (elements is! List) return const [];
    final notes = <String>[];
    for (var i = 0; i < elements.length; i++) {
      final item = elements[i];
      if (item is! Map<String, Object?>) continue;
      final type = item['type'];
      final rawId = item['id'];
      final id = rawId is String ? rawId : 'element_$i';
      final kind = kindFromToken(type is String ? type : null);
      if (kind == null) {
        notes.add(
          'Element [$id] has type "$type", which this version does not know, '
          'so it is skipped.',
        );
        continue;
      }
      notes.addAll(ElementSchema.of(kind).lint(item, id: id));
    }
    return notes;
  }

  static ValidationResult _withWarnings(
    ValidationResult result,
    List<String> more,
  ) {
    if (more.isEmpty) return result;
    final warnings = [...more, ...result.warnings];
    return switch (result) {
      ValidationSuccess() => ValidationSuccess(warnings: warnings),
      ValidationFailure(:final messages) => ValidationFailure(
        messages,
        warnings: warnings,
      ),
    };
  }

  static ValidationResult validate(ClockFace face) {
    final errors = <String>[];

    if (face.schemaVersion != supportedSchemaVersion) {
      errors.add(
        'Unsupported schema version ${face.schemaVersion} '
        '(expected $supportedSchemaVersion).',
      );
    }
    if (face.id.trim().isEmpty) errors.add('Clock face ID cannot be empty.');

    if (face.name.trim().isEmpty) {
      errors.add('Clock face name cannot be empty.');
    } else if (face.name.length > maxStringLength) {
      errors.add('Clock face name exceeds $maxStringLength characters.');
    }

    if (face.author.name.trim().isEmpty) {
      errors.add('Clock face author name cannot be empty.');
    }
    if (face.elements.length > maxElementCount) {
      errors.add(
        'Element count (${face.elements.length}) exceeds the '
        'safety maximum of $maxElementCount.',
      );
    }

    // The one field in the schema that names something outside the document.
    // Rejected rather than repaired: a lenient reading here would be a way to
    // make the app open a file its user never offered.
    if (face.background case ImageBackground(:final image)) {
      if (!FaceImageStore.isSafeName(image)) {
        errors.add('Background image "$image" is not a plain image filename.');
      }
    }
    _checkLibraries(face, errors);
    final variableNames = face.variables.keys.toSet();

    for (final element in face.elements) {
      for (final entry in element.propertyBindings.entries) {
        final prop = entry.key;
        final expr = entry.value;
        if (expr.length > ExpressionParser.maxExpressionLength) {
          errors.add(
            'Element [${element.id}] property [$prop] binding exceeds max length (${ExpressionParser.maxExpressionLength}).',
          );
        }
        final err = ExpressionEvaluator.validate(
          expr,
          variables: variableNames,
        );
        if (err != null) {
          errors.add(
            'Element [${element.id}] property [$prop] has invalid expression: $err',
          );
        }
      }

      if (!element.propertyBindings.containsKey('x') &&
          !_inUnitRange(element.xRatio)) {
        errors.add(
          'Element [${element.id}] X position (${element.xRatio}) is outside [0.0, 1.0].',
        );
      }
      if (!element.propertyBindings.containsKey('y') &&
          !_inUnitRange(element.yRatio)) {
        errors.add(
          'Element [${element.id}] Y position (${element.yRatio}) is outside [0.0, 1.0].',
        );
      }
      if (!element.propertyBindings.containsKey('opacity') &&
          !_inUnitRange(element.opacity)) {
        errors.add(
          'Element [${element.id}] opacity (${element.opacity}) is outside [0.0, 1.0].',
        );
      }

      switch (element) {
        case TextElement(:final text, :final id):
          if (text.length > maxStringLength) {
            errors.add(
              'Element [$id] text exceeds $maxStringLength characters.',
            );
          }
        case DateElement(:final dateFormat, :final id):
          if (dateFormat.length > maxStringLength) {
            errors.add(
              'Element [$id] date format exceeds $maxStringLength characters.',
            );
          }
        case TimeElement(:final format12h, :final format24h, :final id):
          if (format12h.length > maxStringLength ||
              format24h.length > maxStringLength) {
            errors.add(
              'Element [$id] time format exceeds $maxStringLength characters.',
            );
          }
        case ShapeElement(
          :final id,
          :final shapeType,
          :final polygonSides,
          :final points,
          :final pathData,
          :final clipPath,
          :final cutPath,
        ):
          if (shapeType == ShapeType.path && pathData.trim().isEmpty) {
            errors.add('Element [$id] is a PATH shape with no path data.');
          }
          for (final (key, source) in [
            ('path', pathData),
            ('clipPath', clipPath),
            ('cutPath', cutPath),
          ]) {
            if (source.trim().isEmpty) continue;
            final problem = PathData.validate(source, library: face.paths);
            if (problem != null) errors.add('Element [$id] $key: $problem');
          }
          if (shapeType == ShapeType.polygon) {
            if (points.isEmpty) {
              if (polygonSides < 3 || polygonSides > 12) {
                errors.add(
                  'Element [$id] polygonSides ($polygonSides) must be between 3 and 12.',
                );
              }
            } else {
              if (points.length < 3) {
                errors.add(
                  'Element [$id] custom polygon must contain at least 3 points.',
                );
              } else if (points.length > maxPolygonPoints) {
                errors.add(
                  'Element [$id] point count (${points.length}) exceeds safety limit ($maxPolygonPoints).',
                );
              }
              for (final pt in points) {
                if (pt.$1.isNaN ||
                    pt.$2.isNaN ||
                    !pt.$1.isFinite ||
                    !pt.$2.isFinite) {
                  errors.add(
                    'Element [$id] contains non-finite polygon point coordinates.',
                  );
                  break;
                }
              }
            }
          }
        case BatteryElement() || AnalogHandsElement() || DotScaleElement():
          break;
      }
    }

    // Bindings that parse but that nothing evaluates: on a property the type
    // does not apply, or a colour. Reported, never rejected.
    final warnings = [
      for (final element in face.elements)
        ...ElementSchema.of(element.kind).inertBindings(element),
    ];

    return errors.isEmpty
        ? ValidationSuccess(warnings: warnings)
        : ValidationFailure(errors, warnings: warnings);
  }

  /// Clamps out-of-range geometry instead of rejecting the face. Used on the
  /// import path where recovering a slightly-off design beats refusing it.
  static ClockFace sanitize(ClockFace face) {
    final elements = face.elements.take(maxElementCount).map((e) {
      final base = e.copyBase(
        xRatio: e.xRatio.clamp(0.0, 1.0),
        yRatio: e.yRatio.clamp(0.0, 1.0),
        opacity: e.opacity.clamp(0.0, 1.0),
      );
      if (base is ShapeElement) {
        return base.copyWith(
          polygonSides: base.polygonSides.clamp(3, 12),
          points: base.points.take(maxPolygonPoints).toList(),
        );
      }
      return base;
    }).toList();

    // A background whose image name would not survive validation falls back to
    // its own canvas colour, which is what the face already paints underneath.
    final background = face.background;
    final safeBackground =
        background is ImageBackground &&
            !FaceImageStore.isSafeName(background.image)
        ? SolidBackground(background.canvasColor)
        : background;

    return face.copyWith(
      name: face.name.length > maxStringLength
          ? face.name.substring(0, maxStringLength)
          : face.name,
      elements: elements,
      background: safeBackground,
    );
  }

  static bool _inUnitRange(double v) => !v.isNaN && v >= 0.0 && v <= 1.0;

  /// The face-level `paths` and `variables` blocks.
  static void _checkLibraries(ClockFace face, List<String> errors) {
    if (face.paths.length > maxNamedPaths) {
      errors.add(
        'The face names ${face.paths.length} paths, over the limit of '
        '$maxNamedPaths.',
      );
    }
    for (final MapEntry(key: name, value: source) in face.paths.entries) {
      if (!PathData.namePattern.hasMatch(name)) {
        errors.add(
          'Path name "$name" must start with a letter and use only letters, '
          'digits and underscores.',
        );
        continue;
      }
      // Parsed with the library, so a reference to a missing path or a loop
      // of references is reported against the path that contains it.
      final problem = PathData.validate(source, library: face.paths);
      if (problem != null) errors.add('Path "$name": $problem');
    }

    if (face.variables.length > maxVariables) {
      errors.add(
        'The face defines ${face.variables.length} variables, over the limit '
        'of $maxVariables.',
      );
    }
    final names = face.variables.keys.toSet();
    for (final MapEntry(key: name, value: expression)
        in face.variables.entries) {
      if (!PathData.namePattern.hasMatch(name)) {
        errors.add(
          'Variable name "$name" must start with a letter and use only '
          'letters, digits and underscores.',
        );
        continue;
      }
      final problem = ExpressionEvaluator.validate(
        expression,
        variables: names,
      );
      if (problem != null) errors.add('Variable "$name": $problem');
    }
    final loop = ExpressionEvaluator.variableCycle(face.variables);
    if (loop != null) errors.add('Variables refer to each other in a loop: $loop.');
  }
}
