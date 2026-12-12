import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../core/theme/tokens.dart';
import '../../data/image_store.dart';
import '../../domain/clock_element.dart';
import '../../domain/clock_face.dart';
import '../../domain/face_templates.dart';
import 'controls.dart';
import 'editor_controller.dart';

/// Property editor for the current selection, plus the face-level background
/// controls when nothing is selected.
class InspectorPanel extends StatelessWidget {
  const InspectorPanel({super.key, required this.controller});

  final EditorController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final element = controller.selected;
        return ListView(
          padding: const EdgeInsets.fromLTRB(
            Tokens.spaceMd,
            Tokens.spaceMd,
            Tokens.spaceMd,
            Tokens.spaceXl,
          ),
          children: [
            if (element == null)
              const _EmptySelection()
            else ...[
              _CommonGroup(controller: controller, element: element),
              ..._typeSpecificGroups(controller, element),
            ],
            _BackgroundGroup(controller: controller),
            _PowerGroup(controller: controller),
          ],
        );
      },
    );
  }

  List<Widget> _typeSpecificGroups(
    EditorController controller,
    ClockElement element,
  ) {
    return switch (element) {
      TimeElement() => [
        _TimeGroup(controller: controller, element: element),
        _TypographyGroup(
          controller: controller,
          family: element.fontFamily,
          weight: element.fontWeight,
          sizeSp: element.fontSizeSp,
          maxSize: 160,
          glowRadius: element.glowRadius,
          onFamily: (v) => controller.updateSelected(
            (e) => (e as TimeElement).copyWith(fontFamily: v),
          ),
          onWeight: (v) => controller.updateSelected(
            (e) => (e as TimeElement).copyWith(fontWeight: v),
          ),
          onSize: (v) => controller.updateSelected(
            (e) => (e as TimeElement).copyWith(fontSizeSp: v.round()),
            record: false,
          ),
          onGlow: (v) => controller.updateSelected(
            (e) => (e as TimeElement).copyWith(glowRadius: v),
            record: false,
          ),
        ),
      ],
      DateElement() => [
        _DateGroup(controller: controller, element: element),
        _TypographyGroup(
          controller: controller,
          family: element.fontFamily,
          weight: element.fontWeight,
          sizeSp: element.fontSizeSp,
          maxSize: 60,
          onFamily: (v) => controller.updateSelected(
            (e) => (e as DateElement).copyWith(fontFamily: v),
          ),
          onWeight: (v) => controller.updateSelected(
            (e) => (e as DateElement).copyWith(fontWeight: v),
          ),
          onSize: (v) => controller.updateSelected(
            (e) => (e as DateElement).copyWith(fontSizeSp: v.round()),
            record: false,
          ),
        ),
      ],
      TextElement() => [
        _TextGroup(controller: controller, element: element),
        _TypographyGroup(
          controller: controller,
          family: element.fontFamily,
          weight: element.fontWeight,
          sizeSp: element.fontSizeSp,
          maxSize: 120,
          glowRadius: element.glowRadius,
          letterSpacing: element.letterSpacing,
          onFamily: (v) => controller.updateSelected(
            (e) => (e as TextElement).copyWith(fontFamily: v),
          ),
          onWeight: (v) => controller.updateSelected(
            (e) => (e as TextElement).copyWith(fontWeight: v),
          ),
          onSize: (v) => controller.updateSelected(
            (e) => (e as TextElement).copyWith(fontSizeSp: v.round()),
            record: false,
          ),
          onGlow: (v) => controller.updateSelected(
            (e) => (e as TextElement).copyWith(glowRadius: v),
            record: false,
          ),
          onLetterSpacing: (v) => controller.updateSelected(
            (e) => (e as TextElement).copyWith(letterSpacing: v),
            record: false,
          ),
        ),
      ],
      ShapeElement() => [_ShapeGroup(controller: controller, element: element)],
      BatteryElement() => [
        _BatteryGroup(controller: controller, element: element),
        _TypographyGroup(
          controller: controller,
          family: element.fontFamily,
          weight: element.fontWeight,
          sizeSp: element.fontSizeSp,
          maxSize: 80,
          onFamily: (v) => controller.updateSelected(
            (e) => (e as BatteryElement).copyWith(fontFamily: v),
          ),
          onWeight: (v) => controller.updateSelected(
            (e) => (e as BatteryElement).copyWith(fontWeight: v),
          ),
          onSize: (v) => controller.updateSelected(
            (e) => (e as BatteryElement).copyWith(fontSizeSp: v.round()),
            record: false,
          ),
        ),
      ],
      AnalogHandsElement() => [
        _AnalogGroup(controller: controller, element: element),
      ],
      DotScaleElement() => const [],
    };
  }
}

