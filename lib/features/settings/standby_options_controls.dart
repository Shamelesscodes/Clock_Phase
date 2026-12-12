import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../app/providers.dart';
import '../../core/dock_launcher.dart';

void _change(WidgetRef ref, Map<String, dynamic> values) => ref
    .read(settingsProvider.notifier)
    .update((s) => s.copyWith(standby: s.standby.change(values)));

class AlbumOptions extends ConsumerWidget {
  const AlbumOptions({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final options = ref.watch(settingsProvider).standby;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropdownButton<String>(
          value: options.album,
          isExpanded: true,
          items: [
            const DropdownMenuItem(value: '', child: Text('Photo library')),
            for (final name in options.albums.keys)
              DropdownMenuItem(
                value: name,
                child: Text(name, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (v) {
            if (v != null) _change(ref, {'album': v});
          },
        ),
        TextButton.icon(
          icon: const Icon(Icons.create_new_folder_outlined),
          label: const Text('New album'),
          onPressed: () async {
            var name = '';
            final result = await showDialog<String>(
              context: context,
              builder: (ctx) => StatefulBuilder(
                builder: (ctx, update) => AlertDialog(
                  title: const Text('New photo album'),
                  content: TextField(
                    autofocus: true,
                    maxLength: 60,
                    decoration: const InputDecoration(labelText: 'Album name'),
                    onChanged: (v) => update(() => name = v.trim()),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Cancel'),
                    ),
                    FilledButton(
                      onPressed:
                          name.isEmpty || options.albums.containsKey(name)
                          ? null
                          : () => Navigator.pop(ctx, name),
                      child: const Text('Create'),
                    ),
                  ],
                ),
              ),
            );
            if (result != null && context.mounted) {
              _change(ref, {
                'albums': {...options.albums, result: <String>[]},
                'album': result,
              });
            }
          },
        ),
        for (final option in [
          ('shuffle', 'Shuffle photos'),
          ('overlay', 'Clock over slideshow'),
        ])
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(option.$2),
            value: options.enabled(option.$1),
            onChanged: (v) => _change(ref, {option.$1: v}),
          ),
      ],
    );
  }
}

class AutomationOptions extends ConsumerStatefulWidget {
  const AutomationOptions({super.key});
  @override
  ConsumerState<AutomationOptions> createState() => _AutomationState();
}

class _AutomationState extends ConsumerState<AutomationOptions> {
  bool busy = false;
  Future<void> schedule(int minute) async {
    setState(() => busy = true);
    try {
      if (minute >= 0 && !await DockLauncher.canStartFromBackground()) {
        await DockLauncher.requestBackgroundStartPermission();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Allow display over other apps, then enable the schedule.',
              ),
            ),
          );
        }
        return;
      }
      final ok = await const MethodChannel(
        'org.openclock/alarms',
      ).invokeMethod<bool>('standbySchedule', minute);
      if (!mounted) return;
      if (ok == true) {
        _change(ref, {
          'dailyDock': minute >= 0,
          if (minute >= 0) 'dockTime': minute,
        });
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Allow exact alarms, then enable the schedule.'),
          ),
        );
      }
    } on Exception {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Standby scheduling is unavailable.')),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(settingsProvider), o = s.standby;
    Widget time(String title, String key, int fallback, {bool dock = false}) {
      final minute = o.minute(key, fallback);
      final t = TimeOfDay(hour: minute ~/ 60, minute: minute % 60);
      return ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(title),
        trailing: Text(t.format(context)),
        onTap: busy
            ? null
            : () async {
                final next = await showTimePicker(
                  context: context,
                  initialTime: t,
                );
                if (next == null || !context.mounted) return;
                final value = next.hour * 60 + next.minute;
                if (dock) {
                  await schedule(value);
                } else if (value !=
                    o.minute(
                      key == 'workStart' ? 'sleepStart' : 'workStart',
                      key == 'workStart' ? 1320 : 540,
                    )) {
                  _change(ref, {key: value});
                } else {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Choose different start times for work and sleep.',
                      ),
                    ),
                  );
                }
              },
      );
    }

    return Column(
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Daily Standby start'),
          subtitle: const Text(
            'Open Standby at a set time, including on battery.',
          ),
          value: o.enabled('dailyDock'),
          onChanged: busy
              ? null
              : (v) => schedule(v ? o.minute('dockTime', 1320) : -1),
        ),
        if (o.enabled('dailyDock'))
          time('Open every day at', 'dockTime', 1320, dock: true),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Adjust to room light'),
          subtitle: const Text(
            'Dim Standby in darker rooms when a light sensor is available.',
          ),
          value: o.enabled('sensor'),
          onChanged: (v) => _change(ref, {'sensor': v}),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Schedule work and sleep themes'),
          subtitle: const Text(
            'Switch Standby colors, brightness and effects at the selected times.',
          ),
          value: o.enabled('profiles'),
          onChanged: (v) => _change(ref, {'profiles': v}),
        ),
        if (o.enabled('profiles'))
          for (final key in ['work', 'sleep']) ...[
            time(
              key == 'work' ? 'Work starts' : 'Sleep starts',
              '${key}Start',
              key == 'work' ? 540 : 1320,
            ),
            TextButton.icon(
              icon: const Icon(Icons.bookmark_add_outlined),
              label: Text('Save current appearance as $key'),
              onPressed: () {
                _change(ref, {
                  key: {
                    'brightness': s.ambientBrightness,
                    'effects': s.effectsLevel.name,
                    'color':
                        s.faceInkColor ??
                        s.widgetColor ??
                        s.uiAccentColor ??
                        0xff83dfd5,
                  },
                });
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Saved $key appearance.')),
                );
              },
            ),
          ],
      ],
    );
  }
}
