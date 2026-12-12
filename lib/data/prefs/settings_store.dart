import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/app_settings.dart';
import '../../domain/widget_preferences.dart';
import '../../domain/standby_options.dart';
import '../../render/burn_in.dart';
import '../image_store.dart';

/// Reads and writes [AppSettings] as flat preference keys.
///
/// Enums are persisted by *name* rather than index so reordering a enum
/// declaration later cannot silently reinterpret a saved value as a different
/// setting.
class SettingsStore {
  SettingsStore(this._prefs);

  final SharedPreferences _prefs;

  static Future<SettingsStore> open() async =>
      SettingsStore(await SharedPreferences.getInstance());

  static const _k24Hour = 'is_24_hour';
  static const _kBurnStrength = 'burn_in_strength';
  static const _kBurnMode = 'burn_in_mode';
  static const _kBrightness = 'ambient_brightness';
  static const _kEffects = 'effects_level';
  static const _kLayout = 'standby_layout';
  static const _kNightTrigger = 'night_mode_trigger';
  static const _kNightStart = 'night_start_hour';
  static const _kNightEnd = 'night_end_hour';
  static const _kActiveFace = 'active_face_id';
  static const _kSystemBrightness = 'control_system_brightness';
  static const _kRefreshRate = 'refresh_rate_hz';
  static const _kOrientation = 'ambient_orientation';
  static const _kNightTint = 'night_tint_strength';
  static const _kFaceScale = 'face_scale';
  static const _kWidgets = 'ambient_widgets';
  // Read by the Android broadcast receiver as well as by this class, so the
  // names are part of a contract with native code rather than private.
  // DockReceiver.kt reads them back with a `flutter.` prefix, which is how the
  // shared_preferences plugin namespaces everything it writes.
  static const _kDockOnCharge = 'dock_on_charge';
  static const _kFaceInk = 'face_ink_color';
  static const _kDockDelay = 'dock_delay_minutes';
  static const _kDockStart = 'dock_start_hour';
  static const _kDockEnd = 'dock_end_hour';
  static const _kWidgetColor = 'widget_color';
  static const _kPhotos = 'widget_photos';
  static const _kPhotoInterval = 'widget_photo_interval_minutes';
  // Read by MainActivity before the first frame as well as by this class, so
  // the name is part of a contract with native code rather than private.
  static const _kShowOverLockscreen = 'show_over_lockscreen';
  static const _kUiAccent = 'ui_accent_color';
  static const _kWidgetPreferences = 'widget_preferences';

  AppSettings load() {
    const defaults = AppSettings();
    return AppSettings(
      is24Hour: _prefs.getBool(_k24Hour) ?? defaults.is24Hour,
      burnInStrength:
          (_prefs.getDouble(_kBurnStrength) ?? defaults.burnInStrength).clamp(
            0.0,
            1.0,
          ),
      burnInMode: _enum(BurnInMode.values, _kBurnMode, defaults.burnInMode),
      ambientBrightness:
          (_prefs.getDouble(_kBrightness) ?? defaults.ambientBrightness).clamp(
            AppSettings.minAmbientBrightness,
            1.0,
          ),
      effectsLevel: _enum(
        EffectsLevel.values,
        _kEffects,
        defaults.effectsLevel,
      ),
      standbyLayout: _enum(
        StandbyLayout.values,
        _kLayout,
        defaults.standbyLayout,
      ),
      nightModeTrigger: _enum(
        NightModeTrigger.values,
        _kNightTrigger,
        defaults.nightModeTrigger,
      ),
      nightStartHour: (_prefs.getInt(_kNightStart) ?? defaults.nightStartHour)
          .clamp(0, 23),
      nightEndHour: (_prefs.getInt(_kNightEnd) ?? defaults.nightEndHour).clamp(
        0,
        23,
      ),
      // Not persisted on purpose. The override is a "for now" answer given at
      // the nightstand, and carrying it across a relaunch days later would
      // leave a schedule the user still has configured permanently ignored.
      nightOverride: null,
      nightTintStrength:
          (_prefs.getDouble(_kNightTint) ?? defaults.nightTintStrength).clamp(
            0.0,
            1.0,
          ),
      activeFaceId: _prefs.getString(_kActiveFace),
      controlSystemBrightness:
          _prefs.getBool(_kSystemBrightness) ??
          defaults.controlSystemBrightness,
      // These two were written on every save but never read back, so the
      // refresh rate and the orientation lock silently reverted to their
      // defaults on each launch.
      refreshRateHz: (_prefs.getInt(_kRefreshRate) ?? defaults.refreshRateHz)
          .clamp(AppSettings.minRefreshRateHz, AppSettings.maxRefreshRateHz),
      orientation: _enum(
        AmbientOrientation.values,
        _kOrientation,
        defaults.orientation,
      ),
      faceScale: (_prefs.getDouble(_kFaceScale) ?? defaults.faceScale).clamp(
        AppSettings.minFaceScale,
        AppSettings.maxFaceScale,
      ),
      widgets: _widgets(defaults.widgets),
      dockOnCharge: _prefs.getBool(_kDockOnCharge) ?? defaults.dockOnCharge,
      dockDelayMinutes:
          (_prefs.getInt(_kDockDelay) ?? defaults.dockDelayMinutes).clamp(
            0,
            AppSettings.maxDockDelayMinutes,
          ),
      dockStartHour: (_prefs.getInt(_kDockStart) ?? defaults.dockStartHour)
          .clamp(0, 23),
      dockEndHour: (_prefs.getInt(_kDockEnd) ?? defaults.dockEndHour).clamp(
        0,
        23,
      ),
      // Absent means "follow the face", which is why this one is not defaulted.
      widgetColor: _prefs.getInt(_kWidgetColor),
      faceInkColor: _prefs.getInt(_kFaceInk),
      photos: _photos(),
      photoIntervalMinutes:
          (_prefs.getInt(_kPhotoInterval) ?? defaults.photoIntervalMinutes)
              .clamp(
                AppSettings.minPhotoIntervalMinutes,
                AppSettings.maxPhotoIntervalMinutes,
              ),
      showOverLockscreen:
          _prefs.getBool(_kShowOverLockscreen) ?? defaults.showOverLockscreen,
      uiAccentColor: _prefs.getInt(_kUiAccent),
      widgetPreferences: _widgetPreferences(),
      standby: _standby(),
    );
  }

