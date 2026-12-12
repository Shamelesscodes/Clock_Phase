import 'dart:collection';
import 'dart:math' as math;

import 'evaluation_context.dart';

class ExpressionException implements Exception {
  const ExpressionException(this.message);
  final String message;

  @override
  String toString() => 'ExpressionException: $message';
}

abstract class ASTNode {
  double evaluate(EvaluationContext context);
  Set<String> get referencedVariables;
}

class NumberNode extends ASTNode {
  NumberNode(this.value);
  final double value;

  @override
  double evaluate(EvaluationContext context) => value;

  @override
  Set<String> get referencedVariables => const {};
}

class VariableNode extends ASTNode {
  VariableNode(this.name);
  final String name;

  @override
  double evaluate(EvaluationContext context) {
    final val = context.lookup(name);
    if (val == null) {
      throw ExpressionException('Unknown variable: $name');
    }
    return val;
  }

  @override
  Set<String> get referencedVariables => {name};
}

class UnaryOpNode extends ASTNode {
  UnaryOpNode(this.op, this.operand);
  final String op;
  final ASTNode operand;

  @override
  double evaluate(EvaluationContext context) {
    final val = operand.evaluate(context);
    if (op == '-') return -val;
    return val;
  }

  @override
  Set<String> get referencedVariables => operand.referencedVariables;
}

class BinaryOpNode extends ASTNode {
  BinaryOpNode(this.op, this.left, this.right);
  final String op;
  final ASTNode left;
  final ASTNode right;

  @override
  double evaluate(EvaluationContext context) {
    final l = left.evaluate(context);
    final r = right.evaluate(context);
    switch (op) {
      case '+':
        return l + r;
      case '-':
        return l - r;
      case '*':
        return l * r;
      case '/':
        if (r == 0.0) return 0.0;
        return l / r;
      case '%':
        if (r == 0.0) return 0.0;
        return l % r;
      case '==':
        return (l == r) ? 1.0 : 0.0;
      case '!=':
        return (l != r) ? 1.0 : 0.0;
      case '<':
        return (l < r) ? 1.0 : 0.0;
      case '<=':
        return (l <= r) ? 1.0 : 0.0;
      case '>':
        return (l > r) ? 1.0 : 0.0;
      case '>=':
        return (l >= r) ? 1.0 : 0.0;
      default:
        throw ExpressionException('Unknown operator: $op');
    }
  }

  @override
  Set<String> get referencedVariables => {
    ...left.referencedVariables,
    ...right.referencedVariables,
  };
}

class FunctionCallNode extends ASTNode {
  FunctionCallNode(this.name, this.arguments);
  final String name;
  final List<ASTNode> arguments;

  /// Every function the language has, and how many arguments each needs.
  ///
  /// One table for evaluation and validation alike. Validation used to check
  /// only variables, so `rnd(time.second)` passed as a valid binding and then
  /// failed on every single frame, leaving the property at its authored value
  /// with nothing to say why.
  static const Map<String, int> arity = {
    'min': 2,
    'max': 2,
    'clamp': 3,
    'abs': 1,
    'floor': 1,
    'ceil': 1,
    'round': 1,
    'sin': 1,
    'cos': 1,
    'if': 3,
    // Variadic: the value, then as many candidates as it is tested against.
    // Keyed in lower case, because names are compared that way.
    'oneof': 2,
  };

  /// The name as written, without the optional `math.` prefix.
  String get canonicalName {
    final lower = name.toLowerCase();
    return lower.startsWith('math.') ? lower.substring(5) : lower;
  }

  /// Why this call cannot run, or null when it can.
  String? get problem {
    final expected = arity[canonicalName];
    if (expected == null) return 'Unknown function: $name';
    if (arguments.length < expected) {
      return '$canonicalName expects $expected '
          '${expected == 1 ? 'argument' : 'arguments'}';
    }
    return null;
  }

  @override
  double evaluate(EvaluationContext context) {
    final error = problem;
    if (error != null) throw ExpressionException(error);

    final funcName = canonicalName;
    // Evaluated before the other arguments, and only one branch of it: the
    // branch not taken may divide by zero, and should not have to be safe.
    if (funcName == 'if') {
      return arguments[0].evaluate(context) != 0
          ? arguments[1].evaluate(context)
          : arguments[2].evaluate(context);
    }

    final args = arguments.map((a) => a.evaluate(context)).toList();
    return switch (funcName) {
      'min' => math.min(args[0], args[1]),
      'max' => math.max(args[0], args[1]),
      'clamp' => args[0].clamp(args[1], args[2]),
      'abs' => args[0].abs(),
      'floor' => args[0].floorToDouble(),
      'ceil' => args[0].ceilToDouble(),
      'round' => args[0].roundToDouble(),
      'sin' => math.sin(args[0]),
      'cos' => math.cos(args[0]),
      'oneof' => args.skip(1).any((candidate) => candidate == args[0])
          ? 1.0
          : 0.0,
      _ => throw ExpressionException('Unknown function: $name'),
    };
  }

