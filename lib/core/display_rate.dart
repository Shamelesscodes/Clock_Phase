import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Requests a display refresh rate from the platform.
///
/// The Flutter framework has no API for this — the panel's scan rate is a
/// window attribute owned by Android — so it goes through a method channel to
/// [MainActivity].
///
/// This matters because the render pipeline being idle does not make the
/// display idle. A face that repaints once a minute still sits on a panel
/// scanning 120 times a second, and that scanning draws power regardless.
/// Dropping to the lowest supported mode while the clock is just sitting there
/// is a saving nothing in Dart can achieve.
///
/// Every call is best-effort: fixed-rate panels have nothing to switch to, and
/// the system may refuse the request. Failures are swallowed rather than
/// surfaced, because a refresh-rate hint is never worth taking the screen down.
abstract final class DisplayRate {
  static const MethodChannel _channel = MethodChannel('org.openclock/display');

  /// How the app sits when it is *not* being a clock.
  ///
  /// Upright, and only upright. The editor, the library, and the settings list
  /// are phone screens — long scrolling columns and a drag-and-drop canvas —
  /// and none of them has a landscape design. Ambient mode is the one surface
  /// with a real answer for both, so it is the one surface allowed to change
  /// this, and it puts this back on the way out.
  ///
  /// This is why the Auto Rotate setting stopped turning the whole app on its
  /// side: leaving ambient used to restore all four orientations, which handed
  /// the sensor to every other screen in the app as well.
  static const List<DeviceOrientation> appOrientations = [
    DeviceOrientation.portraitUp,
  ];

  /// Puts the app back upright. The counterpart to whatever ambient asked for.
  static Future<void> restoreAppOrientation() async {
    await SystemChrome.setPreferredOrientations(appOrientations);
    // The framework list alone does not release a native sensor lock, so the
    // platform side is told to let go as well.
    await setOrientation('clear');
  }

  /// Asks the platform to follow the physical device orientation, ignoring the
  /// system rotation lock.
  ///
  /// [mode] is `auto`, `landscape`, `portrait`, or `clear`.
  ///
  /// Needed because `SystemChrome.setPreferredOrientations` cannot say this.
  /// Both of its ways of expressing "any orientation" — the full list of four,
  /// and the empty list — resolve to Android modes that defer to the user's
  /// rotation lock, so on a phone with rotation locked (which is most of them)
  /// the app's Auto Rotate setting had no effect whatsoever.
  ///
  /// Returns whether the platform accepted it. Falls back silently elsewhere;
  /// on iOS and desktop there is no channel and the caller's
  /// `setPreferredOrientations` call still stands.
  static Future<bool> setOrientation(String mode) async {
    try {
      return await _channel.invokeMethod<bool>('setOrientation', {
            'mode': mode,
          }) ??
          false;
    } on Object {
      return false;
    }
  }

  static List<double>? _supported;

  /// Rates the panel advertises, ascending. Empty when unknown.
  static Future<List<double>> supportedRates() async {
    if (_supported != null) return _supported!;
    try {
      final rates = await _channel.invokeListMethod<double>(
        'supportedRefreshRates',
      );
      return _supported = rates ?? const [];
    } on Object {
      return _supported = const [];
    }
  }

  /// True when the device has more than one mode to choose between — the only
  /// case where the setting can do anything.
  static Future<bool> isSupported() async =>
      (await supportedRates()).length > 1;

  /// Requests [hz]. Returns the rate the platform actually settled on, or null
  /// when the request could not be made.
  static Future<double?> request(int hz) async {
    try {
      return await _channel.invokeMethod<double>('setRefreshRate', {'hz': hz});
    } on Object catch (error) {
      debugPrint('DisplayRate.request failed: $error');
      return null;
    }
  }

  /// Releases the request so the system resumes its own rate selection.
  ///
  /// Must run when ambient mode closes: leaving a 30 Hz request in place would
  /// make the rest of the phone feel broken.
  static Future<void> clear() async {
    try {
      await _channel.invokeMethod<void>('clearRefreshRate');
    } on Object catch (error) {
      debugPrint('DisplayRate.clear failed: $error');
    }
  }

  @visibleForTesting
  static void resetCacheForTest() => _supported = null;
}
