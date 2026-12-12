import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/tokens.dart';
import '../../core/widgets/glass_surface.dart';
import '../../domain/clock_element.dart';
import '../../domain/face_templates.dart';

/// A whole number typed rather than dragged, with steppers either side.
///
/// The alternative to a slider for values where the *number* is the point. A
/// slider is the right control for a continuous quantity you judge by eye —
/// brightness, a size multiplier — but a duration in minutes is something
/// people already know the answer to, and hunting for "12" along a track that
/// covers an hour is worse than typing it.
///
/// Nothing here can produce an out-of-range value: the steppers stop at the
/// ends, and the field clamps what it parses. An empty field is left alone
/// while it is being edited and falls back to [min] on the way out, so
/// clearing it to type a new number does not fire a change for zero.
class InspectorStepper extends StatefulWidget {
  const InspectorStepper({
    super.key,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.step = 1,
    this.suffix,
    this.helper,
  });

  final String label;
  final int value;
  final int min;
  final int max;
  final ValueChanged<int> onChanged;

  /// How much a tap on either stepper moves the value.
  final int step;

  /// Unit shown after the field — "min", "sec". Never part of the text being
  /// edited, so the keyboard stays numeric and parsing stays trivial.
  final String? suffix;

  final String? helper;

  @override
  State<InspectorStepper> createState() => _InspectorStepperState();
}

class _InspectorStepperState extends State<InspectorStepper> {
  late final TextEditingController _text = TextEditingController(
    text: widget.value.toString(),
  );
  late final FocusNode _focus = FocusNode()..addListener(_onFocusChanged);

  @override
  void didUpdateWidget(InspectorStepper old) {
    super.didUpdateWidget(old);
    // Only when the change came from somewhere else. Rewriting the field while
    // it is being typed into would fight the caret.
    if (widget.value != old.value && !_focus.hasFocus) {
      _text.text = widget.value.toString();
    }
  }

  void _onFocusChanged() {
    if (_focus.hasFocus) return;
    // Whatever is in the box on the way out becomes the real value, so a
    // half-typed or empty field resolves to something valid rather than
    // staying visibly wrong.
    _commit(_text.text, force: true);
  }

  void _commit(String raw, {bool force = false}) {
    final parsed = int.tryParse(raw.trim());
    if (parsed == null) {
      if (force) _text.text = widget.value.toString();
      return;
    }
    final clamped = parsed.clamp(widget.min, widget.max);
    if (force || clamped == parsed) {
      if (_text.text != clamped.toString()) _text.text = clamped.toString();
      if (clamped != widget.value) widget.onChanged(clamped);
    }
  }

  void _nudge(int by) {
    final next = (widget.value + by).clamp(widget.min, widget.max);
    if (next == widget.value) return;
    _text.text = next.toString();
    widget.onChanged(next);
  }

  @override
  void dispose() {
    _focus.removeListener(_onFocusChanged);
    _focus.dispose();
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text(widget.label, style: Tokens.secondary)),
            _StepButton(
              icon: Icons.remove_rounded,
              enabled: widget.value > widget.min,
              onTap: () => _nudge(-widget.step),
            ),
            SizedBox(
              width: 54,
              child: TextField(
                controller: _text,
                focusNode: _focus,
                textAlign: TextAlign.center,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.done,
                style: Tokens.mono.copyWith(color: Tokens.inkPrimary),
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                onChanged: _commit,
                onSubmitted: (v) {
                  _commit(v, force: true);
                  _focus.unfocus();
                },
                decoration: const InputDecoration(
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(vertical: 8),
                  border: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  enabledBorder: InputBorder.none,
                ),
              ),
            ),
            if (widget.suffix != null)
              Text(widget.suffix!, style: Tokens.secondary),
            const SizedBox(width: 4),
            _StepButton(
              icon: Icons.add_rounded,
              enabled: widget.value < widget.max,
              onTap: () => _nudge(widget.step),
            ),
          ],
        ),
        if (widget.helper != null)
          Text(widget.helper!, style: Tokens.secondary.copyWith(fontSize: 12)),
      ],
    );
  }
}

class _StepButton extends StatelessWidget {
  const _StepButton({
    required this.icon,
    required this.enabled,
    required this.onTap,
  });

