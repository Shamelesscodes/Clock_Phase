import 'package:flutter/services.dart';

/// The platform side of opening the dock when a charger is connected.
///
/// The detection itself is native and has to be — the app is not running when
/// the cable goes in, so a `BroadcastReceiver` is the only thing that can
/// notice. This class is the small surface Dart needs on top of it: whether
/// this launch came from that receiver, and whether the receiver is allowed to
/// launch anything at all.
///
/// ## The permission
///
/// Android 10 and later forbid an app in the background from starting an
/// activity. The exemption this app can hold is `SYSTEM_ALERT_WINDOW`
/// ("Display over other apps"), which only the user can grant, and only in
/// system settings.
///
/// That makes the feature genuinely conditional rather than merely
/// best-effort, which is why [canStartFromBackground] exists and why the
/// settings screen asks about it up front. A toggle that silently never fires
/// is worse than one that explains what it still needs.
abstract final class DockLauncher {
  static const MethodChannel _channel = MethodChannel('org.openclock/display');

  /// Arms or cancels the charging job to match the saved settings.
  ///
  /// Called after any change to the dock settings and once on launch. The
  /// platform side reads the same preferences this app already writes, so
  /// there is nothing to pass — which also means the two can never disagree
  /// about the window.
  ///
  /// Re-arming on launch matters: a job with a charging constraint is
  /// one-shot, and although the service re-arms itself after each run, an
  /// install or an app-data clear leaves nothing scheduled.
  static Future<void> syncSchedule() async {
    try {
      await _channel.invokeMethod<bool>('syncDockSchedule');
    } on Object {
      // No channel, or an older platform: the setting simply stays inert.
    }
  }

  /// Whether this launch was caused by the charger job, clearing the flag
  /// as it reads it.
  ///
  /// Consumed rather than merely read, so that leaving the dock and coming
  /// back to the app later does not throw the user straight back into it.
  static Future<bool> consumeDockLaunch() async {
    try {
      return await _channel.invokeMethod<bool>('consumeDockLaunch') ?? false;
    } on Object {
      return false;
    }
  }

  /// Whether the receiver is currently permitted to open the app.
  ///
  /// False means the setting is on but cannot fire. True on Android 9 and
  /// below, where no permission was needed, and on platforms without the
  /// channel, where the question does not arise.
  static Future<bool> canStartFromBackground() async {
    try {
      return await _channel.invokeMethod<bool>('canStartFromBackground') ??
          true;
    } on Object {
      return true;
    }
  }

  /// Opens the system page where the permission is granted.
  ///
  /// There is no in-app dialog for this one — the platform deliberately makes
  /// it a deliberate trip into settings.
  static Future<void> requestBackgroundStartPermission() async {
    try {
      await _channel.invokeMethod<bool>('requestBackgroundStartPermission');
    } on Object {
      // Nothing to do: the setting simply stays inert, which the UI reports.
    }
  }
}
