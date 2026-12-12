import 'package:battery_plus/battery_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/dock_launcher.dart';
import '../core/time/clock_ticker.dart';
import '../core/now_playing.dart';
import '../data/face_repository.dart';
import '../data/local/face_dao.dart';
import '../data/prefs/settings_store.dart';
import '../domain/app_settings.dart';
import '../domain/clock_face.dart';
import '../render/image_accent.dart';

/// Services resolved once at startup and injected here by `main`.
final settingsStoreProvider = Provider<SettingsStore>(
  (ref) => throw UnimplementedError('Overridden in main()'),
);

final faceDaoProvider = Provider<FaceDao>(
  (ref) => throw UnimplementedError('Overridden in main()'),
);

final faceRepositoryProvider = Provider<FaceRepository>(
  (ref) => FaceRepository(ref.watch(faceDaoProvider)),
);

// ── settings ────────────────────────────────────────────────────────────────

class SettingsController extends Notifier<AppSettings> {
  @override
  AppSettings build() => ref.read(settingsStoreProvider).load();

  /// Writes through on every change. Settings are small and changed rarely by
  /// hand, so there is nothing to gain from batching, and a nightstand app can
  /// be killed by the OS at any moment.
  void update(AppSettings Function(AppSettings) transform) {
    final next = transform(state);
    if (next == state) return;
    state = next;
    ref.read(settingsStoreProvider).save(next);
  }

  Future<void> resetToDefaults() async {
    // Cancel only the daily Standby start. User-created alarms and timers
    // share the native scheduler and have their own independent lifecycle.
    if (defaultTargetPlatform == TargetPlatform.android) {
      await const MethodChannel(
        'org.openclock/alarms',
      ).invokeMethod<bool>('standbySchedule', -1);
    }
    const defaults = AppSettings();
    final albums = state.standby.albums;
    final next = defaults.copyWith(
      photos: state.photos,
      widgetPreferences: defaults.widgetPreferences.copyWith(
        tasks: state.widgetPreferences.tasks,
      ),
      standby: albums.isEmpty
          ? defaults.standby
          : defaults.standby.change({'albums': albums}),
    );
    state = next;
    await ref.read(settingsStoreProvider).save(next);
    await DockLauncher.syncSchedule();
  }
}

final settingsProvider = NotifierProvider<SettingsController, AppSettings>(
  SettingsController.new,
);

/// Convenience selector so decorative widgets rebuild only on effects changes.
final _scheduledStyle =
    Provider.autoDispose<({double brightness, String effects, int color})?>((
      ref,
    ) {
      final options = ref.watch(settingsProvider.select((s) => s.standby));
      if (!options.enabled('profiles')) return null;
      final clock = ClockTicker();
      final period = options.profile(clock.value);
      clock.addListener(() {
        if (options.profile(clock.value) != period) ref.invalidateSelf();
      });
      ref.onDispose(clock.dispose);
      return options.style(period);
    });

final effectsLevelProvider = Provider.autoDispose<EffectsLevel>((ref) {
  final style = ref.watch(_scheduledStyle);
  return style == null
      ? ref.watch(settingsProvider.select((s) => s.effectsLevel))
      : EffectsLevel.values.byName(style.effects);
});

/// The chosen UI accent, so the app root rebuilds only when it changes.
final uiAccentProvider = Provider.autoDispose<int?>(
  (ref) =>
      ref.watch(_scheduledStyle)?.color ??
      ref.watch(settingsProvider.select((s) => s.uiAccentColor)),
);

// ── face library ────────────────────────────────────────────────────────────

/// Every face available to display: bundled plus user-saved.
class FaceLibrary extends AsyncNotifier<List<ClockFace>> {
  @override
  Future<List<ClockFace>> build() =>
      ref.watch(faceRepositoryProvider).listAll();

  Future<void> refresh() async {
    state = await AsyncValue.guard(
      () => ref.read(faceRepositoryProvider).listAll(),
    );
  }

  Future<void> save(ClockFace face) async {
    await ref.read(faceRepositoryProvider).save(face);
    await refresh();
  }