  final IconData icon;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: enabled ? onTap : null,
    behavior: HitTestBehavior.opaque,
    child: Container(
      width: 34,
      height: 34,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: Tokens.hairlineStrong),
      ),
      child: Icon(
        icon,
        size: 18,
        color: enabled ? Tokens.inkSecondary : Tokens.inkDisabled,
      ),
    ),
  );
}

/// Label + value + slider on one line.
class InspectorSlider extends StatelessWidget {
  const InspectorSlider({
    super.key,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.onChangeStart,
    this.onChangeEnd,
    this.format,
    this.divisions,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final ValueChanged<double> onChanged;
  final VoidCallback? onChangeStart;
  final VoidCallback? onChangeEnd;
  final String Function(double)? format;
  final int? divisions;

  @override
  Widget build(BuildContext context) {
    final display = format?.call(value) ?? value.toStringAsFixed(1);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text(label, style: Tokens.secondary)),
            Text(
              display,
              style: Tokens.mono.copyWith(color: Tokens.inkPrimary),
            ),
          ],
        ),
        SliderTheme(
          data: SliderThemeData(
            trackHeight: 3,
            activeTrackColor: Tokens.accent,
            inactiveTrackColor: Tokens.hairlineStrong,
            thumbColor: Tokens.inkPrimary,
            overlayShape: SliderComponentShape.noOverlay,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
          ),
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: divisions,
            onChangeStart: (_) => onChangeStart?.call(),
            onChangeEnd: (_) => onChangeEnd?.call(),
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }
}

/// Row of mutually exclusive options.
class SegmentedRow<T> extends StatelessWidget {
  const SegmentedRow({
    super.key,
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  final String label;
  final T value;
  final List<(T value, String label)> options;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: Tokens.secondary),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: Tokens.ambientBlack.withValues(alpha: 0.35),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: Tokens.hairline),
          ),
          child: Row(
            children: [
              for (final option in options)
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onChanged(option.$1),
                    child: AnimatedContainer(
                      duration: Tokens.motionFast,
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      decoration: BoxDecoration(
                        color: option.$1 == value
                            ? Tokens.accent.withValues(alpha: 0.18)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        option.$2,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Tokens.secondary
                            .weighted(
                              option.$1 == value
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                            )
                            .copyWith(
                              fontSize: 12.5,
                              color: option.$1 == value
                                  ? Tokens.accent
                                  : Tokens.inkTertiary,
                            ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class InspectorToggle extends StatelessWidget {
  const InspectorToggle({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.subtitle,
  });

  final String label;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => onChanged(!value),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: Tokens.body.copyWith(fontSize: 14)),
                  if (subtitle != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        subtitle!,
                        style: Tokens.secondary.copyWith(fontSize: 12),
                      ),
                    ),
                ],
              ),
            ),
            Switch(
              value: value,
              onChanged: onChanged,
              activeThumbColor: Tokens.accent,
              inactiveTrackColor: Tokens.surfaceRaised,
            ),
          ],
        ),
      ),
    );
  }
}

/// Hex input plus preset swatches.
class ColorField extends StatefulWidget {
  const ColorField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final int value;
  final ValueChanged<int> onChanged;

  @override
  State<ColorField> createState() => _ColorFieldState();
}

class _ColorFieldState extends State<ColorField> {
  late final TextEditingController _text = TextEditingController(
    text: colorToHex(widget.value),
  );

