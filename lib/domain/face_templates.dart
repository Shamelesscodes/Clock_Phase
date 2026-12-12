import 'clock_element.dart';
import 'clock_face.dart';

/// Named background presets offered in the editor.
class BackgroundPreset {
  const BackgroundPreset(this.name, this.background);

  final String name;
  final ClockBackground background;

  /// Swatch shown in the picker.
  int get swatch => background.accentColor;
}

/// The six presets named in the product spec, plus the palettes the built-in
/// faces are drawn from so a user can match one without eyedropping it.
const List<BackgroundPreset> kBackgroundPresets = [
  BackgroundPreset('OLED True Black', SolidBackground(0xFF000000)),
  BackgroundPreset(
    'Deep Space',
    RadialGlowBackground(
      canvasColor: 0xFF05070A,
      surfaceColor: 0xFF0C1016,
      accentGlow: 0xFF4EECD5,
    ),
  ),
  BackgroundPreset(
    'Sunset Glow',
    LinearGradientBackground([0xFF1A0A14, 0xFF3B1226, 0xFF120610]),
  ),
  BackgroundPreset(
    'Cyberpunk Neon',
    LinearGradientBackground([0xFF08010F, 0xFF12002B, 0xFF050010]),
  ),
  BackgroundPreset(
    'Soft Pastel',
    RadialGlowBackground(
      canvasColor: 0xFF0A0710,
      surfaceColor: 0xFF160E1E,
      accentGlow: 0xFFE4A8FF,
    ),
  ),
  BackgroundPreset(
    'Terminal Green',
    RadialGlowBackground(
      canvasColor: 0xFF020604,
      surfaceColor: 0xFF061109,
      accentGlow: 0xFF39FF88,
    ),
  ),
];

/// Color swatches offered next to the hex field.
///
/// Weighted toward light, desaturated tints: on a black canvas these carry
/// enough luminance to read from across a room without lighting many pixels.
const List<int> kSwatches = [
  0xFFFFFFFF,
  0xFFEAFBF7,
  0xFF4EECD5,
  0xFF39FF88,
  0xFF7FA8FF,
  0xFFC7B3FF,
  0xFFFF2E97,
  0xFFFFB3D9,
  0xFFFF8A5B,
  0xFFFFE44E,
  0xFF9BA3B4,
  0xFF5F6878,
];

/// Element kinds the "add element" menu offers, with a sensible starting
/// instance for each.
///
/// New elements land slightly above centre rather than dead centre so they do
/// not stack invisibly on top of an existing centred time element.
ClockElement newElementOf(ElementKind kind, {required int seed}) {
  final id = '${kind.name}_$seed';
  return switch (kind) {
    ElementKind.time => TimeElement(
      id: id,
      yRatio: 0.45,
      color: 0xFFFFFFFF,
      fontSizeSp: 64,
      showSeconds: false,
      format12h: 'hh:mm',
      format24h: 'HH:mm',
    ),
    ElementKind.date => DateElement(
      id: id,
      yRatio: 0.62,
      dateFormat: 'EEEE, MMMM d',
    ),
    ElementKind.text => TextElement(
      id: id,
      yRatio: 0.30,
      text: 'New Text',
      color: 0xFFF2F4F8,
      fontSizeSp: 16,
    ),
    ElementKind.shape => ShapeElement(
      id: id,
      yRatio: 0.5,
      color: 0xFF4EECD5,
      shapeType: ShapeType.ring,
      radiusRatio: 0.30,
      opacity: 0.35,
    ),
    ElementKind.battery => BatteryElement(
      id: id,
      yRatio: 0.80,
      color: 0xFF4EECD5,
    ),
    ElementKind.analogHands => AnalogHandsElement(
      id: id,
      yRatio: 0.5,
      radiusRatio: 0.30,
    ),
    ElementKind.dotScale => DotScaleElement(id: id, yRatio: 0.5, dotCount: 19),
  };
}

/// Date format options in the inspector, paired with a readable label.
const List<(String pattern, String label)> kDateFormats = [
  ('EEEE, MMMM d', 'Tuesday, August 11'),
  ('EEE, MMM d', 'Tue, Aug 11'),
  ('MMMM d, yyyy', 'August 11, 2026'),
  ('yyyy-MM-dd', '2026-08-11'),
  ('yyyy.MM.dd', '2026.08.11'),
  ('d MMMM', '11 August'),
  ('EEEE', 'Tuesday'),
];

/// An empty canvas for starting from nothing.
ClockFace blankFace({required int seed}) => ClockFace(
  id: 'face_$seed',
  name: 'Untitled Face',
  author: const Author(name: 'You'),
  background: kBackgroundPresets[1].background,
  elements: [
    const TimeElement(
      id: 'time_main',
      yRatio: 0.45,
      color: 0xFFEAFBF7,
      fontSizeSp: 72,
      showSeconds: false,
      format12h: 'hh:mm',
      format24h: 'HH:mm',
    ),
    const DateElement(id: 'date_sub', yRatio: 0.64, dateFormat: 'EEEE, MMMM d'),
  ],
  metadata: const {'category': 'Minimal'},
);
