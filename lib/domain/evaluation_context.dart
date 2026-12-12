import 'dart:ui' show Size;

import '../render/face_painter.dart' show ClockSnapshot;
import 'expression_evaluator.dart';

/// A safe, whitelisted lookup table for dynamic expressions.
///
/// Contains time, date, and battery values derived strictly from [ClockSnapshot]
/// and an optional high-resolution [frameTime] for smooth continuous animations.
/// Prevents exposing arbitrary Dart objects or executable code to expressions.
class EvaluationContext {
  EvaluationContext({
    required ClockSnapshot snapshot,
    DateTime? frameTime,
    Size? canvas,
    double textScale = 1.0,
    bool is24Hour = true,
    Map<String, String> variables = const {},
  }) : _variables = variables {
    final now = snapshot.now;
    final hour = snapshot.durationHour ?? now.hour;
    final hour24Val = hour.toDouble();
    final hour12Val =
        (snapshot.durationHour ?? (hour % 12 == 0 ? 12 : hour % 12)).toDouble();
    final minuteVal = now.minute.toDouble();
    final secondVal = now.second.toDouble();

    // Discrete logical time fields from ClockSnapshot.now
    _values['time.hour'] = hour24Val;
    _values['time.hour12'] = hour12Val;
    _values['time.hour24'] = hour24Val;
    _values['time.minute'] = minuteVal;
    _values['time.second'] = secondVal;

    _values['time.hourTens'] = (hour ~/ 10).toDouble();
    _values['time.hourOnes'] = (hour % 10).toDouble();
    _values['time.hourDigit'] = (hour % 10).toDouble();
    _values['time.minuteTens'] = (now.minute ~/ 10).toDouble();
    _values['time.minuteOnes'] = (now.minute % 10).toDouble();
    _values['time.secondTens'] = (now.second ~/ 10).toDouble();
    _values['time.secondOnes'] = (now.second % 10).toDouble();

    _values['time.isAM'] = now.hour < 12 ? 1.0 : 0.0;
    _values['time.isPM'] = now.hour >= 12 ? 1.0 : 0.0;

    // The app-wide 12/24-hour preference, 1 or 0. A face that builds its hour
    // from digits rather than from a time pattern has no other way to follow
    // it — to drop a leading zero on a 12-hour clock, say.
    _values['time.is24Hour'] = is24Hour ? 1.0 : 0.0;

    // High-resolution continuous time evaluation
    final highResTime = frameTime ?? now;
    final hrSec = highResTime.second.toDouble();
    final hrMs =
        highResTime.millisecond.toDouble() + (highResTime.microsecond / 1000.0);
    final hrMin = highResTime.minute.toDouble();
    final hrHour = highResTime.hour.toDouble();

    _values['time.millisecond'] = hrMs;
    _values['time.progressThroughSecond'] = (hrMs / 1000.0) % 1.0;
    _values['time.progressThroughMinute'] = (hrSec * 1000.0 + hrMs) / 60000.0;
    _values['time.progressThroughHour'] =
        (hrMin * 60.0 + hrSec + hrMs / 1000.0) / 3600.0;
    _values['time.progressThroughDay'] =
        (hrHour * 3600.0 + hrMin * 60.0 + hrSec + hrMs / 1000.0) / 86400.0;

    // Date fields
    _values['date.year'] = now.year.toDouble();
    _values['date.month'] = now.month.toDouble();
    _values['date.day'] = now.day.toDouble();
    _values['date.weekday'] = now.weekday.toDouble();
    _values['date.dayOfYear'] = _dayOfYear(now).toDouble();

    // Battery fields
    final batteryPct = (snapshot.batteryPercent ?? 100).toDouble().clamp(
      0.0,
      100.0,
    );
    _values['battery.level'] = batteryPct / 100.0;
    _values['battery.charging'] = snapshot.isCharging ? 1.0 : 0.0;
    _values['battery.percentage'] = batteryPct;

    // Canvas fields.
    //
    // These are what let one face be two layouts. A design authored upright —
    // two cards stacked, say — has no way to survive a landscape nightstand
    // pane otherwise: the schema has no conditionals, and the renderer scales
    // a face rather than reflowing it. With the aspect readable, positions and
    // sizes can simply be written as a function of it.
    //
    // `isLandscape` is deliberately 1 or 0 rather than a bool, because it is
    // meant to be multiplied: `0.5 - 0.245 * canvas.isLandscape` is how a face
    // says "centred upright, left of centre on its side".
    final size = canvas ?? Size.zero;
    final hasCanvas = size.width > 0 && size.height > 0;
    _values['canvas.width'] = size.width;
    _values['canvas.height'] = size.height;
    _values['canvas.shortestSide'] = hasCanvas ? size.shortestSide : 0.0;
    _values['canvas.aspect'] = hasCanvas ? size.width / size.height : 1.0;
    _values['canvas.isLandscape'] = hasCanvas && size.width > size.height
        ? 1.0
        : 0.0;
    _values['canvas.isPortrait'] = hasCanvas && size.height >= size.width
        ? 1.0
        : 0.0;

    // Logical pixels one authored `sp` is drawn at, after the canvas-relative
    // scaling and the user's own face-size preference.
    //
    // This is the missing link between the two halves of the schema: type is
    // sized in `sp` against a reference canvas, while shapes are sized as
    // ratios of the real one. On a square-ish canvas the two agree, but a wide
    // dock pane stretches the ratios and leaves the type where it was — which
    // is exactly how a card sized to hold two digits ends up narrower than the
    // digits it contains. A face that wants a box around its own type has to
    // be able to ask how large that type actually is.
    _values['canvas.textScale'] = textScale;
  }