  @override
  Set<String> get referencedVariables => {
    for (final arg in arguments) ...arg.referencedVariables,
  };

  /// Every call in the tree, for validation.
  Iterable<FunctionCallNode> get calls sync* {
    yield this;
    for (final arg in arguments) {
      yield* _callsIn(arg);
    }
  }
}

Iterable<FunctionCallNode> _callsIn(ASTNode node) sync* {
  switch (node) {
    case FunctionCallNode():
      yield* node.calls;
    case BinaryOpNode(:final left, :final right):
      yield* _callsIn(left);
      yield* _callsIn(right);
    case UnaryOpNode(:final operand):
      yield* _callsIn(operand);
    default:
      break;
  }
}

/// Tokenizer token types.
enum TokenType {
  number,
  identifier,
  plus,
  minus,
  star,
  slash,
  percent,
  eqEq,
  notEq,
  less,
  lessEq,
  greater,
  greaterEq,
  lParen,
  rParen,
  comma,
  eof,
}

class Token {
  const Token(this.type, this.text, [this.numberValue]);
  final TokenType type;
  final String text;
  final double? numberValue;
}

class ExpressionParser {
  ExpressionParser(String input) : source = _stripEquals(input) {
    if (source.length > maxExpressionLength) {
      throw ExpressionException(
        'Expression length (${source.length}) exceeds safety limit ($maxExpressionLength).',
      );
    }
    _tokens = _tokenize(source);
  }

  final String source;
  late final List<Token> _tokens;
  int _pos = 0;
  int _depth = 0;

  static const int maxExpressionLength = 512;
  static const int maxNestingDepth = 16;

  static String _stripEquals(String s) {
    var trimmed = s.trim();
    if (trimmed.startsWith('=')) {
      trimmed = trimmed.substring(1).trim();
    }
    return trimmed;
  }

  static List<Token> _tokenize(String input) {
    final tokens = <Token>[];
    var i = 0;
    while (i < input.length) {
      final c = input[i];
      if (c == ' ' || c == '\t' || c == '\n' || c == '\r') {
        i++;
        continue;
      }
      if (c == '+') {
        tokens.add(const Token(TokenType.plus, '+'));
        i++;
      } else if (c == '-') {
        tokens.add(const Token(TokenType.minus, '-'));
        i++;
      } else if (c == '*') {
        tokens.add(const Token(TokenType.star, '*'));
        i++;
      } else if (c == '/') {
        tokens.add(const Token(TokenType.slash, '/'));
        i++;
      } else if (c == '%') {
        tokens.add(const Token(TokenType.percent, '%'));
        i++;
      } else if (c == '=') {
        if (i + 1 < input.length && input[i + 1] == '=') {
          tokens.add(const Token(TokenType.eqEq, '=='));
          i += 2;
        } else {
          tokens.add(const Token(TokenType.eqEq, '=='));
          i++;
        }
      } else if (c == '!') {
        if (i + 1 < input.length && input[i + 1] == '=') {
          tokens.add(const Token(TokenType.notEq, '!='));
          i += 2;
        } else {
          throw ExpressionException('Unexpected character: !');
        }
      } else if (c == '<') {
        if (i + 1 < input.length && input[i + 1] == '=') {
          tokens.add(const Token(TokenType.lessEq, '<='));
          i += 2;
        } else {
          tokens.add(const Token(TokenType.less, '<'));
          i++;
        }
      } else if (c == '>') {
        if (i + 1 < input.length && input[i + 1] == '=') {
          tokens.add(const Token(TokenType.greaterEq, '>='));
          i += 2;
        } else {
          tokens.add(const Token(TokenType.greater, '>'));
          i++;
        }
      } else if (c == '(') {
        tokens.add(const Token(TokenType.lParen, '('));
        i++;
      } else if (c == ')') {
        tokens.add(const Token(TokenType.rParen, ')'));
        i++;
      } else if (c == ',') {
        tokens.add(const Token(TokenType.comma, ','));
        i++;
      } else if (_isDigit(c) ||
          (c == '.' && i + 1 < input.length && _isDigit(input[i + 1]))) {
        final start = i;
        while (i < input.length && (_isDigit(input[i]) || input[i] == '.')) {
          i++;
        }
        final numStr = input.substring(start, i);
        final val = double.tryParse(numStr);
        if (val == null) {
          throw ExpressionException('Invalid number format: $numStr');
        }
        tokens.add(Token(TokenType.number, numStr, val));
      } else if (_isAlpha(c)) {
        final start = i;
        while (i < input.length && (_isAlphaNum(input[i]) || input[i] == '.')) {
          i++;
        }
        final id = input.substring(start, i);
        tokens.add(Token(TokenType.identifier, id));
      } else {
        throw ExpressionException('Unexpected character: $c');
      }
    }
    tokens.add(const Token(TokenType.eof, ''));
    return tokens;
  }