class _EmptySelection extends StatelessWidget {
  const _EmptySelection();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Tokens.spaceLg),
      child: Column(
        children: [
          const Icon(
            Icons.touch_app_outlined,
            color: Tokens.inkTertiary,
            size: 26,
          ),
          const SizedBox(height: Tokens.spaceSm),
          Text(
            'Tap an element on the canvas to edit it',
            textAlign: TextAlign.center,
            style: Tokens.secondary,
          ),
        ],
      ),
    );
  }
}

/// Properties every element type shares.
class _CommonGroup extends StatelessWidget {
  const _CommonGroup({required this.controller, required this.element});

  final EditorController controller;
  final ClockElement element;

  @override
  Widget build(BuildContext context) {
    return InspectorGroup(
      title: element.displayName,
      children: [
        ColorField(
          label: 'Color',
          value: element.color,
          onChanged: (v) =>
              controller.updateSelected((e) => e.copyBase(color: v)),
        ),
        InspectorSlider(
          label: 'Opacity',
          value: element.opacity,
          min: 0,
          max: 1,
          format: (v) => '${(v * 100).round()}%',
          onChangeStart: controller.beginGesture,
          onChangeEnd: controller.endGesture,
          onChanged: (v) => controller.updateSelected(
            (e) => e.copyBase(opacity: v),
            record: false,
          ),
        ),
        GradientField(
          colors: element.gradientColors,
          angle: element.gradientAngle,
          flatColor: element.color,
          onChanged: (stops) => controller.updateSelected(
            (e) => e.copyBase(gradientColors: stops),
          ),
          onAngleChanged: (v) => controller.updateSelected(
            (e) => e.copyBase(gradientAngle: v),
            record: false,
          ),
          onGestureStart: controller.beginGesture,
          onGestureEnd: controller.endGesture,
        ),
        SegmentedRow<ElementAlignment>(
          label: 'Alignment',
          value: element.align,
          options: kAlignOptions,
          onChanged: (v) =>
              controller.updateSelected((e) => e.copyBase(align: v)),
        ),
        Row(
          children: [
            Expanded(
              child: InspectorSlider(
                label: 'X',
                value: element.xRatio,
                min: 0,
                max: 1,
                format: (v) => v.toStringAsFixed(2),
                onChangeStart: controller.beginGesture,
                onChangeEnd: controller.endGesture,
                onChanged: (v) => controller.moveSelectedTo(v, element.yRatio),
              ),
            ),
            const SizedBox(width: Tokens.spaceMd),
            Expanded(
              child: InspectorSlider(
                label: 'Y',
                value: element.yRatio,
                min: 0,
                max: 1,
                format: (v) => v.toStringAsFixed(2),
                onChangeStart: controller.beginGesture,
                onChangeEnd: controller.endGesture,
                onChanged: (v) => controller.moveSelectedTo(element.xRatio, v),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Font family, weight, size, and optional effects — shared by every
/// text-bearing element rather than duplicated per type.
class _TypographyGroup extends StatelessWidget {
  const _TypographyGroup({
    required this.controller,
    required this.family,
    required this.weight,
    required this.sizeSp,
    required this.maxSize,
    required this.onFamily,
    required this.onWeight,
    required this.onSize,
    this.glowRadius,
    this.letterSpacing,
    this.onGlow,
    this.onLetterSpacing,
  });

  final EditorController controller;
  final ClockFontFamily family;
  final ClockFontWeight weight;
  final int sizeSp;
  final double maxSize;
  final double? glowRadius;
  final double? letterSpacing;
  final ValueChanged<ClockFontFamily> onFamily;
  final ValueChanged<ClockFontWeight> onWeight;
  final ValueChanged<double> onSize;
  final ValueChanged<double>? onGlow;
  final ValueChanged<double>? onLetterSpacing;

  @override
  Widget build(BuildContext context) {
    return InspectorGroup(
      title: 'Typography',
      children: [
        ChipPicker<ClockFontFamily>(
          label: 'Font',
          value: family,
          options: kFontFamilyOptions,
          styleBuilder: fontFamilyPreviewStyle,
          onChanged: onFamily,
        ),
        ChipPicker<ClockFontWeight>(
          label: 'Weight',
          value: weight,
          options: kFontWeightOptions,
          onChanged: onWeight,
        ),
        InspectorSlider(
          label: 'Size',
          value: sizeSp.toDouble(),
          min: 8,
          max: maxSize,
          format: (v) => '${v.round()} sp',
          onChangeStart: controller.beginGesture,
          onChangeEnd: controller.endGesture,
          onChanged: onSize,
        ),
        if (onLetterSpacing != null)
          InspectorSlider(
            label: 'Tracking',
            value: letterSpacing ?? 0,
            min: 0,
            max: 12,
            format: (v) => v.toStringAsFixed(1),
            onChangeStart: controller.beginGesture,
            onChangeEnd: controller.endGesture,
            onChanged: onLetterSpacing!,
          ),
        if (onGlow != null)
          InspectorSlider(
            label: 'Glow',
            value: glowRadius ?? 0,
            min: 0,
            max: 40,
            format: (v) => v < 0.5 ? 'Off' : v.toStringAsFixed(0),
            onChangeStart: controller.beginGesture,
            onChangeEnd: controller.endGesture,
            onChanged: onGlow!,
          ),
      ],
    );
  }
}

class _TimeGroup extends StatelessWidget {
  const _TimeGroup({required this.controller, required this.element});

  final EditorController controller;
  final TimeElement element;

  @override
  Widget build(BuildContext context) {
    return InspectorGroup(
      title: 'Time',
      children: [
        // One control decides the convention. Previously the element carried
        // a 12-hour *and* a 24-hour pattern with a global switch choosing
        // between them, so a face could hold both at once and neither setting
        // appeared to do anything.
        SegmentedRow<TimeFormatMode>(
          label: 'Clock',
          value: element.formatMode,
          options: kTimeFormatOptions,
          onChanged: (v) => controller.updateSelected(
            (e) => (e as TimeElement).copyWith(formatMode: v),
          ),
        ),
        if (element.formatMode == TimeFormatMode.system)
          Text(
            'Follows the app-wide setting on the Settings tab.',
            style: Tokens.secondary.copyWith(fontSize: 12),
          ),
        if (element.formatMode != TimeFormatMode.hour24)
          InspectorToggle(
            label: 'Show AM/PM',
            subtitle: element.formatMode == TimeFormatMode.system
                ? 'Applies whenever this renders as a 12-hour clock.'
                : null,
            value: element.showAmPm,
            onChanged: (v) => controller.updateSelected(
              (e) => (e as TimeElement).copyWith(showAmPm: v),
            ),
          ),
        InspectorToggle(
          label: 'Show seconds',
          subtitle: 'Wakes the display every second instead of every minute.',
          value: element.showSeconds,
          onChanged: (v) => controller.updateSelected(
            (e) => (e as TimeElement).copyWith(showSeconds: v),
          ),
        ),
        InspectorToggle(
          label: 'Pad the hour',
          subtitle: 'Show 09:41 rather than 9:41.',
          value: !element.format12h.startsWith('h:'),
          onChanged: (v) => controller.updateSelected(
            (e) => (e as TimeElement).copyWith(
              format12h: v ? 'hh:mm:ss a' : 'h:mm:ss a',
              format24h: v ? 'HH:mm:ss' : 'H:mm:ss',
            ),
          ),
        ),
      ],
    );
  }
}

class _DateGroup extends StatelessWidget {
  const _DateGroup({required this.controller, required this.element});

  final EditorController controller;
  final DateElement element;

  @override
  Widget build(BuildContext context) {
    return InspectorGroup(
      title: 'Date format',
      children: [
        for (final (pattern, label) in kDateFormats)
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => controller.updateSelected(
              (e) => (e as DateElement).copyWith(dateFormat: pattern),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Row(
                children: [
                  Icon(
                    element.dateFormat == pattern
                        ? Icons.radio_button_checked
                        : Icons.radio_button_off,
                    size: 17,
                    color: element.dateFormat == pattern
                        ? Tokens.accent
                        : Tokens.inkTertiary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      label,
                      style: Tokens.body.copyWith(fontSize: 14),
                    ),
                  ),
                  Text(pattern, style: Tokens.mono.copyWith(fontSize: 11)),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _TextGroup extends StatefulWidget {
  const _TextGroup({required this.controller, required this.element});

  final EditorController controller;
  final TextElement element;

  @override
  State<_TextGroup> createState() => _TextGroupState();
}

class _TextGroupState extends State<_TextGroup> {
  late final TextEditingController _text = TextEditingController(
    text: widget.element.text,
  );

  @override
  void didUpdateWidget(_TextGroup oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Selection changed to a different element, or an undo landed: resync.
    if (oldWidget.element.id != widget.element.id ||
        (widget.element.text != _text.text && !_focused)) {
      _text.text = widget.element.text;
    }
  }

  bool _focused = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return InspectorGroup(
      title: 'Content',
      children: [
        Focus(
          onFocusChange: (value) => _focused = value,
          child: TextField(
            controller: _text,
            style: Tokens.body,
            maxLength: 120,
            maxLines: 2,
            minLines: 1,
            decoration: InputDecoration(
              counterText: '',
              hintText: 'Your text',
              hintStyle: Tokens.secondary,
              filled: true,
              fillColor: Tokens.ambientBlack.withValues(alpha: 0.35),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 12,
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: const BorderSide(color: Tokens.hairline),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(color: Tokens.accent),
              ),
            ),
            onChanged: (value) => widget.controller.updateSelected(
              (e) => (e as TextElement).copyWith(text: value),
              // Typing must not push an undo entry per keystroke.
              record: false,
            ),
          ),
        ),
      ],
    );
  }
}

class _ShapeGroup extends StatelessWidget {
  const _ShapeGroup({required this.controller, required this.element});

  final EditorController controller;
  final ShapeElement element;

  @override
  Widget build(BuildContext context) {
    final usesRadius =
        element.shapeType == ShapeType.circle ||
        element.shapeType == ShapeType.ring ||
        element.shapeType == ShapeType.polygon ||
        element.shapeType == ShapeType.path;
    final usesStroke =
        element.shapeType == ShapeType.ring ||
        element.shapeType == ShapeType.line ||
        element.shapeType == ShapeType.polygon ||
        element.shapeType == ShapeType.path;

    return InspectorGroup(
      title: 'Shape',
      children: [
        SegmentedRow<ShapeType>(
          label: 'Type',
          value: element.shapeType,
          options: kShapeOptions,
          onChanged: (v) => controller.updateSelected((e) {
            final shape = e as ShapeElement;
            // A path with no outline draws nothing, which would read as the
            // button having failed. Start from a circle, edited in code.
            return shape.copyWith(
              shapeType: v,
              pathData: v == ShapeType.path && shape.pathData.isEmpty
                  ? kStarterPath
                  : null,
            );
          }),
        ),
        if (element.shapeType == ShapeType.polygon)
          InspectorSlider(
            label: 'Sides',
            value: element.polygonSides.toDouble(),
            min: 3,
            max: 12,
            format: (v) => '${v.round()}',
            onChangeStart: controller.beginGesture,
            onChangeEnd: controller.endGesture,
            onChanged: (v) => controller.updateSelected(
              (e) => (e as ShapeElement).copyWith(polygonSides: v.round()),
              record: false,
            ),
          ),
        if (usesRadius)
          InspectorSlider(
            label: 'Radius',
            value: element.radiusRatio,
            min: 0.02,
            max: 0.5,
            format: (v) => v.toStringAsFixed(2),
            onChangeStart: controller.beginGesture,
            onChangeEnd: controller.endGesture,
            onChanged: (v) => controller.updateSelected(
              (e) => (e as ShapeElement).copyWith(radiusRatio: v),
              record: false,
            ),
          ),
        if (usesStroke)
          InspectorSlider(
            label: 'Stroke',
            value: element.strokeWidthDp,
            min: 0.5,
            max: 20,
            format: (v) => '${v.toStringAsFixed(1)} dp',
            onChangeStart: controller.beginGesture,
            onChangeEnd: controller.endGesture,
            onChanged: (v) => controller.updateSelected(
              (e) => (e as ShapeElement).copyWith(strokeWidthDp: v),
              record: false,
            ),
          ),
        InspectorSlider(
          label: 'Rotation',
          value: element.rotation,
          min: -180,
          max: 180,
          format: (v) => '${v.round()}°',
          onChangeStart: controller.beginGesture,
          onChangeEnd: controller.endGesture,
          onChanged: (v) => controller.updateSelected(
            (e) => (e as ShapeElement).copyWith(rotation: v),
            record: false,
          ),
        ),
        InspectorSlider(
          label: 'Scale X',
          value: element.scaleX,
          min: 0.1,
          max: 3.0,
          format: (v) => v.toStringAsFixed(2),
          onChangeStart: controller.beginGesture,
          onChangeEnd: controller.endGesture,
          onChanged: (v) => controller.updateSelected(
            (e) => (e as ShapeElement).copyWith(scaleX: v),
            record: false,
          ),
        ),
        InspectorSlider(
          label: 'Scale Y',
          value: element.scaleY,
          min: 0.1,
          max: 3.0,
          format: (v) => v.toStringAsFixed(2),
          onChangeStart: controller.beginGesture,
          onChangeEnd: controller.endGesture,
          onChanged: (v) => controller.updateSelected(
            (e) => (e as ShapeElement).copyWith(scaleY: v),
            record: false,
          ),
        ),
        if (element.shapeType == ShapeType.rectangle ||
            element.shapeType == ShapeType.line)
          InspectorSlider(
            label: 'Width',
            value: element.widthRatio,
            min: 0.02,
            max: 1.0,
            format: (v) => '${(v * 100).round()}%',
            onChangeStart: controller.beginGesture,
            onChangeEnd: controller.endGesture,
            onChanged: (v) => controller.updateSelected(
              (e) => (e as ShapeElement).copyWith(widthRatio: v),
              record: false,
            ),
          ),
        if (element.shapeType == ShapeType.rectangle)
          InspectorSlider(
            label: 'Height',
            value: element.heightRatio,
            min: 0.01,
            max: 1.0,
            format: (v) => '${(v * 100).round()}%',
            onChangeStart: controller.beginGesture,
            onChangeEnd: controller.endGesture,
            onChanged: (v) => controller.updateSelected(
              (e) => (e as ShapeElement).copyWith(heightRatio: v),
              record: false,
            ),
          ),
      ],
    );
  }
}

class _BatteryGroup extends StatelessWidget {
  const _BatteryGroup({required this.controller, required this.element});

  final EditorController controller;
  final BatteryElement element;

  @override
  Widget build(BuildContext context) {
    return InspectorGroup(
      title: 'Battery',
      children: [
        InspectorToggle(
          label: 'Show percentage',
          value: element.showPercentage,
          onChanged: (v) => controller.updateSelected(
            (e) => (e as BatteryElement).copyWith(showPercentage: v),
          ),
        ),
        InspectorToggle(
          label: 'Show icon',
          value: element.showIcon,
          onChanged: (v) => controller.updateSelected(
            (e) => (e as BatteryElement).copyWith(showIcon: v),
          ),
        ),
      ],
    );
  }
}

class _AnalogGroup extends StatelessWidget {
  const _AnalogGroup({required this.controller, required this.element});

  final EditorController controller;
  final AnalogHandsElement element;

  @override
  Widget build(BuildContext context) {
    return InspectorGroup(
      title: 'Analog dial',
      children: [
        InspectorSlider(
          label: 'Dial radius',
          value: element.radiusRatio,
          min: 0.05,
          max: 0.5,
          format: (v) => v.toStringAsFixed(2),
          onChangeStart: controller.beginGesture,
          onChangeEnd: controller.endGesture,
          onChanged: (v) => controller.updateSelected(
            (e) => (e as AnalogHandsElement).copyWith(radiusRatio: v),
            record: false,
          ),
        ),
        InspectorSlider(
          label: 'Hand thickness',
          value: element.strokeWidthDp,
          min: 1,
          max: 12,
          format: (v) => '${v.toStringAsFixed(1)} dp',
          onChangeStart: controller.beginGesture,
          onChangeEnd: controller.endGesture,
          onChanged: (v) => controller.updateSelected(
            (e) => (e as AnalogHandsElement).copyWith(strokeWidthDp: v),
            record: false,
          ),
        ),
        InspectorToggle(
          label: 'Second hand',
          subtitle: 'Ticks once a second while ambient is open.',
          value: element.showSeconds,
          onChanged: (v) => controller.updateSelected(
            (e) => (e as AnalogHandsElement).copyWith(showSeconds: v),
          ),
        ),
        InspectorToggle(
          label: 'Tick marks',
          value: element.showTicks,
          onChanged: (v) => controller.updateSelected(
            (e) => (e as AnalogHandsElement).copyWith(showTicks: v),
          ),
        ),
        ColorField(
          label: 'Hour hand',
          value: element.hourHandColor,
          onChanged: (v) => controller.updateSelected(
            (e) => (e as AnalogHandsElement).copyWith(hourHandColor: v),
          ),
        ),
        ColorField(
          label: 'Minute hand',
          value: element.minuteHandColor,
          onChanged: (v) => controller.updateSelected(
            (e) => (e as AnalogHandsElement).copyWith(minuteHandColor: v),
          ),
        ),
        ColorField(
          label: 'Second hand',
          value: element.secondHandColor,
          onChanged: (v) => controller.updateSelected(
            (e) => (e as AnalogHandsElement).copyWith(secondHandColor: v),
          ),
        ),
      ],
    );
  }
}

class _BackgroundGroup extends StatelessWidget {
  const _BackgroundGroup({required this.controller});

  final EditorController controller;

  /// Picks a picture, copies it into the app's own store, and points the
  /// background at it.
  ///
  /// The file never becomes part of the design: what the face records is the
  /// name of the copy, so a design shared as a `.clock` carries its picture
  /// with it and never a path into someone else's filesystem.
  Future<void> _pickImage(BuildContext context) async {
    String? failure;
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: FaceImageStore.allowedExtensions.keys.toList(),
        withData: false,
      );
      final path = result?.files.single.path;
      if (path == null) return;

      final name = await FaceImageStore.importFile(File(path));
      final current = controller.face.background;
      controller.setBackground(
        current is ImageBackground
            ? current.copyWith(image: name)
            : ImageBackground(image: name),
      );
    } on ImageRejected catch (e) {
      failure = e.message;
    } on Object {
      failure = 'That image could not be read.';
    }

    if (failure != null && context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(failure)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final background = controller.face.background;

    return InspectorGroup(
      title: 'Background',
      children: [
        Wrap(
          spacing: Tokens.spaceSm,
          runSpacing: Tokens.spaceSm,
          children: [
            _PhotoChip(
              selected: background is ImageBackground,
              onTap: () => _pickImage(context),
            ),
            for (final preset in kBackgroundPresets)
              GestureDetector(
                onTap: () => controller.setBackground(preset.background),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: Color(preset.background.dominantColor),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: preset.background == background
                          ? Tokens.accent
                          : Tokens.hairlineStrong,
                      width: preset.background == background ? 1.6 : 1,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: Color(preset.swatch),
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 7),
                      Text(
                        preset.name,
                        style: Tokens.secondary.copyWith(fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: Tokens.spaceSm),
        ..._backgroundFields(context, background),
      ],
    );
  }

  List<Widget> _backgroundFields(
    BuildContext context,
    ClockBackground background,
  ) {
    return switch (background) {
      SolidBackground(:final color) => [
        ColorField(
          label: 'Canvas',
          value: color,
          onChanged: (v) => controller.setBackground(SolidBackground(v)),
        ),
      ],
      LinearGradientBackground(:final colors) => [
        for (var i = 0; i < colors.length; i++)
          ColorField(
            label: 'Gradient stop ${i + 1}',
            value: colors[i],
            onChanged: (v) {
              final next = [...colors];
              next[i] = v;
              controller.setBackground(LinearGradientBackground(next));
            },
          ),
      ],
      ImageBackground() => [
        _ImageBackgroundFields(
          controller: controller,
          background: background,
          onReplace: () => _pickImage(context),
        ),
      ],
      RadialGlowBackground(
        :final canvasColor,
        :final surfaceColor,
        :final accentGlow,
      ) =>
        [
          ColorField(
            label: 'Canvas',
            value: canvasColor,
            onChanged: (v) => controller.setBackground(
              RadialGlowBackground(
                canvasColor: v,
                surfaceColor: surfaceColor,
                accentGlow: accentGlow,
              ),
            ),
          ),
          ColorField(
            label: 'Surface',
            value: surfaceColor,
            onChanged: (v) => controller.setBackground(
              RadialGlowBackground(
                canvasColor: canvasColor,
                surfaceColor: v,
                accentGlow: accentGlow,
              ),
            ),
          ),
          ColorField(
            label: 'Glow',
            value: accentGlow,
            onChanged: (v) => controller.setBackground(
              RadialGlowBackground(
                canvasColor: canvasColor,
                surfaceColor: surfaceColor,
                accentGlow: v,
              ),
            ),
          ),
        ],
    };
  }
}

/// The "Photo" entry in the background preset row.
///
/// Sits alongside the presets rather than in a separate section because from
/// the user's side it is the same decision — what is behind the clock — even
/// though it is the only one that reaches outside the document.
class _PhotoChip extends StatelessWidget {
  const _PhotoChip({required this.selected, required this.onTap});

  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
      decoration: BoxDecoration(
        color: Tokens.surfaceRaised,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: selected ? Tokens.accent : Tokens.hairlineStrong,
          width: selected ? 1.6 : 1,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.image_outlined,
            size: 13,
            color: selected ? Tokens.accent : Tokens.inkSecondary,
          ),
          const SizedBox(width: 7),
          Text(
            selected ? 'Change photo' : 'Photo',
            style: Tokens.secondary.copyWith(fontSize: 12),
          ),
        ],
      ),
    ),
  );
}

/// Controls for a photographic backdrop.
class _ImageBackgroundFields extends StatelessWidget {
  const _ImageBackgroundFields({
    required this.controller,
    required this.background,
    required this.onReplace,
  });

  final EditorController controller;
  final ImageBackground background;
  final VoidCallback onReplace;

  void _apply(ImageBackground next) => controller.setBackground(next);

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ImagePreview(name: background.image, onTap: onReplace),
        const SizedBox(height: Tokens.spaceSm),
        SegmentedRow<ImageFitMode>(
          label: 'Fit',
          value: background.fit,
          options: [for (final mode in ImageFitMode.values) (mode, mode.title)],
          onChanged: (v) => _apply(background.copyWith(fit: v)),
        ),
        InspectorSlider(
          label: 'Photo opacity',
          value: background.opacity,
          min: 0,
          max: 1,
          format: (v) => '${(v * 100).round()}%',
          onChangeStart: controller.beginGesture,
          onChangeEnd: controller.endGesture,
          onChanged: (v) => _apply(background.copyWith(opacity: v)),
        ),
        InspectorSlider(
          label: 'Scrim',
          value: background.overlayOpacity,
          min: 0,
          max: 1,
          format: (v) => v < 0.01 ? 'None' : '${(v * 100).round()}%',
          onChangeStart: controller.beginGesture,
          onChangeEnd: controller.endGesture,
          onChanged: (v) => _apply(background.copyWith(overlayOpacity: v)),
        ),
        Text(
          'A wash over the photo. Without one, type over a bright picture is '
          'unreadable — and on OLED a full-brightness photo held all night is '
          'the most expensive thing a face can draw.',
          style: Tokens.secondary.copyWith(fontSize: 12),
        ),
        const SizedBox(height: Tokens.spaceSm),
        ColorField(
          label: 'Scrim colour',
          value: background.overlayColor,
          onChanged: (v) => _apply(background.copyWith(overlayColor: v)),
        ),
        ColorField(
          label: 'Behind the photo',
          value: background.canvasColor,
          onChanged: (v) => _apply(background.copyWith(canvasColor: v)),
        ),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () =>
              controller.setBackground(SolidBackground(background.canvasColor)),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                const Icon(
                  Icons.close_rounded,
                  size: 15,
                  color: Tokens.inkTertiary,
                ),
                const SizedBox(width: 8),
                Text(
                  'Remove photo',
                  style: Tokens.secondary.copyWith(fontSize: 13),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Thumbnail of the chosen photo, read straight off the store.
class _ImagePreview extends StatelessWidget {
  const _ImagePreview({required this.name, required this.onTap});

  final String name;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<File?>(
      future: FaceImageStore.resolve(name),
      builder: (context, snapshot) {
        final file = snapshot.data;
        return GestureDetector(
          onTap: onTap,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(Tokens.radiusSm),
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: file == null
                  ? ColoredBox(
                      color: Tokens.surfaceRaised,
                      child: Center(
                        child: Text(
                          snapshot.connectionState == ConnectionState.done
                              ? 'Photo missing'
                              : '',
                          style: Tokens.secondary.copyWith(fontSize: 12),
                        ),
                      ),
                    )
                  : Image.file(
                      file,
                      fit: BoxFit.cover,
                      // The inspector strip is a couple of hundred points
                      // wide; decoding a 12MP original into it would cost more
                      // memory than the face being edited.
                      cacheWidth: 640,
                      errorBuilder: (_, _, _) =>
                          const ColoredBox(color: Tokens.surfaceRaised),
                    ),
            ),
          ),
        );
      },
    );
  }
}

/// Live estimate of how much panel this design lights up.
///
/// Shown while editing rather than buried in a help page, because the moment
/// someone drags a font size to 140 sp is the moment the tradeoff is relevant.
class _PowerGroup extends StatelessWidget {
  const _PowerGroup({required this.controller});

  final EditorController controller;

  @override
  Widget build(BuildContext context) {
    final score = controller.powerScore;
    final label = controller.powerLabel;
    final color = switch (score) {
      < 0.16 => Tokens.accent,
      < 0.34 => Tokens.accentWarm,
      _ => Tokens.danger,
    };

    return InspectorGroup(
      title: 'OLED footprint',
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '$label draw',
                style: Tokens.body
                    .weighted(FontWeight.w600)
                    .copyWith(color: color),
              ),
            ),
            Text('${(score * 100).round()}% lit', style: Tokens.mono),
          ],
        ),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LinearProgressIndicator(
            value: score.clamp(0.02, 1.0),
            minHeight: 5,
            backgroundColor: Tokens.hairlineStrong,
            valueColor: AlwaysStoppedAnimation(color),
          ),
        ),
        Text(
          score < 0.16
              ? 'Great for an all-night nightstand display.'
              : score < 0.34
              ? 'Fine for a few hours. Darker backgrounds cost less.'
              : 'Bright designs draw noticeably more on OLED. '
                    'Consider a darker canvas or smaller type.',
          style: Tokens.secondary.copyWith(fontSize: 12),
        ),
      ],
    );
  }
}
