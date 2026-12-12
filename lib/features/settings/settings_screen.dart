import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/display_rate.dart';
import '../../core/dock_launcher.dart';
import '../../core/now_playing.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/glass_surface.dart';
import '../../data/image_store.dart';
import '../../domain/app_settings.dart';
import '../../domain/clock_face.dart';
import '../../render/burn_in.dart';
import '../../render/face_image_cache.dart';
import '../../services/lockscreen_service.dart';
import 'widget_options.dart';
import 'standby_options_controls.dart';
import '../editor/controls.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final controller = ref.read(settingsProvider.notifier);

    return AmbientBackdrop(
      alignment: const Alignment(0, -0.9),
      child: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            Tokens.spaceLg,
            Tokens.spaceLg,
            Tokens.spaceLg,
            120,
          ),
          children: [
            Text('Settings', style: Tokens.display),
            const SizedBox(height: Tokens.spaceLg),

            _Card(
              title: 'Appearance',
              subtitle:
                  'The accent the app itself uses — tabs, switches, sliders '
                  'and selections. Faces keep their own colours.',
              children: [
                _AccentColorPicker(
                  value: settings.uiAccentColor,
                  onChanged: (v) => controller.update(
                    (s) => v == null
                        ? s.copyWith(clearUiAccent: true)
                        : s.copyWith(uiAccentColor: v),
                  ),
                ),
              ],
            ),

            // Power first: it is the setting this app is actually about.
            _Card(
              title: 'Power',
              initiallyExpanded: true,
              subtitle:
                  'The display is the only meaningful consumer here. '
                  'Every option below trades some polish for panel draw.',
              children: [
                _OptionList<EffectsLevel>(
                  label: 'Visual effects',
                  value: settings.effectsLevel,
                  options: [
                    for (final level in EffectsLevel.values)
                      (level, level.title, level.description),
                  ],
                  onChanged: (v) =>
                      controller.update((s) => s.copyWith(effectsLevel: v)),
                ),
                const SizedBox(height: Tokens.spaceMd),
                InspectorSlider(
                  label: 'Ambient brightness',
                  value: settings.ambientBrightness,
                  min: AppSettings.minAmbientBrightness,
                  max: 1.0,
                  format: (v) => '${(v * 100).round()}%',
                  onChanged: (v) => controller.update(
                    (s) => s.copyWith(ambientBrightness: v),
                  ),
                ),
                InspectorToggle(
                  label: 'Dim the backlight too',
                  subtitle:
                      'Lowers the system backlight in ambient mode. '
                      'Saves far more than dimming the pixels alone.',
                  value: settings.controlSystemBrightness,
                  onChanged: (v) => controller.update(
                    (s) => s.copyWith(controlSystemBrightness: v),
                  ),
                ),
                const SizedBox(height: Tokens.spaceSm),
                const _RefreshRateControl(),
              ],
            ),

            _Card(
              title: 'Burn-in protection',
              subtitle:
                  'A static clock left on for hours can ghost into an OLED panel. '
                  'These defenses cost nothing to run.',
              children: [
                _OptionList<BurnInMode>(
                  label: 'Method',
                  value: settings.burnInMode,
                  options: [
                    for (final mode in BurnInMode.values)
                      (mode, mode.title, mode.description),
                  ],
                  onChanged: (v) =>
                      controller.update((s) => s.copyWith(burnInMode: v)),
                ),
                const SizedBox(height: Tokens.spaceMd),
                InspectorSlider(
                  label: 'Strength',
                  value: settings.burnInStrength,
                  min: 0,
                  max: 1,
                  format: BurnInStrength.label,
                  onChanged: (v) =>
                      controller.update((s) => s.copyWith(burnInStrength: v)),
                ),
                Text(
                  BurnInStrength.describe(settings.burnInStrength),
                  style: Tokens.secondary.copyWith(fontSize: 12),
                ),
              ],
            ),

            _Card(
              title: 'StandBy',
              children: [
                _OptionList<StandbyLayout>(
                  label: 'Layout',
                  value: settings.standbyLayout,
                  options: [
                    for (final layout in StandbyLayout.values)
                      (layout, layout.title, layout.description),
                  ],
                  onChanged: (v) =>
                      controller.update((s) => s.copyWith(standbyLayout: v)),
                ),
                Text(
                  'Swiping across the ambient display walks these three in '
                  'order and updates this setting, so you rarely need it here. '
                  'Swiping along it changes the face, or the tile beside it.',
                  style: Tokens.secondary.copyWith(fontSize: 12),
                ),
                const SizedBox(height: Tokens.spaceMd),
                _OptionList<AmbientOrientation>(
                  label: 'Orientation',
                  value: settings.orientation,
                  options: [
                    for (final o in AmbientOrientation.values)
                      (o, o.title, o.description),
                  ],
                  onChanged: (v) =>
                      controller.update((s) => s.copyWith(orientation: v)),
                ),
                const SizedBox(height: Tokens.spaceMd),
                SegmentedRow<bool>(
                  label: 'Time format',
                  value: settings.is24Hour,
                  options: const [(true, '24-hour'), (false, '12-hour')],
                  onChanged: (v) =>
                      controller.update((s) => s.copyWith(is24Hour: v)),
                ),
                Text(
                  'Faces set to a specific clock keep it; this only applies to '
                  'elements following the system.',
                  style: Tokens.secondary.copyWith(fontSize: 12),
                ),
                const SizedBox(height: Tokens.spaceMd),
                InspectorSlider(
                  label: 'Face size',
                  value: settings.faceScale,
                  min: AppSettings.minFaceScale,
                  max: AppSettings.maxFaceScale,
                  format: (v) => '${(v * 100).round()}%',
                  onChanged: (v) =>
                      controller.update((s) => s.copyWith(faceScale: v)),
                ),
                Text(
                  'Scales every face in ambient mode. Faces are drawn for a '
                  'phone held at arm’s length; a nightstand is further.',
                  style: Tokens.secondary.copyWith(fontSize: 12),
                ),
                const SizedBox(height: Tokens.spaceMd),
                const _LockscreenToggle(),
              ],
            ),

            _Card(
              title: 'Widgets',
              subtitle: 'Choose which tiles appear and set their swipe order.',
              children: [
                _WidgetPicker(
                  selected: settings.widgets,
                  photosEmpty: settings.albumPhotos.isEmpty,
                  onChanged: (v) =>
                      controller.update((s) => s.copyWith(widgets: v)),
                ),
                WidgetOptions(settings: settings, update: controller.update),
                const SizedBox(height: Tokens.spaceMd),
                _WidgetColorPicker(
                  value: settings.widgetColor,
                  onChanged: (v) => controller.update(
                    (s) => v == null
                        ? s.copyWith(clearWidgetColor: true)
                        : s.copyWith(widgetColor: v),
                  ),
                ),
                if (settings.widgets.contains(AmbientWidget.nowPlaying))
                  const _MediaPermissionNotice(),
                if (settings.widgets.contains(AmbientWidget.photos)) ...[
                  const AlbumOptions(),
                  _PhotoLibrary(
                    key: ValueKey(settings.standby.album),
                    photos: settings.albumPhotos,
                    onChanged: (v) => controller.update((s) {
                      final album = settings.standby.album;
                      if (album.isEmpty) return s.copyWith(photos: v);
                      return s.copyWith(
                        standby: s.standby.change({
                          'albums': {...s.standby.albums, album: v},
                        }),
                      );
                    }),
                  ),
                  if (settings.albumPhotos.length > 1) ...[
                    const SizedBox(height: Tokens.spaceMd),
                    // Typed rather than dragged: the interval is a number
                    // people arrive with already decided, and hunting for it
                    // along a track covering a full hour is the slow way to
                    // enter something you could have said.
                    InspectorStepper(
                      label: 'Slide every',
                      value: settings.photoIntervalMinutes,
                      min: AppSettings.minPhotoIntervalMinutes,
                      max: AppSettings.maxPhotoIntervalMinutes,
                      suffix: 'min',
                      helper:
                          'From 1 to 60 minutes. The slideshow advances off '
                          'the clock tick the ambient screen already runs, so '
                          'a shorter interval costs nothing extra — but whole '
                          'minutes is as fine as it goes, because that is when '
                          'the screen wakes.',
                      onChanged: (v) => controller.update(
                        (s) => s.copyWith(photoIntervalMinutes: v),
                      ),
                    ),
                  ],
                ],
                if (settings.widgets.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: Tokens.spaceSm),
                    child: Text(
                      'With none selected the clock takes the whole display '
                      'and the swipe that brings the pane out does nothing, '
                      'as though the layout were set to full bleed.',
                      style: Tokens.secondary.copyWith(fontSize: 12),
                    ),
                  )
                // Only when the pane is genuinely off screen. Widget-only is
                // the *most* these are shown, so the old `!= twoPane` test read
                // as a warning at exactly the wrong moment.
                else if (!settings.standbyLayout.showsWidgets)
                  Padding(
                    padding: const EdgeInsets.only(top: Tokens.spaceSm),
                    child: Text(
                      'The pane is currently swiped away, so these are hidden '
                      'until it is pulled back out — from the display itself, '
                      'or from the layout setting above.',
                      style: Tokens.secondary.copyWith(
                        fontSize: 12,
                        color: Tokens.accentWarm,
                      ),
                    ),
                  ),
              ],
            ),

            _Card(
              title: 'Smart automation',
              subtitle: 'Daily Standby schedules and room-light adjustments.',
              children: const [AutomationOptions()],
            ),
            _Card(
              title: 'Night mode',
              subtitle:
                  'Warms the display and drops the blue channel. Easier on '
                  'dark-adapted eyes, and cheaper to light.',
              children: [
                SegmentedRow<NightModeTrigger>(
                  label: 'When',
                  value: settings.nightModeTrigger,
                  options: [
                    for (final trigger in NightModeTrigger.values)
                      (trigger, trigger.title),
                  ],
                  // Choosing a trigger is the user saying what they want from
                  // now on, which supersedes whatever they told the ambient
                  // toggle earlier — so the override is dropped here rather
                  // than sitting silently on top of the new choice.
                  onChanged: (v) => controller.update(
                    (s) => s.copyWith(
                      nightModeTrigger: v,
                      clearNightOverride: true,
                    ),
                  ),
                ),
                if (settings.isNightOverridden)
                  _OverrideNotice(
                    on: settings.nightOverride ?? false,
                    onClear: () => controller.update(
                      (s) => s.copyWith(clearNightOverride: true),
                    ),
                  ),
                const SizedBox(height: Tokens.spaceMd),
                InspectorSlider(
                  label: 'Tint strength',
                  value: settings.nightTintStrength,
                  min: 0.2,
                  max: 1.0,
                  format: (v) => '${(v * 100).round()}%',
                  onChanged: (v) => controller.update(
                    (s) => s.copyWith(nightTintStrength: v),
                  ),
                ),
                if (settings.nightModeTrigger ==
                    NightModeTrigger.scheduled) ...[
                  const SizedBox(height: Tokens.spaceMd),
                  Row(
                    children: [
                      Expanded(
                        child: InspectorSlider(
                          label: 'From',
                          value: settings.nightStartHour.toDouble(),
                          min: 0,
                          max: 23,
                          divisions: 23,
                          format: _formatHour,
                          onChanged: (v) => controller.update(
                            (s) => s.copyWith(nightStartHour: v.round()),
                          ),
                        ),
                      ),
                      const SizedBox(width: Tokens.spaceMd),
                      Expanded(
                        child: InspectorSlider(
                          label: 'Until',
                          value: settings.nightEndHour.toDouble(),
                          min: 0,
                          max: 23,
                          divisions: 23,
                          format: _formatHour,
                          onChanged: (v) => controller.update(
                            (s) => s.copyWith(nightEndHour: v.round()),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),

            const _AutoDockCard(),

            const _AboutCard(),
            const _ResetSettingsButton(),
          ],
        ),
      ),
    );
  }

  static String _formatHour(double value) {
    final hour = value.round();
    final suffix = hour < 12 ? 'am' : 'pm';
    final display = hour % 12 == 0 ? 12 : hour % 12;
    return '$display$suffix';
  }
}

class _ResetSettingsButton extends ConsumerStatefulWidget {
  const _ResetSettingsButton();
  @override
  ConsumerState<_ResetSettingsButton> createState() =>
      _ResetSettingsButtonState();
}

class _ResetSettingsButtonState extends ConsumerState<_ResetSettingsButton> {
  bool busy = false;

  Future<void> reset() async {
    setState(() => busy = true);
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Reset all settings?'),
          content: const Text(
            'Restore default appearance, widgets and Standby settings, including schedules. Your saved faces, photos, tasks and alarms are kept.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Reset settings'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      await ref.read(settingsProvider.notifier).resetToDefaults();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Default settings restored.')),
        );
      }
    } on Exception {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not finish resetting settings. Try again.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    icon: const Icon(Icons.restore),
    label: const Text('Reset all settings to defaults'),
    onPressed: busy ? null : reset,
  );
}

