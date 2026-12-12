import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The platform side of showing the clock over the lock screen.
///
/// A phone put down for the night is a locked phone, so a nightstand clock that
/// needs unlocking first is not really a nightstand clock. Android's answer is
/// a pair of window attributes — show over the keyguard, and wake the display
/// to do it — that only the activity can set, which is why this goes through a
/// method channel to `MainActivity`.
///
/// Two things this deliberately is *not*:
///
/// - **A way past a secure lock screen.** The clock is drawn in front of the
///   keyguard; the keyguard stays armed underneath and still wants a credential
///   for anything else on the phone.
/// - **A background capability.** Nothing here can bring the app forward on its
///   own. It governs how an activity that is already being started is shown,
///   which is why the auto-dock setting and this one are useful together and
///   neither replaces the other.
///
/// Every call is best-effort. On iOS, desktop, and under test there is nothing
/// behind the channel, and a clock is never worth taking down over a window
/// attribute — so failures resolve to "no" rather than throwing.
class LockscreenService {
  const LockscreenService({this.channel = defaultChannel});

  static const MethodChannel defaultChannel = MethodChannel(
    'org.openclock/lockscreen',
  );

  /// Overridden in tests. Production always uses [defaultChannel].
  @visibleForTesting
  final MethodChannel channel;

  /// Puts the app in front of the keyguard and lets it wake the display.
  ///
  /// Returns whether the platform accepted the request.
  Future<bool> enableShowWhenLocked() => _setShowWhenLocked(true);

  /// Hands the keyguard back.
  ///
  /// Must run when ambient mode closes, and it is why the manifest declaring
  /// the capability is not the same thing as the feature being on: an app left
  /// floating over the lock screen after the user walked away from the dock is
  /// a privacy problem, not a feature.
  Future<bool> disableShowWhenLocked() => _setShowWhenLocked(false);

  Future<bool> _setShowWhenLocked(bool enabled) async {
    try {
      return await channel.invokeMethod<bool>('setShowWhenLocked', {
            'enabled': enabled,
          }) ??
          false;
    } on Object catch (error) {
      debugPrint('LockscreenService.setShowWhenLocked failed: $error');
      return false;
    }
  }

  /// Whether the keyguard is currently up.
  ///
  /// Asked before offering to dismiss it, so that leaving ambient mode on an
  /// unlocked phone does not put a PIN prompt in front of someone who never
  /// locked it.
  Future<bool> isDeviceLocked() async {
    try {
      return await channel.invokeMethod<bool>('isDeviceLocked') ?? false;
    } on Object {
      // No channel means no keyguard as far as this app can tell.
      return false;
    }
  }

  /// Asks the system to take the keyguard down, prompting for the user's PIN,
  /// pattern, or biometric if the device is secured.
  ///
  /// Returns whether the phone actually ended up unlocked. False is an ordinary
  /// outcome — the user can dismiss the prompt — and the caller should treat it
  /// as "they stayed locked", not as an error.
  Future<bool> dismissKeyguard() async {
    try {
      return await channel.invokeMethod<bool>('dismissKeyguard') ?? false;
    } on Object catch (error) {
      debugPrint('LockscreenService.dismissKeyguard failed: $error');
      return false;
    }
  }

  /// Whether the platform can show an activity over the keyguard at all.
  ///
  /// True on every Android this ships to, by one API or the other; false is
  /// what everywhere else answers, and the settings screen uses it to hide a
  /// toggle that could not do anything.
  Future<bool> isSupported() async {
    try {
      return await channel.invokeMethod<bool>('isShowWhenLockedSupported') ??
          false;
    } on Object {
      return false;
    }
  }
}

/// One service for the app.
///
/// Stateless and const, so this is an injection point rather than a cache: a
/// test overrides it with a service on a mock channel, and nothing else has to
/// know that the real one talks to Android.
final lockscreenServiceProvider = Provider<LockscreenService>(
  (ref) => const LockscreenService(),
);

/// Whether this platform can put the app in front of the keyguard.
///
/// Asked once and kept, because the answer is a property of the build the app
/// is running on and cannot change while it runs.
final lockscreenSupportedProvider = FutureProvider<bool>(
  (ref) => ref.watch(lockscreenServiceProvider).isSupported(),
);