  static bool _isDigit(String c) =>
      c.codeUnitAt(0) >= 48 && c.codeUnitAt(0) <= 57;
  static bool _isAlpha(String c) {
    final code = c.codeUnitAt(0);
    return (code >= 65 && code <= 90) ||
        (code >= 97 && code <= 122) ||
        c == '_';
  }

  static bool _isAlphaNum(String c) => _isAlpha(c) || _isDigit(c);

  Token get _current => _tokens[_pos];

  Token _consume(TokenType type) {
    if (_current.type == type) {
      final t = _current;
      _pos++;
      return t;
    }
    throw ExpressionException(
      'Expected token $type, got ${_current.type} (${_current.text})',
    );
  }

  ASTNode parse() {
    _pos = 0;
    _depth = 0;
    if (_current.type == TokenType.eof) {
      throw const ExpressionException('Empty expression');
    }
    final node = _parseEquality();
    if (_current.type != TokenType.eof) {
      throw ExpressionException(
        'Unexpected token after expression: ${_current.text}',
      );
    }
    return node;
  }

  ASTNode _parseEquality() {
    var left = _parseComparison();
    while (_current.type == TokenType.eqEq ||
        _current.type == TokenType.notEq) {
      final op = _consume(_current.type).text;
      final right = _parseComparison();
      left = BinaryOpNode(op, left, right);
    }
    return left;
  }

  ASTNode _parseComparison() {
    var left = _parseAdditive();
    while (_current.type == TokenType.less ||
        _current.type == TokenType.lessEq ||
        _current.type == TokenType.greater ||
        _current.type == TokenType.greaterEq) {
      final op = _consume(_current.type).text;
      final right = _parseAdditive();
      left = BinaryOpNode(op, left, right);
    }
    return left;
  }

  ASTNode _parseAdditive() {
    var left = _parseMultiplicative();
    while (_current.type == TokenType.plus ||
        _current.type == TokenType.minus) {
      final op = _consume(_current.type).text;
      final right = _parseMultiplicative();
      left = BinaryOpNode(op, left, right);
    }
    return left;
  }

  ASTNode _parseMultiplicative() {
    var left = _parseUnary();
    while (_current.type == TokenType.star ||
        _current.type == TokenType.slash ||
        _current.type == TokenType.percent) {
      final op = _consume(_current.type).text;
      final right = _parseUnary();
      left = BinaryOpNode(op, left, right);
    }
    return left;
  }

  ASTNode _parseUnary() {
    if (_current.type == TokenType.plus || _current.type == TokenType.minus) {
      final op = _consume(_current.type).text;
      final operand = _parseUnary();
      return UnaryOpNode(op, operand);
    }
    return _parsePrimary();
  }

  ASTNode _parsePrimary() {
    if (_current.type == TokenType.number) {
      final tok = _consume(TokenType.number);
      return NumberNode(tok.numberValue!);
    }

    if (_current.type == TokenType.identifier) {
      final id = _consume(TokenType.identifier).text;
      if (_current.type == TokenType.lParen) {
        // Function call. Arguments parse at the top precedence level, so a
        // predicate can be passed as one: `clamp(time.second > 30, 0, 1)`.
        _consume(TokenType.lParen);
        final args = <ASTNode>[];
        if (_current.type != TokenType.rParen) {
          args.add(_parseEquality());
          while (_current.type == TokenType.comma) {
            _consume(TokenType.comma);
            args.add(_parseEquality());
          }
        }
        _consume(TokenType.rParen);
        return FunctionCallNode(id, args);
      }
      return VariableNode(id);
    }

    if (_current.type == TokenType.lParen) {
      _depth++;
      if (_depth > maxNestingDepth) {
        throw ExpressionException(
          'Expression nesting depth exceeds max limit of $maxNestingDepth.',
        );
      }
      _consume(TokenType.lParen);
      // Also the top level, so parentheses group a comparison rather than
      // rejecting it: `(battery.level < 0.2) * 0.5` still works, though
      // `if(battery.level < 0.2, 0.5, 0)` now says the same thing plainly.
      final expr = _parseEquality();
      _consume(TokenType.rParen);
      _depth--;
      return expr;
    }

    throw ExpressionException('Unexpected token: ${_current.text}');
  }
}