/// Refresh-rate cap for ambient mode.
///
/// Kept separate because it is the one setting whose availability depends on
/// hardware: a fixed-rate panel has nothing to switch to, and showing a live
/// slider that silently does nothing would be worse than saying so.
class _RefreshRateControl extends ConsumerStatefulWidget {
  const _RefreshRateControl();

  @override
  ConsumerState<_RefreshRateControl> createState() =>
      _RefreshRateControlState();
}

class _RefreshRateControlState extends ConsumerState<_RefreshRateControl> {
  List<double>? _rates;

  @override
  void initState() {
    super.initState();
    DisplayRate.supportedRates().then((rates) {
      if (mounted) setState(() => _rates = rates);
    });
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final controller = ref.read(settingsProvider.notifier);
    final rates = _rates;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InspectorSlider(
          label: 'Ambient refresh rate',
          value: settings.refreshRateHz.toDouble(),
          min: AppSettings.minRefreshRateHz.toDouble(),
          max: AppSettings.maxRefreshRateHz.toDouble(),
          // Snap to whole 10 Hz steps: the panel rounds to a supported mode
          // anyway, so finer control would be a lie.
          divisions:
              (AppSettings.maxRefreshRateHz - AppSettings.minRefreshRateHz) ~/
              10,
          format: (v) => '${v.round()} Hz',
          onChanged: (v) =>
              controller.update((s) => s.copyWith(refreshRateHz: v.round())),
        ),
        Text(switch (rates) {
          null => 'Checking what this display supports…',
          [] =>
            'This display did not report its modes; the request may be '
                'ignored.',
          [_] =>
            'This display runs at a fixed rate, so this setting will have '
                'no effect.',
          _ =>
            'The clock only repaints once a minute, but the panel keeps '
                'scanning. Supported here: '
                '${rates.map((r) => '${r.round()}').join(', ')} Hz.',
        }, style: Tokens.secondary.copyWith(fontSize: 12)),
      ],
    );
  }
}