  @override
  void didUpdateWidget(ColorField oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Only overwrite the field when the change came from elsewhere (a swatch
    // tap, an undo) — never while the user is mid-type.
    final incoming = colorToHex(widget.value);
    if (oldWidget.value != widget.value &&
        _text.text.toUpperCase() != incoming) {
      _text.text = incoming;
    }
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _submit(String raw) {
    final parsed = parseColorHex(raw, fallback: widget.value);
    widget.onChanged(parsed);
    _text.text = colorToHex(parsed);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(widget.label, style: Tokens.secondary),
        const SizedBox(height: 6),
        Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: Color(widget.value),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Tokens.hairlineStrong),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: SizedBox(
                height: 38,
                child: TextField(
                  controller: _text,
                  style: Tokens.mono.copyWith(
                    color: Tokens.inkPrimary,
                    fontSize: 13,
                  ),
                  textCapitalization: TextCapitalization.characters,
                  inputFormatters: [
                    LengthLimitingTextInputFormatter(9),
                    FilteringTextInputFormatter.allow(RegExp(r'[#0-9a-fA-F]')),
                  ],
                  decoration: InputDecoration(
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                    filled: true,
                    fillColor: Tokens.ambientBlack.withValues(alpha: 0.35),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(color: Tokens.hairline),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: Tokens.accent),
                    ),
                  ),
                  onSubmitted: _submit,
                  onEditingComplete: () => _submit(_text.text),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final swatch in kSwatches)
              GestureDetector(
                onTap: () {
                  widget.onChanged(swatch);
                  _text.text = colorToHex(swatch);
                },
                child: Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    color: Color(swatch),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: swatch == widget.value
                          ? Tokens.inkPrimary
                          : Tokens.hairlineStrong,
                      width: swatch == widget.value ? 2 : 1,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// Gradient fill editor for any element.
///
/// Off by default and genuinely off — an empty stop list means the renderer
/// takes the flat-colour path and never builds a shader.
class GradientField extends StatelessWidget {
  const GradientField({
    super.key,
    required this.colors,
    required this.angle,
    required this.flatColor,
    required this.onChanged,
    required this.onAngleChanged,
    this.onGestureStart,
    this.onGestureEnd,
  });

  final List<int> colors;
  final double angle;

  /// Seed for the first stop when the user turns the gradient on, so enabling
  /// it starts from what the element already looks like.
  final int flatColor;

  final ValueChanged<List<int>> onChanged;
  final ValueChanged<double> onAngleChanged;
  final VoidCallback? onGestureStart;
  final VoidCallback? onGestureEnd;

  bool get _enabled => colors.length >= 2;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InspectorToggle(
          label: 'Gradient fill',
          subtitle: _enabled
              ? null
              : 'Blend the element between two or more colours.',
          value: _enabled,
          onChanged: (on) =>
              onChanged(on ? [flatColor, _shiftHue(flatColor)] : const <int>[]),
        ),
        if (_enabled) ...[
          const SizedBox(height: Tokens.spaceSm),
          // Live preview of the ramp being edited.
          Container(
            height: 26,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Tokens.hairline),
              gradient: LinearGradient(
                colors: [for (final c in colors) Color(c)],
              ),
            ),
          ),
          const SizedBox(height: Tokens.spaceSm),
          for (var i = 0; i < colors.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: Tokens.spaceSm),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: ColorField(
                      label: 'Stop ${i + 1}',
                      value: colors[i],
                      onChanged: (v) {
                        final next = [...colors];
                        next[i] = v;
                        onChanged(next);
                      },
                    ),
                  ),
                  // Two stops is the minimum for a gradient to mean anything,
                  // so removal is only offered beyond that.
                  if (colors.length > 2)
                    IconButton(
                      icon: const Icon(Icons.remove_circle_outline, size: 18),
                      color: Tokens.inkTertiary,
                      onPressed: () => onChanged([...colors]..removeAt(i)),
                    ),
                ],
              ),
            ),
          if (colors.length < 4)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => onChanged([...colors, _shiftHue(colors.last)]),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Icon(Icons.add, size: 16, color: Tokens.accent),
                    const SizedBox(width: 6),
                    Text(
                      'Add stop',
                      style: Tokens.secondary.copyWith(color: Tokens.accent),
                    ),
                  ],
                ),
              ),
            ),
          InspectorSlider(
            label: 'Direction',
            value: angle,
            min: 0,
            max: 360,
            divisions: 24,
            format: (v) => '${v.round()}°',
            onChangeStart: onGestureStart,
            onChangeEnd: onGestureEnd,
            onChanged: onAngleChanged,
          ),
        ],
      ],
    );
  }

  /// Picks a second stop that visibly differs from the first, so turning the
  /// gradient on shows something rather than a flat block the user then has to
  /// go and fix.
  static int _shiftHue(int argb) {
    final hsl = HSLColor.fromColor(Color(argb));
    return hsl
        .withHue((hsl.hue + 45) % 360)
        .withLightness((hsl.lightness + 0.12).clamp(0.0, 1.0))
        .toColor()
        .toARGB32();
  }
}

/// Grouped block inside the inspector.
class InspectorGroup extends StatelessWidget {
  const InspectorGroup({
    super.key,
    required this.title,
    required this.children,
  });

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: Tokens.spaceMd),
      child: GlassSurface(
        padding: const EdgeInsets.all(Tokens.spaceMd),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionLabel(title),
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0) const SizedBox(height: Tokens.spaceSm),
              children[i],
            ],
          ],
        ),
      ),
    );
  }
}

