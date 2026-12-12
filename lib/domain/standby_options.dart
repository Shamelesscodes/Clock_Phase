import 'dart:convert';
import '../data/image_store.dart';

/// Named albums hold local image-store names. The original slideshow remains
/// the Library album and continues to use its existing preference key.
class StandbyOptions {
  const StandbyOptions([this.data = const {}]);
  final Map<String, dynamic> data;
  StandbyOptions change(Map<String, dynamic> updates) =>
      StandbyOptions({...data, ...updates});
  bool enabled(String key) => data[key] == true;
  String get album => albums.containsKey(data['album']) ? data['album'] : '';
  Map<String, List<String>> get albums {
    final entries = data['albums'];
    if (entries is! Map) return {};
    return {
      for (final entry in entries.entries)
        if (entry.key is String && entry.value is List)
          entry.key as String: (entry.value as List)
              .whereType<String>()
              .where(FaceImageStore.isSafeName)
              .toList(),
    };
  }

  int minute(String key, int fallback) {
    final value = data[key];
    return value is int && value >= 0 && value < 1440 ? value : fallback;
  }

  String profile(DateTime now) {
    final work = minute('workStart', 540), sleep = minute('sleepStart', 1320);
    final t = now.hour * 60 + now.minute;
    final working = work < sleep
        ? t >= work && t < sleep
        : t >= work || t < sleep;
    return working ? 'work' : 'sleep';
  }

  ({double brightness, String effects, int color}) style(String key) {
    final stored = data[key];
    final values = stored is Map ? stored : const {};
    final brightness = values['brightness'];
    final effects = values['effects'];
    final color = values['color'];
    final work = key == 'work';
    return (
      brightness: brightness is num && brightness.isFinite
          ? brightness.toDouble().clamp(0.1, 1.0)
          : work
          ? 0.78
          : 0.24,
      effects:
          effects is String &&
              const ['full', 'reduced', 'minimal'].contains(effects)
          ? effects
          : work
          ? 'full'
          : 'minimal',
      color: color is int
          ? color
          : work
          ? 0xff8edcdd
          : 0xffffa578,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is StandbyOptions && jsonEncode(data) == jsonEncode(other.data);
  @override
  int get hashCode => jsonEncode(data).hashCode;
}