/// Says that the ambient toggle is currently overruling the schedule.
///
/// Without this the two controls would silently disagree: the schedule would
/// read "22:00 to 07:00" while the screen stayed bright, with nothing on this
/// page explaining why.
class _OverrideNotice extends StatelessWidget {
  const _OverrideNotice({required this.on, required this.onClear});

  final bool on;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: Tokens.spaceSm),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onClear,
        child: Row(
          children: [
            Icon(
              on ? Icons.nightlight_round : Icons.wb_sunny_outlined,
              size: 16,
              color: Tokens.accentWarm,
            ),
            const SizedBox(width: Tokens.spaceSm),
            Expanded(
              child: Text(
                on
                    ? 'Turned on by hand from the ambient screen. '
                          'Tap to follow the schedule again.'
                    : 'Turned off by hand from the ambient screen. '
                          'Tap to follow the schedule again.',
                style: Tokens.secondary.copyWith(
                  fontSize: 12,
                  color: Tokens.accentWarm,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Picks the pictures the Photos tile cycles through.
///
/// Every file is copied into the app's own store on the way in, validated as a
/// real image first. The alternative — remembering the path the picker handed
/// back — would mean an app that keeps a standing claim on a location in the
/// user's storage and reads it forever, which is not a bargain a clock should
/// be making.
///
/// There is no Google Photos option here, and the note below says why: reading
/// someone's library needs an account, a network round trip, and an API that
/// since 2025 only returns media the requesting app itself uploaded. A picture
/// Google Photos has synced to the device shows up in the picker like any
/// other, which is the part that was actually wanted.
class _PhotoLibrary extends StatefulWidget {
  const _PhotoLibrary({
    super.key,
    required this.photos,
    required this.onChanged,
  });

  final List<String> photos;
  final ValueChanged<List<String>> onChanged;

  @override
  State<_PhotoLibrary> createState() => _PhotoLibraryState();
}

class _PhotoLibraryState extends State<_PhotoLibrary> {
  bool _busy = false;

  Future<void> _add() async {
    if (_busy) return;
    setState(() => _busy = true);

    var added = 0;
    String? failure;
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: FaceImageStore.allowedExtensions.keys.toList(),
        allowMultiple: true,
        withData: false,
      );

      final next = [...widget.photos];
      for (final picked in result?.files ?? const <PlatformFile>[]) {
        if (next.length >= AppSettings.maxPhotos) break;
        final path = picked.path;
        if (path == null) continue;
        try {
          final name = await FaceImageStore.importFile(File(path));
          // Re-picking the same picture is a no-op rather than a duplicate
          // slide: the store names by content, so the second import is the
          // same name.
          if (!next.contains(name)) {
            next.add(name);
            added++;
          }
        } on ImageRejected catch (e) {
          failure = e.message;
        }
      }
      if (mounted && added > 0) widget.onChanged(next);
    } on Object {
      failure = 'Those files could not be read.';
    }

    if (mounted) setState(() => _busy = false);
    if (failure != null && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(failure)));
    }
  }

  /// Forgets a picture, and deletes the copy if nothing else refers to it.
  ///
  /// Only the slideshow is checked, not every saved face — a face pointing at
  /// a file this removed would render without its backdrop, so the bytes stay
  /// unless no face could want them. Erring toward keeping a few kilobytes is
  /// the right side to err on.
  Future<void> _remove(String name) async {
    final next = [...widget.photos]..remove(name);
    widget.onChanged(next);
    if (await _isOrphaned(name)) {
      await FaceImageStore.remove(name);
      FaceImageCache.forget(name);
    }
  }

  Future<bool> _isOrphaned(String name) async {
    // Resolved before the await: the context may be gone by the time the
    // repository answers, and reaching through a dead one is a crash.
    final container = ProviderScope.containerOf(context, listen: false);
    final repository = container.read(faceRepositoryProvider);

    final faces = await repository.listAll();
    final settings = container.read(settingsProvider);
    if (settings.photos.contains(name) ||
        settings.standby.albums.values.any((photos) => photos.contains(name))) {
      return false;
    }
    return !faces.any(
      (face) =>
          face.background is ImageBackground &&
          (face.background as ImageBackground).image == name,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: Tokens.spaceMd),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Photos', style: Tokens.secondary),
          const SizedBox(height: 8),
          Wrap(
            spacing: Tokens.spaceSm,
            runSpacing: Tokens.spaceSm,
            children: [
              for (final name in widget.photos)
                _PhotoThumb(name: name, onRemove: () => _remove(name)),
              if (widget.photos.length < AppSettings.maxPhotos)
                _AddPhotoButton(busy: _busy, onTap: _add),
            ],
          ),
          const SizedBox(height: Tokens.spaceSm),
          Text(
            widget.photos.isEmpty
                ? 'Pick a few pictures. The tile changes to the next one every '
                      'couple of minutes, which also keeps a single bright '
                      'image from ghosting into an OLED panel overnight.'
                : '${widget.photos.length} of ${AppSettings.maxPhotos}. Each '
                      'is copied into the app, so moving or deleting the '
                      'original will not empty the tile.',
            style: Tokens.secondary.copyWith(fontSize: 12),
          ),
          const SizedBox(height: 6),
          Text(
            'No Google Photos sign-in: reading a cloud library needs an '
            'account and a network, and since 2025 its API only returns media '
            'the requesting app uploaded itself. Anything Google Photos has '
            'saved to this device appears in the picker already.',
            style: Tokens.secondary.copyWith(
              fontSize: 12,
              color: Tokens.inkTertiary,
            ),
          ),
        ],
      ),
    );
  }
}

