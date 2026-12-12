import 'package:flutter/material.dart';

/// An alarm living on its own (`public.alarm_clocks`), like in any clock app.
///
/// It may point to a routine ([routineTemplateId]) without depending on it:
/// alarms that follow a routine's schedule are `RoutineAlarm`s instead.
class AlarmClock {
  static const typeAlarm = 'native_aggressive';
  static const typeNotification = 'push';

  final String id;
  final String userId;
  final String? routineTemplateId;
  final String label;
  final TimeOfDay time;

  /// ISO weekdays (1 = Monday .. 7 = Sunday). Empty = rings once on [ringOn].
  final Set<int> days;
  final DateTime? ringOn;
  final String alarmType;
  final bool isEnabled;

  const AlarmClock({
    required this.id,
    required this.userId,
    this.routineTemplateId,
    this.label = '',
    required this.time,
    this.days = const {},
    this.ringOn,
    this.alarmType = typeAlarm,
    this.isEnabled = true,
  });

  bool get isFullAlarm => alarmType == typeAlarm;
  bool get isOneShot => days.isEmpty;

  /// Instant of a one-shot alarm.
  DateTime? get onceAt => ringOn == null
      ? null
      : DateTime(ringOn!.year, ringOn!.month, ringOn!.day, time.hour, time.minute);

  /// A one-shot alarm switches itself off once its instant has passed.
  bool isActiveAt(DateTime now) =>
      isEnabled && (!isOneShot || (onceAt?.isAfter(now) ?? false));

  /// First day on which [time] is still ahead of [now].
  static DateTime nextDayFor(TimeOfDay time, DateTime now) {
    final today = DateTime(now.year, now.month, now.day, time.hour, time.minute);
    return DateTime(now.year, now.month, now.day + (today.isAfter(now) ? 0 : 1));
  }

  bool ringsOnDate(DateTime date) {
    if (!isOneShot) return days.contains(date.weekday);
    final day = ringOn;
    return day != null &&
        day.year == date.year &&
        day.month == date.month &&
        day.day == date.day;
  }

  AlarmClock copyWith({
    bool? isEnabled,
    DateTime? ringOn,
  }) {
    return AlarmClock(
      id: id,
      userId: userId,
      routineTemplateId: routineTemplateId,
      label: label,
      time: time,
      days: days,
      ringOn: ringOn ?? this.ringOn,
      alarmType: alarmType,
      isEnabled: isEnabled ?? this.isEnabled,
    );
  }

  factory AlarmClock.fromMap(Map<String, dynamic> map) {
    final parts = (map['alarm_time'] as String).split(':');
    return AlarmClock(
      id: map['id'] as String,
      userId: map['user_id'] as String,
      routineTemplateId: map['routine_template_id'] as String?,
      label: map['label'] as String? ?? '',
      time: TimeOfDay(hour: int.parse(parts[0]), minute: int.parse(parts[1])),
      days: {
        for (final d in (map['days_of_week'] as List? ?? const [])) (d as num).toInt(),
      },
      ringOn: map['ring_on'] != null ? DateTime.parse(map['ring_on'] as String) : null,
      alarmType: map['alarm_type'] as String? ?? typeAlarm,
      isEnabled: map['is_enabled'] as bool? ?? true,
    );
  }

  Map<String, dynamic> toMap() {
    String two(int n) => n.toString().padLeft(2, '0');
    final day = ringOn;
    return {
      if (id.isNotEmpty) 'id': id,
      'user_id': userId,
      'routine_template_id': routineTemplateId,
      'label': label,
      'alarm_time': '${two(time.hour)}:${two(time.minute)}:00',
      'days_of_week': days.toList()..sort(),
      'ring_on': isOneShot && day != null
          ? '${day.year}-${two(day.month)}-${two(day.day)}'
          : null,
      'alarm_type': alarmType,
      'is_enabled': isEnabled,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };
  }
}
