import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/providers.dart';
import '../../core/theme/tokens.dart';
import '../../data/widget_sources.dart';
import '../../domain/app_settings.dart';
import '../../domain/widget_preferences.dart';
import '../../render/face_painter.dart';

String worldCity(String zone) => zone.split('/').last.replaceAll('_', ' ');

String widgetTime(DateTime time, bool is24Hour) =>
    (is24Hour ? DateFormat.Hm() : DateFormat.jm()).format(time);

String _condition(int? code) => switch (code) {
  0 => 'Clear',
  1 => 'Mostly clear',
  2 => 'Partly cloudy',
  3 => 'Overcast',
  45 || 48 => 'Fog',
  51 || 53 || 55 => 'Drizzle',
  56 || 57 => 'Freezing drizzle',
  61 || 63 || 65 => 'Rain',
  66 || 67 => 'Freezing rain',
  71 || 73 || 75 || 77 => 'Snow',
  80 || 81 || 82 => 'Rain showers',
  85 || 86 => 'Snow showers',
  95 || 96 || 99 => 'Thunderstorms',
  _ => 'Conditions unavailable',
};

int _minuteKey(DateTime now) => now.millisecondsSinceEpoch ~/ 60000;

class ChecklistTile extends ConsumerWidget {
  const ChecklistTile({
    super.key,
    required this.kind,
    required this.now,
    required this.options,
    required this.settings,
    required this.tint,
  });

  final AmbientWidget kind;
  final DateTime now;
  final FaceRenderOptions options;
  final AppSettings settings;
  final Color tint;

