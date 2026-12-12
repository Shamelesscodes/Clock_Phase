/// Path data: the outline language of PATH shapes, and of the `clipPath` and
/// `cutPath` regions any shape can carry.
///
/// A subset of SVG path data, so an outline drawn in any vector tool pastes in
/// unchanged: `M L H V C Q A Z` and their lower-case relative forms, with
/// SVG's implicit repetition (`L 0 0 1 1` is two lines) and compact numbers
/// (`1-2`, `.5.5`). Coordinates are in the shape's own 0–1 box, like polygon
/// points.
///
/// One addition to SVG: `@name` splices in a path defined once in the face's
/// top-level `paths:` block, so a design that uses the same outline in many
/// places carries it once.
///
/// Parsed here into plain commands, with no dependency on the renderer, so the
/// validator can reject a malformed outline on import rather than the painter
/// discovering it every frame.
library;

final class PathDataException implements Exception {
  const PathDataException(this.message);
  final String message;

  @override
  String toString() => 'PathDataException: $message';
}

/// One drawing command, in absolute coordinates.
sealed class PathCommand {
  const PathCommand();
}

final class MoveTo extends PathCommand {
  const MoveTo(this.x, this.y);
  final double x;
  final double y;
}

final class LineTo extends PathCommand {
  const LineTo(this.x, this.y);
  final double x;
  final double y;
}

final class QuadTo extends PathCommand {
  const QuadTo(this.x1, this.y1, this.x, this.y);
  final double x1;
  final double y1;
  final double x;
  final double y;
}

final class CubicTo extends PathCommand {
  const CubicTo(this.x1, this.y1, this.x2, this.y2, this.x, this.y);
  final double x1;
  final double y1;
  final double x2;
  final double y2;
  final double x;
  final double y;
}

/// An elliptical arc to (x, y), exactly as SVG's `A` describes it.
///
/// [clockwise] is SVG's sweep flag. On a screen, where y grows downwards, a
/// sweep of 1 turns clockwise.
final class ArcTo extends PathCommand {
  const ArcTo(
    this.rx,
    this.ry,
    this.rotation,
    this.largeArc,
    this.clockwise,
    this.x,
    this.y,
  );
  final double rx;
  final double ry;
  final double rotation;
  final bool largeArc;
  final bool clockwise;
  final double x;
  final double y;
}

final class ClosePath extends PathCommand {
  const ClosePath();
}

abstract final class PathData {
  /// Characters in one path, or one named definition, before expansion.
  static const int maxLength = 20000;

  /// Commands in one path after every `@name` in it has been spliced in. The
  /// real cost of an outline, and so the limit that matters.
  static const int maxCommands = 4000;

  /// How deeply a named path may refer to other named paths.
  static const int maxReferenceDepth = 4;

  /// Names for `paths:` and `variables:` entries alike.
  static final RegExp namePattern = RegExp(r'^[A-Za-z_][A-Za-z0-9_]{0,39}$');

  static final RegExp _reference = RegExp(r'@([A-Za-z_][A-Za-z0-9_]*)');

  /// [source] as commands, with every `@name` expanded from [library].
  ///
  /// Throws [PathDataException] for anything malformed: an unknown command,
  /// a missing argument, a reference to nothing, or references that loop.
  static List<PathCommand> parse(
    String source, {
    Map<String, String> library = const {},
  }) {
    final out = <PathCommand>[];
    _Parser(library, out).run(source, const []);
    return out;
  }

  /// Why [source] does not parse, or null when it does.
  static String? validate(
    String source, {
    Map<String, String> library = const {},
  }) {
    try {
      parse(source, library: library);
      return null;
    } on PathDataException catch (e) {
      return e.message;
    }
  }

  /// The names [source] refers to directly.
  static Set<String> references(String source) => {
    for (final match in _reference.allMatches(source)) match.group(1)!,
  };
}

final class _Parser {
  _Parser(this.library, this.out);

  final Map<String, String> library;
  final List<PathCommand> out;

  late String _src;
  int _i = 0;