  final Map<String, double> _values = {};

  /// Prefix under which a face's own named expressions are read.
  static const String variablePrefix = 'var.';

  final Map<String, String> _variables;

  /// A face variable's value, worked out once per context — a variable read by
  /// fifty elements is still evaluated once a frame.
  final Map<String, double?> _resolved = {};
  final Set<String> _resolving = {};

  /// Resolves a whitelisted variable name like `time.minute` or `battery.level`,
  /// or a face variable as `var.name`. Returns `null` if the name is not known.
  double? lookup(String name) {
    final value = _values[name];
    if (value != null) return value;
    if (name.startsWith(variablePrefix)) {
      return _variable(name.substring(variablePrefix.length));
    }
    return null;
  }

  double? _variable(String key) {
    if (_resolved.containsKey(key)) return _resolved[key];
    final source = _variables[key];
    if (source == null) return null;
    // A variable that reaches itself has no value. The validator rejects such a
    // face; this only keeps one that slipped past from recursing forever.
    if (!_resolving.add(key)) return null;
    try {
      return _resolved[key] = ExpressionEvaluator.evaluate(source, this);
    } finally {
      _resolving.remove(key);
    }
  }

  /// Set of all whitelisted property paths.
  static final Set<String> validIdentifiers = {
    'time.hour',
    'time.hour12',
    'time.hour24',
    'time.minute',
    'time.second',
    'time.millisecond',
    'time.hourTens',
    'time.hourOnes',
    'time.hourDigit',
    'time.minuteTens',
    'time.minuteOnes',
    'time.secondTens',
    'time.secondOnes',
    'time.isAM',
    'time.isPM',
    'time.is24Hour',
    'time.progressThroughSecond',
    'time.progressThroughMinute',
    'time.progressThroughHour',
    'time.progressThroughDay',
    'date.year',
    'date.month',
    'date.day',
    'date.weekday',
    'date.dayOfYear',
    'battery.level',
    'battery.charging',
    'battery.percentage',
    'canvas.width',
    'canvas.height',
    'canvas.shortestSide',
    'canvas.aspect',
    'canvas.isLandscape',
    'canvas.isPortrait',
    'canvas.textScale',
  };

  static int _dayOfYear(DateTime date) {
    final diff = date.difference(DateTime(date.year, 1, 1));
    return diff.inDays + 1;
  }
}
