import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../domain/widget_preferences.dart';

typedef ForecastDay = ({
  String date,
  int? code,
  double? high,
  double? low,
  String? sunrise,
  String? sunset,
});

class WeatherReport {
  WeatherReport.fromJson(Map<String, dynamic> json, this.updatedAt) {
    cityOffset = Duration(seconds: json['utc_offset_seconds'] as int? ?? 0);
    final current = json['current'] as Map<String, dynamic>;
    temperature = (current['temperature_2m'] as num?)?.toDouble();
    code = current['weather_code'] as int?;
    final daily = json['daily'] as Map<String, dynamic>;
    final dates = (daily['time'] as List).cast<String>();
    Object? field(String name, int index) {
      final values = daily[name];
      return values is List && index < values.length ? values[index] : null;
    }

    days = [
      for (var i = 0; i < dates.length; i++)
        (
          date: dates[i],
          code: field('weather_code', i) as int?,
          high: (field('temperature_2m_max', i) as num?)?.toDouble(),
          low: (field('temperature_2m_min', i) as num?)?.toDouble(),
          sunrise: field('sunrise', i) as String?,
          sunset: field('sunset', i) as String?,
        ),
    ];
  }

  final DateTime updatedAt;
  late final Duration cityOffset;
  late final double? temperature;
  late final int? code;
  late final List<ForecastDay> days;
}

class WeatherSource {
  static const refreshInterval = Duration(minutes: 30);
  static const _retryInterval = Duration(minutes: 5);
  static const _cacheKey = 'widget_weather_cache';
  static final _requests = <WeatherPlace, Future<WeatherReport?>>{};
  static ({WeatherPlace place, DateTime time})? _lastFailure;

  static Future<Map<String, dynamic>> _get(Uri uri) async {
    const timeout = Duration(seconds: 8);
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final request = await client.getUrl(uri).timeout(timeout);
      final response = await request.close().timeout(timeout);
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException('Weather service returned ${response.statusCode}');
      }
      return jsonDecode(
            await utf8.decoder.bind(response).join().timeout(timeout),
          )
          as Map<String, dynamic>;
    } finally {
      client.close(force: true);
    }
  }

  static Future<List<WeatherPlace>> search(String query) async {
    final json = await _get(
      Uri.https('geocoding-api.open-meteo.com', '/v1/search', {
        'name': query,
        'count': '10',
        'language': 'en',
      }),
    );
    final results = json['results'] as List? ?? const [];
    return [
      for (final result in results)
        if (result case {
          'name': final String name,
          'latitude': final num lat,
          'longitude': final num lon,
        })
          (
            name: {
              name,
              if (result['admin1'] case final String area) area,
              if (result['country'] case final String country) country,
            }.join(', '),
            latitude: lat.toDouble(),
            longitude: lon.toDouble(),
          ),
    ];
  }

  static Future<WeatherReport?> report(WeatherPlace place) =>
      _requests.putIfAbsent(place, () async {
        try {
          return await _report(place);
        } finally {
          _requests.remove(place);
        }
      });

  static Future<WeatherReport?> _report(WeatherPlace place) async {
    final prefs = await SharedPreferences.getInstance();
    final now = DateTime.now();
    WeatherReport? cached;
    final raw = prefs.getString(_cacheKey);
    if (raw != null) {
      try {
        final json = jsonDecode(raw) as Map<String, dynamic>;
        if (json['lat'] == place.latitude && json['lon'] == place.longitude) {
          cached = WeatherReport.fromJson(
            json['report'] as Map<String, dynamic>,
            DateTime.fromMillisecondsSinceEpoch(json['updated'] as int),
          );
        }
      } on Object {
        // A cache from a corrupt or older response can be replaced on refresh.
      }
    }
    if (cached != null && now.difference(cached.updatedAt) < refreshInterval) {
      return cached;
    }
    final failure = _lastFailure;
    if (failure != null &&
        failure.place == place &&
        now.difference(failure.time) < _retryInterval) {
      return cached;
    }
    try {
      final json = await _get(
        Uri.https('api.open-meteo.com', '/v1/forecast', {
          'latitude': '${place.latitude}',
          'longitude': '${place.longitude}',
          'current': 'temperature_2m,weather_code',
          'daily':
              'weather_code,temperature_2m_max,temperature_2m_min,sunrise,sunset',
          'forecast_days': '4',
          'timezone': 'auto',
        }),
      );
      final fresh = WeatherReport.fromJson(json, now);
      await prefs.setString(
        _cacheKey,
        jsonEncode({
          'lat': place.latitude,
          'lon': place.longitude,
          'updated': now.millisecondsSinceEpoch,
          'report': json,
        }),
      );
      return fresh;
    } on Object {
      _lastFailure = (place: place, time: now);
      return cached;
    }
  }
}

typedef CalendarEvent = ({
  String title,
  DateTime start,
  DateTime end,
  bool allDay,
});

class AndroidWidgetSource {
  static const _channel = MethodChannel('org.openclock/widgets');

  static Future<bool> requestCalendar() async =>
      await _channel.invokeMethod<bool>('requestCalendar') ?? false;

  /// Null means permission is missing or the device is locked.
  static Future<List<CalendarEvent>?> events(DateTime now) async {
    final rows = await _channel
        .invokeListMethod<Map<Object?, Object?>>('events', {
          'now': now.millisecondsSinceEpoch,
          'allDaySince': DateTime.utc(
            now.year,
            now.month,
            now.day,
          ).millisecondsSinceEpoch,
          'until': DateTime(
            now.year,
            now.month,
            now.day + 7,
          ).millisecondsSinceEpoch,
        });
    return rows
        ?.map(
          (row) => (
            title: row['title'] as String,
            start: DateTime.fromMillisecondsSinceEpoch(
              row['start'] as int,
              isUtc: row['allDay'] == true,
            ),
            end: DateTime.fromMillisecondsSinceEpoch(
              row['end'] as int,
              isUtc: row['allDay'] == true,
            ),
            allDay: row['allDay'] == true,
          ),
        )
        .toList();
  }

  static Future<List<String>> zones() async =>
      await _channel.invokeListMethod<String>('zones') ?? [];

  static Future<List<int>> offsets(List<String> zones, DateTime now) async =>
      await _channel.invokeListMethod<int>('offsets', {
        'zones': zones,
        'time': now.millisecondsSinceEpoch,
      }) ??
      [];
}
