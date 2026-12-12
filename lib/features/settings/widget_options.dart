import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/tokens.dart';
import '../../data/widget_sources.dart';
import '../../domain/app_settings.dart';
import '../../domain/widget_preferences.dart';
import '../standby/checklist_tiles.dart';

class WidgetOptions extends StatelessWidget {
  const WidgetOptions({
    super.key,
    required this.settings,
    required this.update,
  });

  final AppSettings settings;
  final void Function(AppSettings Function(AppSettings)) update;

  void _change(WidgetPreferences Function(WidgetPreferences) transform) =>
      update(
        (current) => current.copyWith(
          widgetPreferences: transform(current.widgetPreferences),
        ),
      );

  Future<void> _selectCity(BuildContext context) async {
    final city = await showDialog<WeatherPlace>(
      context: context,
      builder: (context) => const _CityDialog(),
    );
    if (city != null && context.mounted) {
      _change((prefs) => prefs.copyWith(place: city));
    }
  }

  Future<void> _addZone(BuildContext context) async {
    final zone = await showDialog<String>(
      context: context,
      builder: (context) =>
          _ZoneDialog(selected: settings.widgetPreferences.zones),
    );
    if (zone != null && context.mounted) {
      _change(
        (prefs) => prefs.zones.contains(zone) || prefs.zones.length >= 6
            ? prefs
            : prefs.copyWith(zones: [...prefs.zones, zone]),
      );
    }
  }

  Future<void> _calendarPermission(BuildContext context) async {
    String message;
    try {
      message = await AndroidWidgetSource.requestCalendar()
          ? 'Calendar access enabled.'
          : 'Calendar access is off. You can enable it in Android app permissions.';
    } on MissingPluginException {
      message = 'Calendar access is available on Android.';
    } on PlatformException {
      message = 'Calendar access is unavailable.';
    }
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _editTask(BuildContext context, {int? index}) async {
    final original = index == null
        ? null
        : settings.widgetPreferences.tasks[index];
    final task = await showDialog<DailyTask>(
      context: context,
      builder: (context) => _TaskDialog(task: original),
    );
    if (task == null || !context.mounted) return;
    _change((prefs) {
      final next = [...prefs.tasks];
      if (index == null) {
        if (next.length >= 20) return prefs;
        next.add(task);
      } else {
        if (index >= next.length || next[index] != original) return prefs;
        next[index] = task;
      }
      return prefs.copyWith(tasks: next);
    });
  }

  @override
  Widget build(BuildContext context) {
    final prefs = settings.widgetPreferences;
    final widgets = settings.widgets;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widgets.isNotEmpty)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Put widgets before the clock'),
            subtitle: const Text('Left in landscape, top in portrait.'),
            value: prefs.paneFirst,
            onChanged: (value) => _change((p) => p.copyWith(paneFirst: value)),
          ),
        if (widgets.any((widget) => widget.usesWeather)) ...[
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Weather city'),
            subtitle: Text(prefs.place?.name ?? 'Choose a city'),
            onTap: () => _selectCity(context),
            trailing: prefs.place == null
                ? const Icon(Icons.search)
                : IconButton(
                    tooltip: 'Remove weather city',
                    onPressed: () =>
                        _change((p) => p.copyWith(clearPlace: true)),
                    icon: const Icon(Icons.clear),
                  ),
          ),
          Text(
            'City searches and weather data use Open-Meteo.',
            style: Tokens.secondary,
          ),
          if (widgets.contains(AmbientWidget.weather) ||
              widgets.contains(AmbientWidget.forecast))
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Show temperatures in °F'),
              value: prefs.fahrenheit,
              onChanged: (value) =>
                  _change((p) => p.copyWith(fahrenheit: value)),
            ),
        ],
        if (widgets.contains(AmbientWidget.events))
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Allow calendar access'),
            subtitle: const Text(
              'Show upcoming events from visible Android calendars.',
            ),
            trailing: const Icon(Icons.calendar_month_outlined),
            onTap: () => _calendarPermission(context),
          ),
        if (widgets.contains(AmbientWidget.worldClock)) ...[
          for (final zone in prefs.zones)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(worldCity(zone)),
              subtitle: Text(zone),
              trailing: IconButton(
                tooltip: 'Remove ${worldCity(zone)}',
                onPressed: () => _change(
                  (p) => p.copyWith(zones: [...p.zones]..remove(zone)),
                ),
                icon: const Icon(Icons.clear),
              ),
            ),
          if (prefs.zones.length < 6)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Add time zone'),
              trailing: const Icon(Icons.add),
              onTap: () => _addZone(context),
            ),
        ],
        if (widgets.contains(AmbientWidget.tasks)) ...[
          for (var index = 0; index < prefs.tasks.length; index++)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(prefs.tasks[index].title),
              subtitle: Text(
                'Daily at ${widgetTime(DateTime(2000, 1, 1, 0, prefs.tasks[index].minute), settings.is24Hour)}',
              ),
              onTap: () => _editTask(context, index: index),
              trailing: IconButton(
                tooltip: 'Remove ${prefs.tasks[index].title}',
                onPressed: () => _change(
                  (p) => p.copyWith(tasks: [...p.tasks]..removeAt(index)),
                ),
                icon: const Icon(Icons.delete_outline),
              ),
            ),
          if (prefs.tasks.length < 20)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Add daily reminder'),
              subtitle: const Text(
                'Due reminders appear in the Daily Tasks tile.',
              ),
              trailing: const Icon(Icons.add),
              onTap: () => _editTask(context),
            ),
        ],
      ],
    );
  }
}