  /// Reads the widget list, dropping any name this build no longer knows.
  ///
  /// An empty *stored* list is a real choice — the user turned every tile off
  /// — and has to survive, which is why absence and emptiness are told apart
  /// rather than both falling back to the defaults.
  List<AmbientWidget> _widgets(List<AmbientWidget> fallback) {
    final stored = _prefs.getStringList(_kWidgets);
    if (stored == null) return fallback;

    final byName = {for (final w in AmbientWidget.values) w.name: w};
    return {
      for (final name in stored)
        if (byName[name] case final widget?) widget,
    }.toList();
  }

  WidgetPreferences _widgetPreferences() {
    final raw = _prefs.getString(_kWidgetPreferences);
    if (raw != null) {
      try {
        final json = jsonDecode(raw);
        if (json is Map<String, dynamic>) {
          return WidgetPreferences.fromJson(json);
        }
      } on FormatException {
        return const WidgetPreferences();
      }
    }
    return const WidgetPreferences();
  }

  StandbyOptions _standby() {
    try {
      final data = jsonDecode(_prefs.getString('standby_options') ?? '{}');
      if (data is Map<String, dynamic>) return StandbyOptions(data);
    } on FormatException {
      return const StandbyOptions();
    }
    return const StandbyOptions();
  }

  /// Reads the Photos tile's slideshow, dropping anything that is no longer a
  /// name this app would have written.
  ///
  /// The list survives a reinstall of the app's preferences but the files may
  /// not, so a name that has gone stale is skipped rather than left to render
  /// as a permanently blank slide.
  List<String> _photos() {
    final stored = _prefs.getStringList(_kPhotos);
    if (stored == null) return const [];
    return [
      for (final name in stored.take(AppSettings.maxPhotos))
        if (FaceImageStore.isSafeName(name)) name,
    ];
  }

  Future<void> save(AppSettings s) async {
    await Future.wait([
      _prefs.setString('standby_options', jsonEncode(s.standby.data)),
      _prefs.setBool(_k24Hour, s.is24Hour),
      _prefs.setDouble(_kBurnStrength, s.burnInStrength),
      _prefs.setString(_kBurnMode, s.burnInMode.name),
      _prefs.setDouble(_kBrightness, s.ambientBrightness),
      _prefs.setString(_kEffects, s.effectsLevel.name),
      _prefs.setString(_kLayout, s.standbyLayout.name),
      _prefs.setString(_kNightTrigger, s.nightModeTrigger.name),
      _prefs.setInt(_kNightStart, s.nightStartHour),
      _prefs.setInt(_kNightEnd, s.nightEndHour),
      _prefs.setBool(_kSystemBrightness, s.controlSystemBrightness),
      _prefs.setInt(_kRefreshRate, s.refreshRateHz),
      _prefs.setString(_kOrientation, s.orientation.name),
      _prefs.setDouble(_kNightTint, s.nightTintStrength),
      _prefs.setDouble(_kFaceScale, s.faceScale),
      _prefs.setStringList(_kWidgets, [
        for (final widget in s.widgets) widget.name,
      ]),
      _prefs.setString(
        _kWidgetPreferences,
        jsonEncode(s.widgetPreferences.toJson()),
      ),
      _prefs.setBool(_kDockOnCharge, s.dockOnCharge),
      _prefs.setInt(_kDockDelay, s.dockDelayMinutes),
      _prefs.setInt(_kDockStart, s.dockStartHour),
      _prefs.setInt(_kDockEnd, s.dockEndHour),
      _prefs.setStringList(
        _kPhotos,
        s.photos.take(AppSettings.maxPhotos).toList(),
      ),
      _prefs.setInt(_kPhotoInterval, s.photoIntervalMinutes),
      _prefs.setBool(_kShowOverLockscreen, s.showOverLockscreen),
      if (s.widgetColor != null)
        _prefs.setInt(_kWidgetColor, s.widgetColor!)
      else
        _prefs.remove(_kWidgetColor),
      if (s.uiAccentColor != null)
        _prefs.setInt(_kUiAccent, s.uiAccentColor!)
      else
        _prefs.remove(_kUiAccent),
      if (s.faceInkColor != null)
        _prefs.setInt(_kFaceInk, s.faceInkColor!)
      else
        _prefs.remove(_kFaceInk),
      if (s.activeFaceId != null)
        _prefs.setString(_kActiveFace, s.activeFaceId!)
      else
        _prefs.remove(_kActiveFace),
    ]);
  }

  T _enum<T extends Enum>(List<T> values, String key, T fallback) {
    final stored = _prefs.getString(key);
    if (stored == null) return fallback;
    for (final value in values) {
      if (value.name == stored) return value;
    }
    return fallback;
  }
}