class _PhotoThumb extends StatelessWidget {
  const _PhotoThumb({required this.name, required this.onRemove});

  final String name;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 66,
      height: 66,
      child: Stack(
        children: [
          Positioned.fill(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(Tokens.radiusSm),
              child: FutureBuilder<File?>(
                future: FaceImageStore.resolve(name),
                builder: (context, snapshot) {
                  final file = snapshot.data;
                  if (file == null) {
                    return const ColoredBox(color: Tokens.surfaceRaised);
                  }
                  return Image.file(
                    file,
                    fit: BoxFit.cover,
                    cacheWidth: 200,
                    errorBuilder: (_, _, _) =>
                        const ColoredBox(color: Tokens.surfaceRaised),
                  );
                },
              ),
            ),
          ),
          Positioned(
            top: -6,
            right: -6,
            child: GestureDetector(
              onTap: onRemove,
              behavior: HitTestBehavior.opaque,
              child: const Padding(
                padding: EdgeInsets.all(8),
                child: Icon(Icons.cancel, size: 18, color: Tokens.inkSecondary),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AddPhotoButton extends StatelessWidget {
  const _AddPhotoButton({required this.busy, required this.onTap});

  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: Container(
      width: 66,
      height: 66,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(Tokens.radiusSm),
        border: Border.all(color: Tokens.hairlineStrong),
      ),
      child: Center(
        child: busy
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Tokens.inkTertiary,
                ),
              )
            : const Icon(Icons.add, color: Tokens.inkSecondary),
      ),
    ),
  );
}

/// Checklist of the widget tiles the ambient pane may show.
///
/// Order follows the enum rather than the order they were switched on, so the
/// arrangement is the same every time a tile is toggled off and back.
class _WidgetPicker extends StatelessWidget {
  const _WidgetPicker({
    required this.selected,
    required this.onChanged,
    required this.photosEmpty,
  });