  void run(String source, List<String> stack) {
    if (source.length > PathData.maxLength) {
      throw PathDataException(
        'Path is ${source.length} characters, over the '
        '${PathData.maxLength} limit.',
      );
    }
    _src = source;
    _i = 0;

    String? command;
    var hasCurrent = false;
    // Whether the next pair of an M is its first, which moves, or a later one,
    // which SVG reads as a line.
    var firstOfMove = false;
    var cx = 0.0, cy = 0.0; // current point
    var sx = 0.0, sy = 0.0; // start of the current subpath

    while (true) {
      _skipSeparators();
      if (_i >= _src.length) break;
      final c = _src[_i];

      if (c == '@') {
        _i++;
        final start = _i;
        while (_i < _src.length && _isNameChar(_src[_i], _i == start)) {
          _i++;
        }
        final name = _src.substring(start, _i);
        if (name.isEmpty) {
          throw const PathDataException('"@" must be followed by a path name.');
        }
        _expand(name, stack);
        // A named path is self-contained: what follows it starts afresh.
        command = null;
        hasCurrent = false;
        continue;
      }

      if (_isLetter(c)) {
        if (!'MmLlHhVvCcQqAaZz'.contains(c)) {
          throw PathDataException(
            'Unknown path command "$c". Supported: M L H V C Q A Z.',
          );
        }
        _i++;
        command = c;
        if (c == 'Z' || c == 'z') {
          if (!hasCurrent) {
            throw const PathDataException('Z closes nothing: no subpath yet.');
          }
          _emit(const ClosePath());
          cx = sx;
          cy = sy;
          continue;
        }
        if (c == 'M' || c == 'm') firstOfMove = true;
        continue;
      }

      if (command == null) {
        throw PathDataException(
          'Expected a path command at "${_excerpt()}".',
        );
      }
      if (command == 'Z' || command == 'z') {
        throw PathDataException(
          'Numbers after Z at "${_excerpt()}" need a command first.',
        );
      }

      final relative = command == command.toLowerCase();
      final ox = relative ? cx : 0.0;
      final oy = relative ? cy : 0.0;

      if (command != 'M' && command != 'm' && !hasCurrent) {
        throw const PathDataException('A path must begin with M.');
      }

      switch (command.toUpperCase()) {
        case 'M':
          final x = ox + _number(), y = oy + _number();
          if (firstOfMove) {
            _emit(MoveTo(x, y));
            sx = x;
            sy = y;
            firstOfMove = false;
            hasCurrent = true;
          } else {
            _emit(LineTo(x, y));
          }
          cx = x;
          cy = y;
        case 'L':
          cx = ox + _number();
          cy = oy + _number();
          _emit(LineTo(cx, cy));
        case 'H':
          cx = ox + _number();
          _emit(LineTo(cx, cy));
        case 'V':
          cy = oy + _number();
          _emit(LineTo(cx, cy));
        case 'C':
          final x1 = ox + _number(), y1 = oy + _number();
          final x2 = ox + _number(), y2 = oy + _number();
          cx = ox + _number();
          cy = oy + _number();
          _emit(CubicTo(x1, y1, x2, y2, cx, cy));
        case 'Q':
          final x1 = ox + _number(), y1 = oy + _number();
          cx = ox + _number();
          cy = oy + _number();
          _emit(QuadTo(x1, y1, cx, cy));
        case 'A':
          final rx = _number(), ry = _number(), rotation = _number();
          final large = _flag(), sweep = _flag();
          cx = ox + _number();
          cy = oy + _number();
          _emit(ArcTo(rx.abs(), ry.abs(), rotation, large, sweep, cx, cy));
      }
    }
  }

  void _expand(String name, List<String> stack) {
    final definition = library[name];
    if (definition == null) {
      throw PathDataException('No path named "$name" in `paths`.');
    }
    if (stack.contains(name)) {
      throw PathDataException(
        'Paths refer to each other in a loop: '
        '${[...stack, name].map((n) => '@$n').join(' → ')}.',
      );
    }
    if (stack.length >= PathData.maxReferenceDepth) {
      throw PathDataException(
        '@$name is nested more than ${PathData.maxReferenceDepth} '
        'references deep.',
      );
    }
    // Parsed by a parser of its own, so its position does not disturb ours.
    _Parser(library, out).run(definition, [...stack, name]);
  }

  void _emit(PathCommand command) {
    if (out.length >= PathData.maxCommands) {
      throw const PathDataException(
        'Path has more than ${PathData.maxCommands} commands.',
      );
    }
    out.add(command);
  }

  void _skipSeparators() {
    while (_i < _src.length) {
      final c = _src[_i];
      if (c == ' ' || c == ',' || c == '\n' || c == '\r' || c == '\t') {
        _i++;
      } else {
        break;
      }
    }
  }

  double _number() {
    _skipSeparators();
    final start = _i;
    if (_i < _src.length && (_src[_i] == '+' || _src[_i] == '-')) _i++;
    var digits = 0;
    while (_i < _src.length && _isDigit(_src[_i])) {
      _i++;
      digits++;
    }
    if (_i < _src.length && _src[_i] == '.') {
      _i++;
      while (_i < _src.length && _isDigit(_src[_i])) {
        _i++;
        digits++;
      }
    }
    if (digits > 0 && _i < _src.length && (_src[_i] == 'e' || _src[_i] == 'E')) {
      final mark = _i;
      _i++;
      if (_i < _src.length && (_src[_i] == '+' || _src[_i] == '-')) _i++;
      final exponentStart = _i;
      while (_i < _src.length && _isDigit(_src[_i])) {
        _i++;
      }
      // An `e` with no exponent digits is not part of the number.
      if (_i == exponentStart) _i = mark;
    }
    final value = digits == 0 ? null : double.tryParse(_src.substring(start, _i));
    if (value == null || !value.isFinite) {
      _i = start;
      throw PathDataException('Expected a number at "${_excerpt()}".');
    }
    return value;
  }

  /// SVG's arc flags are one character each, and may be written with nothing
  /// between them and the next number: `a1 1 0 01.5.5` is valid.
  bool _flag() {
    _skipSeparators();
    if (_i < _src.length && (_src[_i] == '0' || _src[_i] == '1')) {
      return _src[_i++] == '1';
    }
    throw PathDataException('Expected an arc flag (0 or 1) at "${_excerpt()}".');
  }

  String _excerpt() {
    final end = (_i + 12).clamp(0, _src.length);
    final text = _src.substring(_i.clamp(0, _src.length), end);
    return text.isEmpty ? 'the end' : text;
  }

  static bool _isDigit(String c) {
    final code = c.codeUnitAt(0);
    return code >= 48 && code <= 57;
  }

  static bool _isLetter(String c) {
    final code = c.codeUnitAt(0) | 0x20;
    return code >= 97 && code <= 122;
  }

  static bool _isNameChar(String c, bool first) =>
      _isLetter(c) || c == '_' || (!first && _isDigit(c));
}