  Widget _panel({
    String? hero,
    String? footer,
    bool quote = false,
    List<({String label, String value, VoidCallback? tap})> rows = const [],
  }) => LayoutBuilder(
    builder: (context, constraints) {
      final unit = math
          .min(constraints.maxWidth, constraints.maxHeight * 1.3)
          .clamp(28.0, 580.0);
      final ink = options.transform(Tokens.inkPrimary);
      final secondary = options.transform(Tokens.inkSecondary);
      final size = (unit * 0.065).clamp(11.0, 25.0);
      return Center(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: SizedBox(
            width: math.min(constraints.maxWidth, 620),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  kind.title.toUpperCase(),
                  style: Tokens.mono.copyWith(
                    color: tint,
                    fontSize: size * 0.75,
                  ),
                ),
                SizedBox(height: size * 0.55),
                if (hero != null)
                  Text(
                    hero,
                    maxLines: quote ? 4 : 1,
                    overflow: TextOverflow.ellipsis,
                    style: (quote ? Tokens.display : Tokens.mono).copyWith(
                      color: ink,
                      fontSize: size * (quote ? 1.75 : 2.8),
                    ),
                  ),
                for (final row in rows)
                  InkWell(
                    onTap: row.tap,
                    child: Padding(
                      padding: EdgeInsets.symmetric(vertical: size * 0.20),
                      child: Row(
                        children: [
                          if (row.tap != null) ...[
                            Icon(
                              row.value == 'Done'
                                  ? Icons.check_circle_outline
                                  : Icons.radio_button_unchecked,
                              color: tint,
                              size: size,
                            ),
                            SizedBox(width: size * 0.45),
                          ],
                          Expanded(
                            child: Text(
                              row.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Tokens.body.copyWith(
                                color: ink,
                                fontSize: size,
                              ),
                            ),
                          ),
                          if (row.value.isNotEmpty) ...[
                            SizedBox(width: size * 0.6),
                            Flexible(
                              child: Text(
                                row.value,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Tokens.mono.copyWith(
                                  color: tint,
                                  fontSize: size * 0.8,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                if (footer != null)
                  Padding(
                    padding: EdgeInsets.only(top: size * 0.35),
                    child: Text(
                      footer,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: Tokens.secondary.copyWith(
                        color: secondary,
                        fontSize: size * 0.82,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    },
  );

  String _temp(double? celsius) {
    if (celsius == null) return '—';
    final fahrenheit = settings.widgetPreferences.fahrenheit;
    final degrees = fahrenheit ? celsius * 9 / 5 + 32 : celsius;
    return '${degrees.round()}°${fahrenheit ? 'F' : 'C'}';
  }

  Widget _weather() {
    final place = settings.widgetPreferences.place;
    if (place == null) {
      return _panel(footer: 'Choose a city in Widget settings.');
    }
    return _LoadedTile<WeatherReport?>(
      key: ValueKey(place),
      requestKey: _minuteKey(now) ~/ 5,
      load: () => WeatherSource.report(place),
      builder: (_, snapshot) {
        final report = snapshot.data;
        if (report == null) {
          return _panel(
            footer: snapshot.connectionState == ConnectionState.waiting
                ? 'Loading weather for ${place.name}…'
                : 'Weather is unavailable for ${place.name}.',
          );
        }
        final stale =
            now.difference(report.updatedAt) >= WeatherSource.refreshInterval;
        final cityDate = now.toUtc().add(report.cityOffset);
        final dateKey = DateFormat('yyyy-MM-dd').format(cityDate);
        final days = report.days.where(
          (day) => day.date.compareTo(dateKey) >= 0,
        );
        final city = place.name.split(',').first;
        final credit = '$city · Open-Meteo${stale ? ' · Saved data' : ''}';
        if (kind == AmbientWidget.weather) {
          return _panel(
            hero: _temp(report.temperature),
            footer: '${_condition(report.code)}\n$credit',
          );
        }
        if (kind == AmbientWidget.forecast) {
          return _panel(
            rows: [
              for (final day in days.take(4))
                (
                  label:
                      '${DateFormat.E().format(DateTime.parse(day.date))} · ${_condition(day.code)}',
                  value: '${_temp(day.high)} / ${_temp(day.low)}',
                  tap: null,
                ),
            ],
            footer: days.isEmpty ? 'Forecast unavailable · $credit' : credit,
          );
        }
        final today = days.firstOrNull;
        String sunTime(String? value) {
          final time = value == null ? null : DateTime.tryParse('${value}Z');
          return time == null ? '—' : widgetTime(time, settings.is24Hour);
        }

        final hasToday = today?.date == dateKey;
        return _panel(
          rows: [
            (
              label: 'Sunrise',
              value: sunTime(hasToday ? today?.sunrise : null),
              tap: null,
            ),
            (
              label: 'Sunset',
              value: sunTime(hasToday ? today?.sunset : null),
              tap: null,
            ),
          ],
          footer: credit,
        );
      },
    );
  }

  Widget _events() => _LoadedTile<List<CalendarEvent>?>(
    requestKey: _minuteKey(now),
    load: () => AndroidWidgetSource.events(now),
    builder: (_, snapshot) {
      final events = snapshot.data;
      if (events == null) {
        return _panel(
          footer: switch (snapshot.connectionState) {
            ConnectionState.waiting => 'Loading calendar…',
            _ when snapshot.hasError => 'Calendar is unavailable.',
            _ =>
              'Unlock your device and allow calendar access in Widget settings.',
          },
        );
      }
      return _panel(
        rows: [
          for (final event in events.take(4))
            (
              label: event.title,
              value: event.allDay
                  ? '${DateFormat.E().format(event.start)} · All day'
                  : '${DateFormat.E().format(event.start)} ${widgetTime(event.start, settings.is24Hour)}',
              tap: null,
            ),
        ],
        footer: events.isEmpty ? 'No events in the next seven days.' : null,
      );
    },
  );

  Widget _world() {
    final zones = settings.widgetPreferences.zones;
    if (zones.isEmpty) {
      return _panel(footer: 'Add time zones in Widget settings.');
    }
    return _LoadedTile<List<int>>(
      key: ValueKey(zones.join(',')),
      requestKey: _minuteKey(now),
      load: () => AndroidWidgetSource.offsets(zones, now),
      builder: (_, snapshot) {
        final offsets = snapshot.data;
        if (offsets == null || offsets.length != zones.length) {
          return _panel(
            footer: snapshot.hasError
                ? 'Time zones unavailable.'
                : 'Loading time zones…',
          );
        }
        return _panel(
          rows: [
            for (var i = 0; i < zones.length; i++)
              (
                label: worldCity(zones[i]),
                value: _worldTime(offsets[i]),
                tap: null,
              ),
          ],
        );
      },
    );
  }

  String _worldTime(int offset) {
    final there = now.toUtc().add(Duration(milliseconds: offset));
    final time = widgetTime(there, settings.is24Hour);
    return taskDay(there) == taskDay(now)
        ? time
        : '${DateFormat.E().format(there)} $time';
  }

  Widget _tasks(WidgetRef ref) {
    final tasks = settings.widgetPreferences.tasks;
    final today = taskDay(now);
    final currentMinute = now.hour * 60 + now.minute;
    final order = List.generate(tasks.length, (index) => index)
      ..sort((a, b) {
        final left = tasks[a];
        final right = tasks[b];
        final completed = (left.completedOn == today ? 1 : 0).compareTo(
          right.completedOn == today ? 1 : 0,
        );
        return completed == 0 ? left.minute.compareTo(right.minute) : completed;
      });
    final done = tasks.where((task) => task.completedOn == today).length;
    return _panel(
      rows: [
        for (final index in order.take(4))
          (
            label: tasks[index].title,
            value: tasks[index].completedOn == today
                ? 'Done'
                : tasks[index].minute <= currentMinute
                ? 'Due'
                : widgetTime(
                    DateTime(2000, 1, 1, 0, tasks[index].minute),
                    settings.is24Hour,
                  ),
            tap: () => ref.read(settingsProvider.notifier).update((current) {
              final prefs = current.widgetPreferences;
              if (index >= prefs.tasks.length ||
                  prefs.tasks[index] != tasks[index]) {
                return current;
              }
              final task = prefs.tasks[index];
              final next = [...prefs.tasks];
              next[index] = (
                title: task.title,
                minute: task.minute,
                completedOn: task.completedOn == today ? null : today,
              );
              return current.copyWith(
                widgetPreferences: prefs.copyWith(tasks: next),
              );
            }),
          ),
      ],
      footer: tasks.isEmpty
          ? 'Add a daily reminder in Widget settings.'
          : '$done of ${tasks.length} complete today',
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (kind.usesWeather) return _weather();
    return switch (kind) {
      AmbientWidget.events => _events(),
      AmbientWidget.worldClock => _world(),
      AmbientWidget.tasks => _tasks(ref),
      AmbientWidget.quote => _panel(
        hero:
            _dailyQuotes[DateTime.utc(
                  now.year,
                  now.month,
                  now.day,
                ).millisecondsSinceEpoch ~/
                Duration.millisecondsPerDay %
                _dailyQuotes.length],
        quote: true,
      ),
      _ => const SizedBox.shrink(),
    };
  }
}

class _LoadedTile<T> extends StatefulWidget {
  const _LoadedTile({
    super.key,
    required this.requestKey,
    required this.load,
    required this.builder,
  });

  final int requestKey;
  final Future<T> Function() load;
  final AsyncWidgetBuilder<T> builder;

  @override
  State<_LoadedTile<T>> createState() => _LoadedTileState<T>();
}

class _LoadedTileState<T> extends State<_LoadedTile<T>> {
  late Future<T> _future = widget.load();

  @override
  void didUpdateWidget(covariant _LoadedTile<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.requestKey != oldWidget.requestKey) _future = widget.load();
  }

  @override
  Widget build(BuildContext context) =>
      FutureBuilder(future: _future, builder: widget.builder);
}

const _dailyQuotes = [
  'Pick one small thing you can finish today.',
  'Make a little room for the work that matters to you.',
  'Give yourself a fresh start, even halfway through the day.',
  'If the next step feels too big, make it smaller.',
  'Leave yourself a clear place to start tomorrow.',
  'You can take your time and still make progress.',
  'Make a plan that fits the day you actually have.',
  'A short break can make the next hour easier.',
  'Try it once before deciding how hard it is.',
  'Let a first draft give you something to work with.',
  'Give the task in front of you your full attention.',
  'Take a moment to notice what you finished.',
  'Set aside a little time to practice what you want to learn.',
  'Keep the promise you made to yourself this morning.',
];