/// Helper class for compiling and evaluating expressions safely.
abstract final class ExpressionEvaluator {
  /// Compiled ASTs, most-recently-used last.
  ///
  /// Bounded, and that bound is the point: a face has a handful of expressions,
  /// but the code editor re-parses the document as it is typed, so every
  /// half-finished expression on the way to a working one lands here. An
  /// unbounded map would grow for as long as the editor is open.
  ///
  /// Failures are cached as null alongside successes — re-parsing a string
  /// already known to be broken costs the same as parsing a good one, and the
  /// painter asks about it on every frame.
  static final LinkedHashMap<String, ASTNode?> _cache = LinkedHashMap();

  static const int maxCachedExpressions = 128;

  /// Compiles [expression] into an AST node. Returns `null` if invalid.
  static ASTNode? compile(String expression) {
    final key = expression.trim();
    if (key.isEmpty) return null;

    if (_cache.containsKey(key)) {
      // Reinsert to mark as most-recently used.
      final hit = _cache.remove(key);
      _cache[key] = hit;
      return hit;
    }

    ASTNode? ast;
    try {
      ast = ExpressionParser(key).parse();
    } catch (_) {
      ast = null;
    }

    if (_cache.length >= maxCachedExpressions) {
      _cache.remove(_cache.keys.first);
    }
    _cache[key] = ast;
    return ast;
  }

  /// Drops every compiled expression. Called alongside the text cache when the
  /// app is backgrounded.
  static void evictCache() => _cache.clear();

  /// Evaluates [expression] against [context].
  /// Returns `null` if the expression is invalid, fails evaluation, or encounters a missing property.
  static double? evaluate(String expression, EvaluationContext context) {
    final ast = compile(expression);
    if (ast == null) return null;
    try {
      final res = ast.evaluate(context);
      if (res.isNaN || res.isInfinite) return null;
      return res;
    } catch (_) {
      return null;
    }
  }

  /// A chain of face variables that leads back to where it started, as
  /// `a → b → a`, or null when there is none. A variable in a loop has no
  /// value; this finds one before a face is accepted rather than leaving every
  /// binding that reads it silently at its fallback.
  static String? variableCycle(Map<String, String> variables) {
    const prefix = EvaluationContext.variablePrefix;
    final done = <String>{};

    String? visit(String name, List<String> path) {
      if (path.contains(name)) {
        return [...path.sublist(path.indexOf(name)), name].join(' → ');
      }
      if (done.contains(name)) return null;
      final ast = compile(variables[name] ?? '');
      if (ast != null) {
        for (final v in ast.referencedVariables) {
          if (!v.startsWith(prefix)) continue;
          final next = v.substring(prefix.length);
          if (!variables.containsKey(next)) continue;
          final loop = visit(next, [...path, name]);
          if (loop != null) return loop;
        }
      }
      done.add(name);
      return null;
    }

    for (final name in variables.keys) {
      final loop = visit(name, const []);
      if (loop != null) return loop;
    }
    return null;
  }

  /// Validates an expression. Returns error message or `null` if valid.
  ///
  /// [variables] are the names a face defines, which the expression may read
  /// as `var.name`.
  static String? validate(
    String expression, {
    Set<String> variables = const {},
  }) {
    try {
      final parser = ExpressionParser(expression);
      final ast = parser.parse();

      // Check referenced variables against whitelisted data sources
      for (final v in ast.referencedVariables) {
        if (v.startsWith(EvaluationContext.variablePrefix)) {
          final name = v.substring(EvaluationContext.variablePrefix.length);
          if (!variables.contains(name)) {
            return 'Unknown variable: $v — define "$name" under `variables`';
          }
          continue;
        }
        if (!EvaluationContext.validIdentifiers.contains(v)) {
          return 'Unknown data source: $v';
        }
      }
      // And every function against the ones that exist, with enough
      // arguments — otherwise the mistake only shows as a binding that
      // silently never applies.
      for (final call in _callsIn(ast)) {
        final problem = call.problem;
        if (problem != null) return problem;
      }
      return null;
    } on ExpressionException catch (e) {
      return e.message;
    } catch (e) {
      return 'Invalid expression syntax.';
    }
  }
}