  final List<AmbientWidget> selected;
  final ValueChanged<List<AmbientWidget>> onChanged;

  /// Whether the Photos tile has nothing to show yet, so the row can say so
  /// rather than letting the user find an empty tile at the nightstand.
  final bool photosEmpty;

  @override
  Widget build(BuildContext context) {
    void move(int from, int to) {
      final next = [...selected];
      next.insert(to, next.removeAt(from));
      onChanged(next);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var index = 0; index < selected.length; index++)
          _Row(
            widget: selected[index],
            checked: true,
            unconfigured: selected[index].needsPhotos && photosEmpty,
            onTap: () => onChanged([...selected]..removeAt(index)),
            moveEarlier: index > 0 ? () => move(index, index - 1) : null,
            moveLater: index + 1 < selected.length
                ? () => move(index, index + 1)
                : null,
          ),
        for (final widget in AmbientWidget.values)
          if (!selected.contains(widget))
            _Row(
              widget: widget,
              checked: false,
              onTap: () => onChanged([...selected, widget]),
            ),
      ],
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.widget,
    required this.checked,
    required this.onTap,
    this.unconfigured = false,
    this.moveEarlier,
    this.moveLater,
  });

  final AmbientWidget widget;
  final bool checked;
  final VoidCallback onTap;
  final VoidCallback? moveEarlier;
  final VoidCallback? moveLater;

  /// Selected, but with nothing to draw until something is chosen below.
  final bool unconfigured;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Icon(
                checked ? Icons.check_box : Icons.check_box_outline_blank,
                size: 18,
                color: checked ? Tokens.accent : Tokens.inkTertiary,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(widget.title, style: Tokens.body.copyWith(fontSize: 14)),
                  const SizedBox(height: 2),
                  Text(
                    checked && unconfigured
                        ? 'No pictures chosen yet — add some below.'
                        : widget.description,
                    style: Tokens.secondary.copyWith(
                      fontSize: 12,
                      // The one tile with a running cost says so in the
                      // colour the rest of the app uses for "this draws
                      // power", and a tile that cannot draw anything yet
                      // borrows the same colour to say so.
                      color:
                          checked && (widget.needsSecondTicks || unconfigured)
                          ? Tokens.accentWarm
                          : null,
                    ),
                  ),
                ],
              ),
            ),
            if (checked && (moveEarlier != null || moveLater != null)) ...[
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: 'Move ${widget.title} earlier',
                onPressed: moveEarlier,
                icon: const Icon(Icons.arrow_upward, size: 17),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: 'Move ${widget.title} later',
                onPressed: moveLater,
                icon: const Icon(Icons.arrow_downward, size: 17),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// One collapsible section of the settings list.
///
/// Collapsed by default, and that is the point. Every option on this screen
/// carries an explanation of the tradeoff behind it, which is right when you
/// are deciding and is dead weight the rest of the time — expanded, the whole
/// list ran to several screens of prose you had to scroll past to reach the one
/// switch you came for. Closed, the same list is a page of headings.
///
/// Power stays open, because it is the setting this app is actually about and
/// the one most likely to be the reason someone opened this screen.
class _Card extends StatefulWidget {
  const _Card({
    required this.title,
    required this.children,
    this.subtitle,
    this.initiallyExpanded = false,
  });

  final String title;
  final String? subtitle;
  final List<Widget> children;
  final bool initiallyExpanded;

  @override
  State<_Card> createState() => _CardState();
}

class _CardState extends State<_Card> {
  late bool _open = widget.initiallyExpanded;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: Tokens.spaceSm),
      child: GlassSurface(
        padding: const EdgeInsets.all(Tokens.spaceMd),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() => _open = !_open),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.title.toUpperCase(),
                      style: Tokens.overline,
                    ),
                  ),
                  AnimatedRotation(
                    turns: _open ? 0.5 : 0,
                    duration: Tokens.motionFast,
                    curve: Tokens.motionCurve,
                    child: const Icon(
                      Icons.expand_more_rounded,
                      size: 18,
                      color: Tokens.inkTertiary,
                    ),
                  ),
                ],
              ),
            ),

            // Built only while open rather than merely hidden: a settings list
            // is a dozen sections of sliders and pickers, and inflating all of
            // them to show three is work nobody asked for.
            if (_open) ...[
              const SizedBox(height: Tokens.spaceSm),
              if (widget.subtitle != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: Tokens.spaceMd),
                  child: Text(
                    widget.subtitle!,
                    style: Tokens.secondary.copyWith(fontSize: 12.5),
                  ),
                ),
              ...widget.children,
            ],
          ],
        ),
      ),
    );
  }
}

