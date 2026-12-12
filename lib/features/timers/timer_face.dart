import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../app/providers.dart';
import '../../domain/clock_element.dart';
import '../../domain/clock_face.dart';
import '../../render/face_painter.dart';
import '../../render/face_view.dart';

/// Two-field digital faces use minutes and seconds for sub-hour sessions.
/// Analog hands and faces with seconds keep their native time units.
ClockSnapshot sessionSnapshot(
  ClockFace face,
  DateTime date,
  Duration? duration, {
  int? batteryPercent,
  bool charging = false,
}) {
  if (duration == null) {
    return ClockSnapshot(
      now: date,
      fixedTime: true,
      batteryPercent: batteryPercent,
      isCharging: charging,
    );
  }
  final seconds = duration.inSeconds.clamp(0, 0x7fffffffffffffff);
  final compact =
      seconds < 3600 &&
      !face.needsSecondTicks &&
      !face.elements.any((e) => e.visible && e is AnalogHandsElement);
  final leading = compact ? seconds ~/ 60 : seconds ~/ 3600;
  return ClockSnapshot(
    now: DateTime.utc(
      date.year,
      date.month,
      date.day,
      leading % 24,
      compact ? seconds % 60 : seconds ~/ 60 % 60,
      compact ? 0 : seconds % 60,
    ),
    durationHour: leading,
    fixedTime: true,
    batteryPercent: batteryPercent,
    isCharging: charging,
  );
}

class TimerFace extends ConsumerWidget {
  const TimerFace({super.key, required this.reference, required this.duration});
  final DateTime reference;
  final Duration? duration;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(faceLibraryProvider);
    final settings = ref.watch(settingsProvider);
    final faces = library.valueOrNull;
    if (faces == null || faces.isEmpty) {
      if (library.isLoading) return const LinearProgressIndicator();
      return TextButton(
        onPressed: () => ref.invalidate(faceLibraryProvider),
        child: const Text('Reload clock faces'),
      );
    }
    final chosen = settings.standby.data['timerFaceId'];
    final override = faces.where((f) => f.id == chosen).firstOrNull;
    final active =
        faces.where((f) => f.id == settings.activeFaceId).firstOrNull ??
        faces.first;
    final face = override ?? active;
    final battery = ref.watch(batteryProvider);
    final snapshot = sessionSnapshot(
      face,
      reference,
      duration,
      batteryPercent: battery.percent,
      charging: battery.isCharging,
    );
    final seconds = (duration?.inSeconds ?? 0).clamp(0, 0x7fffffffffffffff);
    final exact = '${seconds ~/ 3600}h ${seconds ~/ 60 % 60}m ${seconds % 60}s';
    final description = duration == null
        ? TimeOfDay.fromDateTime(reference).format(context)
        : exact;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AspectRatio(
          aspectRatio: 1.8,
          child: Semantics(
            label: '${face.name}, $description',
            excludeSemantics: true,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: FaceView(
                key: ValueKey(face.id),
                face: face,
                snapshot: snapshot,
                options: FaceRenderOptions(
                  is24Hour: duration != null || settings.is24Hour,
                  effects: settings.effectsLevel,
                  inkOverride: settings.faceInkColor,
                ),
              ),
            ),
          ),
        ),
        if (duration != null) Text(exact, textAlign: TextAlign.end),
        DropdownButtonFormField<String>(
          key: ValueKey(override?.id),
          initialValue: override?.id ?? '',
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Clock face'),
          items: [
            DropdownMenuItem(
              value: '',
              child: Text(
                'Active face · ${active.name}',
                overflow: TextOverflow.ellipsis,
              ),
            ),
            for (final f in faces)
              DropdownMenuItem(
                value: f.id,
                child: Text(f.name, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (id) => ref
              .read(settingsProvider.notifier)
              .update(
                (s) =>
                    s.copyWith(standby: s.standby.change({'timerFaceId': id})),
              ),
        ),
      ],
    );
  }
}