class _CityDialog extends StatefulWidget {
  const _CityDialog();

  @override
  State<_CityDialog> createState() => _CityDialogState();
}

class _CityDialogState extends State<_CityDialog> {
  String _query = '';
  String? _status;
  List<WeatherPlace> _results = [];
  bool _loading = false;

  Future<void> _search() async {
    final query = _query.trim();
    if (query.length < 2 || _loading) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _loading = true;
      _status = null;
      _results = [];
    });
    try {
      final results = await WeatherSource.search(query);
      if (!mounted) return;
      setState(() {
        _results = results;
        _status = results.isEmpty ? 'No matching cities.' : null;
      });
    } on Object {
      if (mounted) {
        setState(
          () => _status = 'City search is unavailable. Try again when online.',
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Choose weather city'),
    scrollable: true,
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          autofocus: true,
          enabled: !_loading,
          maxLength: 100,
          textInputAction: TextInputAction.search,
          decoration: const InputDecoration(labelText: 'City or postal code'),
          onChanged: (value) => setState(() => _query = value),
          onSubmitted: (_) => _search(),
        ),
        if (_loading) const LinearProgressIndicator(),
        if (_status case final status?) Text(status),
        for (final place in _results)
          ListTile(
            title: Text(place.name),
            onTap: () => Navigator.pop(context, place),
          ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      TextButton(
        onPressed: _query.trim().length >= 2 && !_loading ? _search : null,
        child: const Text('Search'),
      ),
    ],
  );
}

class _ZoneDialog extends StatefulWidget {
  const _ZoneDialog({required this.selected});
  final List<String> selected;

  @override
  State<_ZoneDialog> createState() => _ZoneDialogState();
}

class _ZoneDialogState extends State<_ZoneDialog> {
  late final _zones = AndroidWidgetSource.zones();
  String _query = '';

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Add time zone'),
    content: SizedBox(
      width: 420,
      height: 280,
      child: Column(
        children: [
          TextField(
            decoration: const InputDecoration(
              labelText: 'Search city or region',
            ),
            onChanged: (value) =>
                setState(() => _query = value.trim().toLowerCase()),
          ),
          Expanded(
            child: FutureBuilder(
              future: _zones,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return const Center(
                    child: Text('Time zones are unavailable.'),
                  );
                }
                if (!snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final zones = snapshot.requireData
                    .where(
                      (zone) =>
                          !widget.selected.contains(zone) &&
                          zone
                              .replaceAll('_', ' ')
                              .toLowerCase()
                              .contains(_query),
                    )
                    .toList();
                if (zones.isEmpty) {
                  return const Center(child: Text('No matching time zones.'));
                }
                return ListView.builder(
                  itemCount: zones.length,
                  itemBuilder: (context, index) {
                    final zone = zones[index];
                    return ListTile(
                      title: Text(worldCity(zone)),
                      subtitle: Text(zone),
                      onTap: () => Navigator.pop(context, zone),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
    ],
  );
}

class _TaskDialog extends StatefulWidget {
  const _TaskDialog({this.task});
  final DailyTask? task;

  @override
  State<_TaskDialog> createState() => _TaskDialogState();
}

class _TaskDialogState extends State<_TaskDialog> {
  late String _title = widget.task?.title ?? '';
  late TimeOfDay _due = widget.task == null
      ? TimeOfDay.now()
      : TimeOfDay(
          hour: widget.task!.minute ~/ 60,
          minute: widget.task!.minute % 60,
        );

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      widget.task == null ? 'Add daily reminder' : 'Edit daily reminder',
    ),
    scrollable: true,
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextFormField(
          initialValue: _title,
          maxLength: 80,
          decoration: const InputDecoration(labelText: 'Task name'),
          onChanged: (value) => setState(() => _title = value),
        ),
        ListTile(
          title: const Text('Due every day'),
          trailing: Text(_due.format(context)),
          onTap: () async {
            final time = await showTimePicker(
              context: context,
              initialTime: _due,
            );
            if (mounted && time != null) setState(() => _due = time);
          },
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      TextButton(
        onPressed: _title.trim().isEmpty
            ? null
            : () => Navigator.pop<DailyTask>(context, (
                title: _title.trim(),
                minute: _due.hour * 60 + _due.minute,
                completedOn: widget.task?.completedOn,
              )),
        child: const Text('Save'),
      ),
    ],
  );
}