/// Wrapping chip picker.
///
/// Used where a segmented row would be: the font list outgrew a single row,
/// and squeezing eight labels into one strip made every one unreadable.
class ChipPicker<T> extends StatelessWidget {
  const ChipPicker({
    super.key,
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
    this.styleBuilder,
  });

  final String label;
  final T value;
  final List<(T value, String label)> options;
  final ValueChanged<T> onChanged;

  /// Lets a picker render each option in what it represents — the font list
  /// shows every family in its own typeface, which is the only honest preview.
  final TextStyle Function(T value)? styleBuilder;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (label.isNotEmpty) ...[
          Text(label, style: Tokens.secondary),
          const SizedBox(height: 6),
        ],
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final option in options)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onChanged(option.$1),
                child: AnimatedContainer(
                  duration: Tokens.motionFast,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 13,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: option.$1 == value
                        ? Tokens.accent.withValues(alpha: 0.18)
                        : Tokens.ambientBlack.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: option.$1 == value
                          ? Tokens.accent.withValues(alpha: 0.55)
                          : Tokens.hairline,
                    ),
                  ),
                  child: Text(
                    option.$2,
                    style: (styleBuilder?.call(option.$1) ?? Tokens.secondary)
                        .copyWith(
                          fontSize: 13,
                          color: option.$1 == value
                              ? Tokens.accent
                              : Tokens.inkSecondary,
                        ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// Shared option lists, so the inspector and any future surface stay in sync.
const List<(ClockFontFamily, String)> kFontFamilyOptions = [
  (ClockFontFamily.monospace, 'Mono'),
  (ClockFontFamily.sansSerif, 'Sans'),
  (ClockFontFamily.rounded, 'Rounded'),
  (ClockFontFamily.soft, 'Soft'),
  (ClockFontFamily.geometric, 'Geometric'),
  (ClockFontFamily.condensed, 'Condensed'),
  (ClockFontFamily.sturdy, 'Sturdy'),
  (ClockFontFamily.serif, 'Serif'),
  (ClockFontFamily.defaultFamily, 'System'),
];

/// Preview style for a family chip: the label drawn in the family it names.
TextStyle fontFamilyPreviewStyle(ClockFontFamily family) => TextStyle(
  fontFamily: switch (family) {
    ClockFontFamily.monospace => 'JetBrainsMono',
    ClockFontFamily.serif => 'InstrumentSerif',
    ClockFontFamily.rounded => 'Fredoka',
    ClockFontFamily.soft => 'Nunito',
    ClockFontFamily.geometric => 'Outfit',
    ClockFontFamily.condensed => 'BebasNeue',
    ClockFontFamily.sturdy => 'Rubik',
    ClockFontFamily.sansSerif || ClockFontFamily.defaultFamily => 'Figtree',
  },
);

const List<(ClockFontWeight, String)> kFontWeightOptions = [
  (ClockFontWeight.thin, 'Thin'),
  (ClockFontWeight.light, 'Light'),
  (ClockFontWeight.normal, 'Regular'),
  (ClockFontWeight.medium, 'Medium'),
  (ClockFontWeight.bold, 'Bold'),
  (ClockFontWeight.black, 'Black'),
];

const List<(TimeFormatMode, String)> kTimeFormatOptions = [
  (TimeFormatMode.system, 'System'),
  (TimeFormatMode.hour12, '12-hour'),
  (TimeFormatMode.hour24, '24-hour'),
];

const List<(ElementAlignment, String)> kAlignOptions = [
  (ElementAlignment.start, 'Left'),
  (ElementAlignment.center, 'Center'),
  (ElementAlignment.end, 'Right'),
];

const List<(ShapeType, String)> kShapeOptions = [
  (ShapeType.ring, 'Ring'),
  (ShapeType.circle, 'Circle'),
  (ShapeType.rectangle, 'Rect'),
  (ShapeType.line, 'Line'),
  (ShapeType.polygon, 'Poly'),
  (ShapeType.path, 'Path'),
];

/// The outline a shape starts with when it is switched to a path: a circle
/// filling its box, as two half-turn arcs.
const String kStarterPath = 'M0.5 0 A0.5 0.5 0 1 1 0.5 1 A0.5 0.5 0 1 1 0.5 0 Z';
