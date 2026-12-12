import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'timer_face.dart';

typedef AlarmItem = Map<String, dynamic>;
const _bridge = MethodChannel('org.openclock/alarms');
const _modes = ['Alarms', 'Countdown', 'Stopwatch', 'Pomodoro', 'Sleep'];
const _colors = [
  Color(0xffffbf91),
  Color(0xff89ddda),
  Color(0xffb8b0ff),
  Color(0xffa6daa7),
  Color(0xffa9c9ff),
];

class TimersScreen extends StatefulWidget {
  const TimersScreen({super.key});
  @override
  State<TimersScreen> createState() => _TimersState();
}

class _TimersState extends State<TimersScreen> with WidgetsBindingObserver {
  int mode = 0;
  List<AlarmItem> items = [];
  Timer? ticker;
  int stopwatchBase = 0;
  int stopwatchStart = 0;
  int now = DateTime.now().millisecondsSinceEpoch;
  final durations = {'countdown': 300, 'pomodoro': 1500, 'sleep': 1800};
  bool busy = false;
  String? error;
  String get kind => _modes[mode].toLowerCase();
  AlarmItem? get timer => items.where((i) => i['id'] == kind).firstOrNull;
  bool get running => timer?['enabled'] == true && (timer?['at'] ?? 0) > now;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _reload();
    ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!TickerMode.of(context)) return;
      final time = DateTime.now().millisecondsSinceEpoch;
      if (mode == 0) {
        if (time ~/ 60000 != now ~/ 60000) _reload();
      } else if (running || (mode == 2 && stopwatchStart > 0)) {
        setState(() => now = time);
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _reload();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    ticker?.cancel();
    super.dispose();
  }

  Future<void> _reload() async {
    try {
      final rows = await _bridge.invokeListMethod<String>('list') ?? [];
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      setState(() {
        items = [for (final row in rows) jsonDecode(row) as AlarmItem];
        stopwatchStart = prefs.getInt('stopwatchStart') ?? 0;
        stopwatchBase = prefs.getInt('stopwatchBase') ?? 0;
        now = DateTime.now().millisecondsSinceEpoch;
        error = null;
      });
    } on Exception {
      if (mounted) setState(() => error = 'Alarm storage is unavailable.');
    }
  }

  Future<void> _act(Future<void> Function() action) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await action();
      await _reload();
    } on Exception catch (e) {
      if (mounted) {
        setState(
          () => error = e is PlatformException
              ? e.message ?? 'Could not save alarm.'
              : 'Could not save changes.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _save(AlarmItem item) async {
    if (item['enabled'] == true &&
        await _bridge.invokeMethod<bool>('ready') != true) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Allow alarm notifications and scheduling, then try again.',
            ),
          ),
        );
      }
      return;
    }
    await _bridge.invokeMethod('save', jsonEncode(item));
  }

  Future<void> _edit([AlarmItem? alarm]) async {
    final draft = await showDialog<AlarmItem>(
      context: context,
      builder: (context) => MediaQuery.fromView(
        view: View.of(context),
        child: _AlarmDialog(original: alarm),
      ),
    );
    if (draft != null && mounted) {
      await _act(() async {
        if (draft.containsKey('delete')) {
          await _bridge.invokeMethod<void>('remove', draft['delete']);
        } else {
          await _save(draft);
        }
      });
    }
  }

  Future<void> _startTimer({bool rest = false}) async {
    final seconds = rest ? 300 : durations[kind]!;
    await _save({
      'id': kind,
      'kind': kind,
      'label': kind == 'pomodoro'
          ? (rest ? 'Break finished' : 'Focus session finished')
          : '${_modes[mode]} timer finished',
      'at': DateTime.now().millisecondsSinceEpoch + seconds * 1000,
      'enabled': true,
      'seconds': seconds,
      'rest': rest,
      'ramp': false,
    });
  }

  Future<void> _watch(bool reset) async {
    final prefs = await SharedPreferences.getInstance();
    final time = DateTime.now().millisecondsSinceEpoch;
    final elapsed = reset
        ? 0
        : stopwatchBase + (stopwatchStart > 0 ? time - stopwatchStart : 0);
    await prefs.setInt('stopwatchBase', elapsed);
    await prefs.setInt(
      'stopwatchStart',
      !reset && stopwatchStart == 0 ? time : 0,
    );
  }

  Future<void> _chooseDuration() async {
    final key = kind;
    int? picked = durations[key];
    final seconds = await showDialog<int>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, change) => AlertDialog(
          title: const Text('Set duration'),
          content: TextFormField(
            autofocus: true,
            initialValue: '${durations[key]}',
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: const InputDecoration(
              labelText: 'Seconds',
              helperText: '1 second to 24 hours',
            ),
            onChanged: (v) => change(() => picked = int.tryParse(v)),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: picked != null && picked! >= 1 && picked! <= 86400
                  ? () => Navigator.pop(context, picked)
                  : null,
              child: const Text('Use duration'),
            ),
          ],
        ),
      ),
    );
    if (seconds != null && mounted) setState(() => durations[key] = seconds);
  }

  @override
  Widget build(BuildContext context) {
    final alarms = items.where((i) => i['kind'] == 'alarm').toList()
      ..sort((a, b) => (a['at'] as int).compareTo(b['at'] as int));
    final next = alarms.where((i) => i['enabled'] == true).firstOrNull;
    final watch = mode == 2;
    final ended = timer != null && !running;
    final remaining = running
        ? (timer!['at'] as int) - now + 999
        : ended
        ? 0
        : (durations[kind] ?? 0) * 1000;
    final duration = Duration(
      milliseconds: watch
          ? stopwatchBase + (stopwatchStart > 0 ? now - stopwatchStart : 0)
          : remaining,
    );
    final accent = _colors[mode];
    return MediaQuery.fromView(
      view: View.of(context),
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 96),
          children: [
            Text(
              'Alarms & timers',
              style: Theme.of(context).textTheme.headlineMedium,
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (var i = 0; i < _modes.length; i++)
                  ChoiceChip(
                    label: Text(_modes[i]),
                    selected: mode == i,
                    onSelected: busy ? null : (_) => setState(() => mode = i),
                  ),
              ],
            ),
            const SizedBox(height: 20),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  mode == 0
                      ? 'Next alarm'
                      : watch
                      ? (stopwatchStart > 0
                            ? 'Stopwatch running'
                            : 'Stopwatch stopped')
                      : mode == 3
                      ? (timer?['rest'] == true ? 'Break' : 'Focus session')
                      : _modes[mode],
                  style: TextStyle(color: accent, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 6),
                if (mode == 0 && next == null)
                  const Text('No alarm set')
                else
                  TimerFace(
                    reference: DateTime.fromMillisecondsSinceEpoch(
                      mode == 0 ? next!['at'] as int : now,
                    ),
                    duration: mode == 0 ? null : duration,
                  ),
                if (mode != 0 && !watch) ...[
                  const SizedBox(height: 8),
                  Text(
                    running
                        ? 'Running'
                        : ended
                        ? 'Finished'
                        : 'Ready',
                  ),
                  if (running)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: LinearProgressIndicator(
                        semanticsLabel: 'Time remaining',
                        color: accent,
                        value: (remaining / ((timer!['seconds'] as int) * 1000))
                            .clamp(0, 1),
                      ),
                    ),
                ],
                const SizedBox(height: 18),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      icon: Icon(
                        mode == 0
                            ? Icons.add
                            : watch && stopwatchStart > 0
                            ? Icons.pause
                            : running
                            ? Icons.stop
                            : Icons.play_arrow,
                      ),
                      label: Text(
                        mode == 0
                            ? 'Add alarm'
                            : watch
                            ? (stopwatchStart > 0 ? 'Pause' : 'Start')
                            : running
                            ? 'Cancel timer'
                            : mode == 3 && ended && timer?['rest'] != true
                            ? 'Start 5-minute break'
                            : 'Start ${_modes[mode].toLowerCase()}',
                      ),
                      onPressed: busy
                          ? null
                          : () {
                              if (mode == 0) {
                                _edit();
                              } else if (watch) {
                                _act(() => _watch(false));
                              } else if (running) {
                                _act(
                                  () => _bridge.invokeMethod<void>(
                                    'remove',
                                    kind,
                                  ),
                                );
                              } else {
                                _act(
                                  () => _startTimer(
                                    rest:
                                        mode == 3 &&
                                        ended &&
                                        timer?['rest'] != true,
                                  ),
                                );
                              }
                            },
                    ),
                    if (watch)
                      TextButton(
                        onPressed: busy ? null : () => _act(() => _watch(true)),
                        child: const Text('Reset'),
                      ),
                    if (!watch && mode != 0 && !running)
                      TextButton(
                        onPressed: _chooseDuration,
                        child: Text('Set duration · ${durations[kind]} s'),
                      ),
                  ],
                ),
              ],
            ),
            if (error != null)
              Padding(padding: const EdgeInsets.all(12), child: Text(error!)),
            if (mode == 4)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  'Pauses the active media player when the timer ends.',
                ),
              ),
            if (mode == 0) ...[
              const SizedBox(height: 22),
              Text(
                'Your alarms',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              for (final a in alarms)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  onTap: () => _edit(a),
                  title: Text(
                    '${TimeOfDay(hour: a['hour'], minute: a['minute']).format(context)} · ${a['label']}',
                  ),
                  subtitle: Text(_repeatLabel(a)),
                  trailing: Semantics(
                    label: 'Enable ${a['label']}',
                    child: Switch(
                      value: a['enabled'] == true,
                      onChanged: busy
                          ? null
                          : (v) => _act(() => _save({...a, 'enabled': v})),
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

const _week = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
String _repeatLabel(AlarmItem item) {
  final days = (item['days'] as List?)?.cast<int>() ?? [];
  return days.isEmpty
      ? 'Once'
      : [for (final day in days) _week[day - 1]].join(', ');
}

class _AlarmDialog extends StatefulWidget {
  const _AlarmDialog({this.original});
  final AlarmItem? original;
  @override
  State<_AlarmDialog> createState() => _AlarmDialogState();
}

class _AlarmDialogState extends State<_AlarmDialog> {
  late final a = widget.original ?? {};
  late TimeOfDay time = a.isEmpty
      ? TimeOfDay.now()
      : TimeOfDay(hour: a['hour'], minute: a['minute']);
  late String name = a['label'] ?? '';
  late final days = {...(a['days'] as List? ?? []).cast<int>()};
  late bool ramp = a['ramp'] ?? true, light = a['light'] ?? false;
  late String sound = a['sound'] ?? '',
      soundName = a['soundName'] ?? 'System alarm';
  bool picking = false;
  Future<void> pick() async {
    setState(() => picking = true);
    try {
      final file = (await FilePicker.platform.pickFiles(
        type: FileType.audio,
      ))?.files.single;
      if (file?.path == null) return;
      final dir = await getApplicationSupportDirectory();
      final source = File(file!.path!);
      final dest = await source.copy(
        '${dir.path}/alarm-${DateTime.now().microsecondsSinceEpoch}',
      );
      if (mounted) {
        setState(() {
          sound = dest.uri.toString();
          soundName = file.name;
        });
      }
    } on Exception {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not open audio file.')),
        );
      }
    } finally {
      if (mounted) setState(() => picking = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text(a.isEmpty ? 'New alarm' : 'Edit alarm'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        OutlinedButton.icon(
          icon: const Icon(Icons.schedule),
          label: Text(time.format(context)),
          onPressed: () async {
            final t = await showTimePicker(context: context, initialTime: time);
            if (t != null && mounted) setState(() => time = t);
          },
        ),
        TextFormField(
          initialValue: name,
          maxLength: 60,
          decoration: const InputDecoration(labelText: 'Alarm name'),
          onChanged: (v) => name = v,
        ),
        const Text('Repeat days'),
        Wrap(
          spacing: 4,
          children: [
            for (var i = 1; i <= 7; i++)
              FilterChip(
                label: Text(_week[i - 1]),
                selected: days.contains(i),
                onSelected: (v) => setState(() {
                  if (v) {
                    days.add(i);
                  } else {
                    days.remove(i);
                  }
                }),
              ),
          ],
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Alarm sound'),
          subtitle: Text(soundName),
          onTap: picking ? null : pick,
          trailing: sound.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Use system alarm sound',
                  icon: const Icon(Icons.restore),
                  onPressed: () => setState(() {
                    sound = '';
                    soundName = 'System alarm';
                  }),
                ),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Gradual volume'),
          subtitle: const Text('Fade in over 30 seconds'),
          value: ramp,
          onChanged: (v) => setState(() => ramp = v),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Wake-up light'),
          subtitle: const Text('Brighten the ringing screen over one minute'),
          value: light,
          onChanged: (v) => setState(() => light = v),
        ),
      ],
    ),
    actions: [
      if (a.isNotEmpty)
        TextButton(
          onPressed: () =>
              Navigator.pop(context, <String, dynamic>{'delete': a['id']}),
          child: const Text('Delete'),
        ),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: picking
            ? null
            : () => Navigator.pop(context, <String, dynamic>{
                'kind': 'alarm',
                'id':
                    a['id'] ?? 'alarm-${DateTime.now().microsecondsSinceEpoch}',
                'enabled': true,
                'hour': time.hour,
                'minute': time.minute,
                'label': name.trim().isEmpty ? 'Alarm' : name.trim(),
                'days': days.toList()..sort(),
                'sound': sound,
                'soundName': soundName,
                'light': light,
                'ramp': ramp,
              }),
        child: const Text('Save'),
      ),
    ],
  );
}