/// Radio list where each option carries an explanation.
///
/// Used instead of a segmented control wherever the difference between the
/// options is a tradeoff the user needs described, not just named.
class _OptionList<T> extends StatelessWidget {
  const _OptionList({
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  final String label;
  final T value;
  final List<(T value, String title, String description)> options;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: Tokens.secondary),
        const SizedBox(height: 6),
        for (final (optionValue, title, description) in options)
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => onChanged(optionValue),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Icon(
                      optionValue == value
                          ? Icons.radio_button_checked
                          : Icons.radio_button_off,
                      size: 18,
                      color: optionValue == value
                          ? Tokens.accent
                          : Tokens.inkTertiary,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: Tokens.body.copyWith(fontSize: 14)),
                        // Only under the option actually chosen. The others
                        // explain roads not taken, and printing all of them
                        // turned a three-way choice into eight lines of prose.
                        // The names alone are enough to pick between them, and
                        // picking one shows its reasoning.
                        if (optionValue == value) ...[
                          const SizedBox(height: 2),
                          Text(
                            description,
                            style: Tokens.secondary.copyWith(fontSize: 12),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _AboutCard extends StatelessWidget {
  const _AboutCard();

  @override
  Widget build(BuildContext context) {
    return GlassSurface(
      padding: const EdgeInsets.all(Tokens.spaceMd),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionLabel('About'),
          Text(
            'Clock Phase',
            style: const TextStyle(
              fontFamily: Tokens.fontSerif,
              fontSize: 26,
              color: Tokens.inkPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Faces are declarative JSON — layout data only, never code. '
            'Imported .clock packages are size-capped and path-checked '
            'before anything is read.',
            style: Tokens.secondary.copyWith(fontSize: 12.5),
          ),
          const SizedBox(height: Tokens.spaceSm),
          Text(
            'Schema v1 · MIT licensed · works fully offline',
            style: Tokens.mono.copyWith(fontSize: 11),
          ),
        ],
      ),
    );
  }
}

/// Opening the dock automatically when a charger is connected.
///
/// Stateful, and separate from the rest of the settings list, because it is
/// the one setting whose availability is not the app's to decide: Android 10
/// and later block an app in the background from starting an activity unless
/// the user has granted "Display over other apps" by hand. The permission can
/// also be revoked at any time from system settings, so it is re-checked every
/// time this screen is shown rather than remembered.
class _AutoDockCard extends ConsumerStatefulWidget {
  const _AutoDockCard();

  @override
  ConsumerState<_AutoDockCard> createState() => _AutoDockCardState();
}

class _AutoDockCardState extends ConsumerState<_AutoDockCard>
    with WidgetsBindingObserver {
  bool? _permitted;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Granting the permission means leaving for system settings and coming
    // back, so returning is exactly when the answer may have changed.
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    final granted = await DockLauncher.canStartFromBackground();
    if (mounted) setState(() => _permitted = granted);
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final controller = ref.read(settingsProvider.notifier);
    final blocked = settings.dockOnCharge && _permitted == false;

    return _Card(
      title: 'Dock on charge',
      subtitle:
          'Opens the ambient display when you plug in during these hours, so '
          'setting the phone down on its stand is the whole interaction.',
      children: [
        InspectorToggle(
          label: 'Open when charging starts',
          subtitle: 'Only between the hours below.',
          value: settings.dockOnCharge,
          onChanged: (v) {
            controller.update((s) => s.copyWith(dockOnCharge: v));
            // The platform reads the saved value, so the write has to land
            // before the job is armed against it.
            DockLauncher.syncSchedule();
            if (v) _refresh();
          },
        ),
        if (settings.dockOnCharge) ...[
          const SizedBox(height: Tokens.spaceSm),
          InspectorStepper(
            label: 'Wait before opening',
            value: settings.dockDelayMinutes,
            min: 0,
            max: AppSettings.maxDockDelayMinutes,
            suffix: 'min',
            helper:
                'Counted from the moment the cable goes in. Zero opens the '
                'dock straight away, which suits a nightstand stand; a few '
                'minutes suits a phone that gets plugged in at a desk, where '
                'the app appearing at once is an interruption.',
            onChanged: (v) {
              controller.update((s) => s.copyWith(dockDelayMinutes: v));
              DockLauncher.syncSchedule();
            },
          ),
          const SizedBox(height: Tokens.spaceMd),
          Row(
            children: [
              Expanded(
                child: InspectorSlider(
                  label: 'From',
                  value: settings.dockStartHour.toDouble(),
                  min: 0,
                  max: 23,
                  divisions: 23,
                  format: SettingsScreen._formatHour,
                  onChanged: (v) {
                    controller.update(
                      (s) => s.copyWith(dockStartHour: v.round()),
                    );
                    DockLauncher.syncSchedule();
                  },
                ),
              ),
              const SizedBox(width: Tokens.spaceMd),
              Expanded(
                child: InspectorSlider(
                  label: 'Until',
                  value: settings.dockEndHour.toDouble(),
                  min: 0,
                  max: 23,
                  divisions: 23,
                  format: SettingsScreen._formatHour,
                  onChanged: (v) {
                    controller.update(
                      (s) => s.copyWith(dockEndHour: v.round()),
                    );
                    DockLauncher.syncSchedule();
                  },
                ),
              ),
            ],
          ),
        ],
        if (blocked) ...[
          const SizedBox(height: Tokens.spaceMd),
          // Stated plainly rather than left to fail quietly. Without the
          // permission the receiver still runs and still decides to open the
          // dock — the system simply drops the request, with nothing to see.
          GestureDetector(
            onTap: DockLauncher.requestBackgroundStartPermission,
            child: Container(
              padding: const EdgeInsets.all(Tokens.spaceMd),
              decoration: BoxDecoration(
                color: Tokens.accentWarm.withValues(alpha: 0.10),
                borderRadius: Tokens.tileRadius,
                border: Border.all(
                  color: Tokens.accentWarm.withValues(alpha: 0.35),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.open_in_new_rounded,
                    size: 16,
                    color: Tokens.accentWarm,
                  ),
                  const SizedBox(width: Tokens.spaceSm),
                  Expanded(
                    child: Text(
                      'Android blocks apps from opening themselves in the '
                      'background. Tap to allow "Display over other apps" — '
                      'without it this setting cannot fire.',
                      style: Tokens.secondary.copyWith(
                        fontSize: 12,
                        color: Tokens.inkPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Accent colour for the widget tiles.
///
/// "Follow face" is first and is the default, because a pane that picks up the
/// hue of the clock beside it is the behaviour the tiles were designed around.
/// The fixed colours are for people who page through faces and want the pane
/// to stay put.
/// `2 min`, or `1 hr` at the top of the range.

/// Whether ambient mode may draw itself in front of the keyguard.
///
/// Its own widget because the toggle is conditional on the platform being able
/// to honour it, and a switch that silently does nothing is worse than one that
/// is absent. It also says plainly what turning it on means, which is not
/// "unlock my phone" — the keyguard stays armed underneath — but "show this to
/// whoever picks the phone up".
class _LockscreenToggle extends ConsumerWidget {
  const _LockscreenToggle();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final supported = ref.watch(lockscreenSupportedProvider).valueOrNull;
    if (supported != true) return const SizedBox.shrink();

    final settings = ref.watch(settingsProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InspectorToggle(
          label: 'Show over lock screen',
          subtitle:
              'Ambient mode draws in front of the keyguard and wakes the '
              'display to do it, so a docked phone becomes a clock without '
              'being unlocked first.',
          value: settings.showOverLockscreen,
          onChanged: (v) => ref
              .read(settingsProvider.notifier)
              .update((s) => s.copyWith(showOverLockscreen: v)),
        ),
        if (settings.showOverLockscreen)
          Padding(
            padding: const EdgeInsets.only(top: Tokens.spaceXs),
            child: Text(
              'Your phone stays locked — nothing here unlocks it, and leaving '
              'ambient asks the system for your PIN or biometric the normal '
              'way. But the clock, and anything beside it, is visible to '
              'whoever is in the room.',
              style: Tokens.secondary.copyWith(
                fontSize: 12,
                color: Tokens.accentWarm,
              ),
            ),
          ),
      ],
    );
  }
}

class _WidgetColorPicker extends StatelessWidget {
  const _WidgetColorPicker({required this.value, required this.onChanged});

  /// Packed ARGB, or null for "follow the face on screen".
  final int? value;
  final ValueChanged<int?> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Tile colour', style: Tokens.secondary),
        const SizedBox(height: Tokens.spaceSm),
        Wrap(
          spacing: Tokens.spaceSm,
          runSpacing: Tokens.spaceSm,
          children: [
            _Swatch(
              color: null,
              selected: value == null,
              onTap: () => onChanged(null),
            ),
            for (final argb in AppSettings.widgetPalette)
              _Swatch(
                color: Color(argb),
                selected: value == argb,
                onTap: () => onChanged(argb),
              ),
          ],
        ),
        const SizedBox(height: Tokens.spaceSm),
        Text(
          value == null
              ? 'Each tile takes its accent from the face beside it — sampled '
                    'from the picture itself when that face is backed by a '
                    'photograph.'
              : 'Every tile uses this colour, whichever face is showing.',
          style: Tokens.secondary.copyWith(fontSize: 12),
        ),
      ],
    );
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({
    required this.color,
    required this.selected,
    required this.onTap,
  });

  /// Null renders the "follow the face" option, which has no single colour of
  /// its own — so it is drawn as a spectrum rather than picking one arbitrarily.
  final Color? color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final swatch = color;
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: swatch,
          gradient: swatch != null
              ? null
              : const SweepGradient(
                  colors: [
                    Color(0xFF4EECD5),
                    Color(0xFFFFB877),
                    Color(0xFFF7A8C4),
                    Color(0xFF9BB4FF),
                    Color(0xFF4EECD5),
                  ],
                ),
          border: Border.all(
            color: selected ? Tokens.inkPrimary : Tokens.hairlineStrong,
            width: selected ? 2 : 1,
          ),
        ),
        child: selected
            ? const Icon(
                Icons.check_rounded,
                size: 18,
                color: Color(0xFF07080B),
              )
            : null,
      ),
    );
  }
}

/// Picks the UI accent from a continuous spectrum.
///
/// Two tracks rather than a 2D field: hue along a rainbow, then intensity from
/// grey up to that hue at full strength. Brightness is deliberately not a
/// control — the accent sits on a near-black base with dark text on top of it
/// in a few places, so it is held high enough to stay legible whatever is
/// chosen.
class _AccentColorPicker extends StatefulWidget {
  const _AccentColorPicker({required this.value, required this.onChanged});

  /// Packed ARGB, or null for [Tokens.defaultAccent].
  final int? value;
  final ValueChanged<int?> onChanged;

  @override
  State<_AccentColorPicker> createState() => _AccentColorPickerState();
}

class _AccentColorPickerState extends State<_AccentColorPicker> {
  static const double _brightness = 0.93;

  late double _hue;
  late double _saturation;

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(_AccentColorPicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Only re-derive when the colour arrived from elsewhere. Round-tripping our
    // own output would lose the hue at zero intensity, where grey has none, and
    // the hue thumb would jump to red.
    if (widget.value != _argb) _sync();
  }

  void _sync() {
    final hsv = HSVColor.fromColor(
      widget.value == null ? Tokens.defaultAccent : Color(widget.value!),
    );
    _hue = hsv.hue;
    _saturation = hsv.saturation;
  }

  int get _argb =>
      HSVColor.fromAHSV(1, _hue, _saturation, _brightness).toColor().toARGB32();

  void _set({double? hue, double? saturation}) {
    setState(() {
      _hue = hue ?? _hue;
      _saturation = saturation ?? _saturation;
    });
    widget.onChanged(_argb);
  }

  @override
  Widget build(BuildContext context) {
    final current = Color(_argb);
    final pureHue = HSVColor.fromAHSV(1, _hue, 1, _brightness).toColor();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: current,
                shape: BoxShape.circle,
                border: Border.all(color: Tokens.hairlineStrong),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                '#${(_argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}',
                style: Tokens.mono.copyWith(color: Tokens.inkPrimary),
              ),
            ),
            if (widget.value != null)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => widget.onChanged(null),
                child: Padding(
                  padding: const EdgeInsets.all(Tokens.spaceSm),
                  child: Text(
                    'Reset',
                    style: Tokens.secondary.copyWith(color: Tokens.accent),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: Tokens.spaceMd),
        Text('Hue', style: Tokens.secondary),
        const SizedBox(height: 6),
        _SpectrumTrack(
          key: const ValueKey('accent-hue'),
          colors: [
            for (var h = 0; h <= 360; h += 60)
              HSVColor.fromAHSV(1, h % 360, 1, _brightness).toColor(),
          ],
          position: _hue / 360,
          thumbColor: pureHue,
          onChanged: (t) => _set(hue: t * 360),
        ),
        const SizedBox(height: Tokens.spaceMd),
        Text('Intensity', style: Tokens.secondary),
        const SizedBox(height: 6),
        _SpectrumTrack(
          key: const ValueKey('accent-intensity'),
          colors: [
            HSVColor.fromAHSV(1, _hue, 0, _brightness).toColor(),
            pureHue,
          ],
          position: _saturation,
          thumbColor: current,
          onChanged: (t) => _set(saturation: t),
        ),
      ],
    );
  }
}

/// A gradient bar with a thumb that can be tapped or dragged along it.
///
/// Reports a position from 0 to 1. Only horizontal drags are claimed, so a
/// vertical swipe that starts on the bar still scrolls the settings list.
class _SpectrumTrack extends StatelessWidget {
  const _SpectrumTrack({
    super.key,
    required this.colors,
    required this.position,
    required this.thumbColor,
    required this.onChanged,
  });

  final List<Color> colors;
  final double position;
  final Color thumbColor;
  final ValueChanged<double> onChanged;

  static const double _height = 28;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        // Inset by half the bar's height so the thumb stays inside the rounded
        // ends at both extremes.
        const inset = _height / 2;
        final span = (width - _height).clamp(1.0, double.infinity);

        void report(double dx) =>
            onChanged(((dx - inset) / span).clamp(0.0, 1.0));

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => report(d.localPosition.dx),
          onHorizontalDragStart: (d) => report(d.localPosition.dx),
          onHorizontalDragUpdate: (d) => report(d.localPosition.dx),
          child: SizedBox(
            height: _height,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: Tokens.hairline),
                      gradient: LinearGradient(colors: colors),
                    ),
                  ),
                ),
                Positioned(
                  left: position.clamp(0.0, 1.0) * span,
                  top: 0,
                  child: Container(
                    width: _height,
                    height: _height,
                    decoration: BoxDecoration(
                      color: thumbColor,
                      shape: BoxShape.circle,
                      border: Border.all(color: Tokens.inkPrimary, width: 3),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Explains the one permission the widget pane needs, and only when the tile
/// that needs it is actually switched on.
///
/// Notification access is a heavy-sounding permission, so it says plainly what
/// is read and what is not: the media session, never the notifications
/// themselves. The listener service the app declares exists solely because
/// that is what Android grants the media-session permission against.
class _MediaPermissionNotice extends ConsumerStatefulWidget {
  const _MediaPermissionNotice();

  @override
  ConsumerState<_MediaPermissionNotice> createState() =>
      _MediaPermissionNoticeState();
}

class _MediaPermissionNoticeState extends ConsumerState<_MediaPermissionNotice>
    with WidgetsBindingObserver {
  bool? _granted;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Granting means a trip to system settings and back, so returning is
    // exactly when the answer changes.
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    final granted = await NowPlayingService.hasPermission();
    if (mounted) setState(() => _granted = granted);
  }

  @override
  Widget build(BuildContext context) {
    if (_granted != false) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(top: Tokens.spaceMd),
      child: GestureDetector(
        onTap: NowPlayingService.requestPermission,
        behavior: HitTestBehavior.opaque,
        child: Container(
          padding: const EdgeInsets.all(Tokens.spaceMd),
          decoration: BoxDecoration(
            color: Tokens.accentWarm.withValues(alpha: 0.10),
            borderRadius: Tokens.tileRadius,
            border: Border.all(
              color: Tokens.accentWarm.withValues(alpha: 0.35),
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.open_in_new_rounded,
                size: 16,
                color: Tokens.accentWarm,
              ),
              const SizedBox(width: Tokens.spaceSm),
              Expanded(
                child: Text(
                  'Now Playing needs notification access — that is the '
                  'permission Android puts the media session behind. It reads '
                  'the track and cover art only, never your notifications. '
                  'Tap to grant it.',
                  style: Tokens.secondary.copyWith(
                    fontSize: 12,
                    color: Tokens.inkPrimary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