  Future<void> delete(String id) async {
    await ref.read(faceRepositoryProvider).delete(id);

    // Never leave the ambient screen pointed at a face that no longer exists.
    if (ref.read(settingsProvider).activeFaceId == id) {
      ref
          .read(settingsProvider.notifier)
          .update((s) => s.copyWith(clearActiveFace: true));
    }
    await refresh();
  }

  Future<ClockFace> duplicate(ClockFace face) async {
    final copy = await ref.read(faceRepositoryProvider).duplicate(face);
    await refresh();
    return copy;
  }
}

final faceLibraryProvider = AsyncNotifierProvider<FaceLibrary, List<ClockFace>>(
  FaceLibrary.new,
);

// ── battery ─────────────────────────────────────────────────────────────────

@immutable
class BatteryStatus {
  const BatteryStatus({this.percent, this.isCharging = false});

  final int? percent;
  final bool isCharging;

  @override
  bool operator ==(Object other) =>
      other is BatteryStatus &&
      other.percent == percent &&
      other.isCharging == isCharging;

  @override
  int get hashCode => Object.hash(percent, isCharging);
}

/// Battery level and charge state.
///
/// Charge *state* arrives on a platform stream, which is free. Charge *level*
/// has to be polled, so it deliberately has no timer of its own: the ambient
/// screen calls [refresh] from the minute tick it already runs. A dedicated
/// battery poller would be an entire extra wakeup source to save a value that
/// moves a percent an hour.
class BatteryController extends Notifier<BatteryStatus> {
  final Battery _battery = Battery();

  @override
  BatteryStatus build() {
    final sub = _battery.onBatteryStateChanged.listen((batteryState) {
      final charging =
          batteryState == BatteryState.charging ||
          batteryState == BatteryState.full;
      if (charging != state.isCharging) {
        state = BatteryStatus(percent: state.percent, isCharging: charging);
        // The charger coming out ends a dock session. Telling the platform
        // now releases the once-per-charge latch immediately, so the next
        // time a cable goes in the dock opens straight away rather than
        // waiting for the fallback job to notice the session had ended.
        if (!charging) DockLauncher.syncSchedule();
      }
      // A state transition is the one moment the level reliably jumped.
      refresh();
    });
    ref.onDispose(sub.cancel);

    refresh();
    return const BatteryStatus();
  }

  Future<void> refresh() async {
    try {
      final level = await _battery.batteryLevel;
      if (level != state.percent) {
        state = BatteryStatus(percent: level, isCharging: state.isCharging);
      }
    } on Object {
      // Emulators and some OEM builds do not implement the channel. A missing
      // percentage renders as "--%" rather than taking the screen down.
    }
  }
}

final batteryProvider = NotifierProvider<BatteryController, BatteryStatus>(
  BatteryController.new,
);

/// What the device is currently playing, or null when nothing is.
///
/// One subscription for the whole app: the platform stream is broadcast, and
/// keeping the provider alive means paging away from the tile and back does
/// not tear down and re-establish the media session listener.
final nowPlayingProvider = StreamProvider<NowPlaying?>(
  (ref) => NowPlayingService.stream(),
);

// ── face accents ────────────────────────────────────────────────────────────

/// The accent read out of a stored background photograph, or null when the
/// picture has no hue worth taking.
///
/// Kept alive rather than auto-disposed: the answer is a property of a file
/// that does not change, [ImageAccent] caches it anyway, and paging back to a
/// face should not re-decode anything.
final imageAccentProvider = FutureProvider.family<int?, String>(
  (ref, image) => ImageAccent.of(image),
);

/// The colour surfaces beside [face] should tint themselves with.
///
/// Most backgrounds state this outright. A photograph cannot, so the answer is
/// sampled from the picture and arrives a frame or two late — until it does,
/// the background's own declared accent stands in, which is why this returns a
/// colour rather than an [AsyncValue] and never leaves a caller without one.
int faceAccent(WidgetRef ref, ClockFace face) {
  final background = face.background;
  if (background is ImageBackground) {
    return ref.watch(imageAccentProvider(background.image)).valueOrNull ??
        background.accentColor;
  }
  return background.accentColor;
}
