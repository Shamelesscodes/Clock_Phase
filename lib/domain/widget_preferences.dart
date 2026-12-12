import 'package:flutter/foundation.dart';

typedef WeatherPlace = ({String name, double latitude, double longitude});
typedef DailyTask = ({String title, int minute, String? completedOn});

String taskDay(DateTime date) => '${date.year}-${date.month}-${date.day}';

@immutable
class WidgetPreferences {
  const WidgetPreferences({
    this.place,
    this.fahrenheit = false,
    this.zones = const [],
    this.tasks = const [],
    this.paneFirst = false,
  });

  final WeatherPlace? place;
  final bool fahrenheit;
  final List<String> zones;
  final List<DailyTask> tasks;
  final bool paneFirst;

  WidgetPreferences copyWith({
    WeatherPlace? place,
    bool clearPlace = false,
    bool? fahrenheit,
    List<String>? zones,
    List<DailyTask>? tasks,
    bool? paneFirst,
  }) => WidgetPreferences(
    place: clearPlace ? null : place ?? this.place,
    fahrenheit: fahrenheit ?? this.fahrenheit,
    zones: zones ?? this.zones,
    tasks: tasks ?? this.tasks,
    paneFirst: paneFirst ?? this.paneFirst,
  );

  factory WidgetPreferences.fromJson(Map<String, dynamic> json) {
    final data = json['place'];
    WeatherPlace? place;
    if (data case {
      'name': final String name,
      'lat': final num lat,
      'lon': final num lon,
    } when lat.abs() <= 90 && lon.abs() <= 180) {
      place = (name: name, latitude: lat.toDouble(), longitude: lon.toDouble());
    }
    final zones = json['zones'];
    final tasks = json['tasks'];
    return WidgetPreferences(
      place: place,
      fahrenheit: json['fahrenheit'] == true,
      zones: zones is List
          ? zones.whereType<String>().take(6).toList()
          : const [],
      tasks: tasks is List
          ? [
              for (final task in tasks.take(20))
                if (task case {
                  'title': final String title,
                  'minute': final int minute,
                } when title.isNotEmpty && minute >= 0 && minute < 1440)
                  (
                    title: title,
                    minute: minute,
                    completedOn: task['completedOn'] is String
                        ? task['completedOn'] as String
                        : null,
                  ),
            ]
          : const [],
      paneFirst: json['paneFirst'] == true,
    );
  }

  Map<String, Object?> toJson() => {
    if (place case final place?)
      'place': {
        'name': place.name,
        'lat': place.latitude,
        'lon': place.longitude,
      },
    'fahrenheit': fahrenheit,
    'zones': zones,
    'tasks': [
      for (final task in tasks)
        {
          'title': task.title,
          'minute': task.minute,
          'completedOn': task.completedOn,
        },
    ],
    'paneFirst': paneFirst,
  };

  @override
  bool operator ==(Object other) =>
      other is WidgetPreferences &&
      place == other.place &&
      fahrenheit == other.fahrenheit &&
      listEquals(zones, other.zones) &&
      listEquals(tasks, other.tasks) &&
      paneFirst == other.paneFirst;

  @override
  int get hashCode => Object.hash(
    place,
    fahrenheit,
    Object.hashAll(zones),
    Object.hashAll(tasks),
    paneFirst,
  );
}
