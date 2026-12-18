import 'package:flutter/material.dart';
import 'package:solducci/core/context/context_bound.dart';

class RoutineTemplate with DirectContextBound {
  final String id;
  @override
  final String userId;
  @override
  final String? groupId;
  final String name;
  final String? description;
  final bool isActive;

  /// How long the routine lasts; places its "end" alarms.
  final int? durationMinutes;

  /// Task mirroring this routine in the "Routine" list: its sub-tasks are the
  /// practical steps.
  final String? taskId;
  final DateTime createdAt;
  final DateTime updatedAt;

  RoutineTemplate({
    required this.id,
    required this.userId,
    this.groupId,
    required this.name,
    this.description,
    this.isActive = true,
    this.durationMinutes,
    this.taskId,
    required this.createdAt,
    required this.updatedAt,
  });

  factory RoutineTemplate.fromMap(Map<String, dynamic> map) {
    return RoutineTemplate(
      id: map['id'] as String? ?? '',
      userId: map['user_id'] as String? ?? '',
      groupId: map['group_id'] as String?,
      name: map['name'] as String? ?? '',
      description: map['description'] as String?,
      isActive: map['is_active'] as bool? ?? true,
      durationMinutes: map['duration_minutes'] as int?,
      taskId: map['task_id'] as String?,
      createdAt: map['created_at'] != null ? DateTime.parse(map['created_at'] as String) : DateTime.now(),
      updatedAt: map['updated_at'] != null ? DateTime.parse(map['updated_at'] as String) : DateTime.now(),
    );
  }

  RoutineTemplate copyWith({
    String? id,
    String? userId,
    String? groupId,
    String? name,
    String? description,
    bool? isActive,
    int? durationMinutes,
    String? taskId,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return RoutineTemplate(
      id: id ?? this.id,
      userId: userId ?? this.userId,
      groupId: groupId ?? this.groupId,
      name: name ?? this.name,
      description: description ?? this.description,
      isActive: isActive ?? this.isActive,
      durationMinutes: durationMinutes ?? this.durationMinutes,
      taskId: taskId ?? this.taskId,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      if (id.isNotEmpty) 'id': id,
      'user_id': userId,
      'group_id': groupId,
      'name': name,
      'description': description,
      'is_active': isActive,
      'duration_minutes': durationMinutes,
      'task_id': taskId,
      'created_at': createdAt.toIso8601String(),
      'updated_at': DateTime.now().toIso8601String(),
    };
  }
}

/// What a routine alarm marks inside the routine.
enum RoutineTrigger {
  start('Inizio', Icons.play_circle_outline),
  ping('Durante', Icons.timelapse),
  end('Fine', Icons.flag_outlined);

  final String label;
  final IconData icon;
  const RoutineTrigger(this.label, this.icon);

  static RoutineTrigger fromValue(String? value) => values.firstWhere(
        (t) => t.name == value,
        orElse: () => RoutineTrigger.ping,
      );
}

class RoutineAlarm {
  final String id;
  final String routineTemplateId;
  final int offsetMinutes;
  final String label;
  final String alarmType; // 'push', 'native_aggressive'
  final RoutineTrigger trigger;
  final DateTime createdAt;
  final DateTime updatedAt;

  RoutineAlarm({
    required this.id,
    required this.routineTemplateId,
    required this.offsetMinutes,
    required this.label,
    this.alarmType = 'push',
    this.trigger = RoutineTrigger.ping,
    required this.createdAt,
    required this.updatedAt,
  });

  /// Minutes between the routine start and this alarm. An "end" alarm is
  /// measured from the end of the routine.
  int minutesFromStart(int? durationMinutes) =>
      offsetMinutes +
      (trigger == RoutineTrigger.end ? (durationMinutes ?? 0) : 0);

  factory RoutineAlarm.fromMap(Map<String, dynamic> map) {
    return RoutineAlarm(
      id: map['id'] as String,
      routineTemplateId: map['routine_template_id'] as String,
      offsetMinutes: map['offset_minutes'] as int,
      label: map['label'] as String,
      alarmType: map['alarm_type'] as String? ?? 'push',
      trigger: RoutineTrigger.fromValue(map['trigger_role'] as String?),
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'routine_template_id': routineTemplateId,
      'offset_minutes': offsetMinutes,
      'label': label,
      'alarm_type': alarmType,
      'trigger_role': trigger.name,
      'updated_at': DateTime.now().toIso8601String(),
    };
  }
}

class RoutineSchedule {
  final String id;
  final String routineTemplateId;
  final TimeOfDay targetTime;
  final int dayOfWeek; // 1-7
  final DateTime? isPausedForToday;
  final TimeOfDay? customTargetTimeOverride;
  final DateTime? overrideExpiry;
  final DateTime createdAt;
  final DateTime updatedAt;

  RoutineSchedule({
    required this.id,
    required this.routineTemplateId,
    required this.targetTime,
    required this.dayOfWeek,
    this.isPausedForToday,
    this.customTargetTimeOverride,
    this.overrideExpiry,
    required this.createdAt,
    required this.updatedAt,
  });

  factory RoutineSchedule.fromMap(Map<String, dynamic> map) {
    // Parse time from Supabase format (HH:MM:SS)
    final timeStr = map['target_time'] as String;
    final timeParts = timeStr.split(':');
    final targetTime = TimeOfDay(hour: int.parse(timeParts[0]), minute: int.parse(timeParts[1]));

    TimeOfDay? customTime;
    if (map['custom_target_time_override'] != null) {
      final overrideStr = map['custom_target_time_override'] as String;
      final overrideParts = overrideStr.split(':');
      customTime = TimeOfDay(hour: int.parse(overrideParts[0]), minute: int.parse(overrideParts[1]));
    }

    return RoutineSchedule(
      id: map['id'] as String,
      routineTemplateId: map['routine_template_id'] as String,
      targetTime: targetTime,
      dayOfWeek: map['day_of_week'] as int,
      isPausedForToday: map['is_paused_for_today'] != null ? DateTime.parse(map['is_paused_for_today'] as String) : null,
      customTargetTimeOverride: customTime,
      overrideExpiry: map['override_expiry'] != null ? DateTime.parse(map['override_expiry'] as String) : null,
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
    );
  }

  Map<String, dynamic> toMap() {
    final formattedTarget = '${targetTime.hour.toString().padLeft(2, '0')}:${targetTime.minute.toString().padLeft(2, '0')}:00';
    String? formattedOverride;
    if (customTargetTimeOverride != null) {
      formattedOverride = '${customTargetTimeOverride!.hour.toString().padLeft(2, '0')}:${customTargetTimeOverride!.minute.toString().padLeft(2, '0')}:00';
    }

    return {
      'routine_template_id': routineTemplateId,
      'target_time': formattedTarget,
      'day_of_week': dayOfWeek,
      'is_paused_for_today': isPausedForToday?.toIso8601String().substring(0, 10), // only YYYY-MM-DD
      'custom_target_time_override': formattedOverride,
      'override_expiry': overrideExpiry?.toIso8601String().substring(0, 10),
      'updated_at': DateTime.now().toIso8601String(),
    };
  }
}

/// Daily check-in record for a [RoutineTemplate] in `public.routine_completions`.
class RoutineCompletion {
  final String id;
  final String routineTemplateId;
  final String userId;
  final DateTime completedDate;
  final DateTime createdAt;

  const RoutineCompletion({
    required this.id,
    required this.routineTemplateId,
    required this.userId,
    required this.completedDate,
    required this.createdAt,
  });

  String get dateKey {
    final y = completedDate.year.toString().padLeft(4, '0');
    final m = completedDate.month.toString().padLeft(2, '0');
    final d = completedDate.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  factory RoutineCompletion.fromMap(Map<String, dynamic> map) {
    return RoutineCompletion(
      id: map['id'] as String? ?? '',
      routineTemplateId: map['routine_template_id'] as String,
      userId: map['user_id'] as String,
      completedDate: DateTime.parse(map['completed_date'] as String),
      createdAt: map['created_at'] != null
          ? DateTime.parse(map['created_at'] as String)
          : DateTime.now(),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'routine_template_id': routineTemplateId,
      'user_id': userId,
      'completed_date': dateKey,
    };
  }

  /// Returns the 7 calendar dates ending on [referenceDate] (oldest -> today).
  static List<DateTime> lastSevenDays(DateTime referenceDate) {
    final today = DateTime(referenceDate.year, referenceDate.month, referenceDate.day);
    return List.generate(7, (i) => today.subtract(Duration(days: 6 - i)));
  }

  /// Calculates consecutive scheduled-occurrence streak ending on [referenceDate]
  /// (keeping today alive if not yet checked in).
  /// When [scheduledWeekdays] is null or empty, every calendar day is treated as scheduled.
  static int calculateConsecutiveStreak(
    Set<String> completedDateKeys,
    DateTime referenceDate, {
    Set<int>? scheduledWeekdays,
  }) {
    if (completedDateKeys.isEmpty) return 0;

    final validWeekdays = scheduledWeekdays
        ?.where((d) => d >= DateTime.monday && d <= DateTime.sunday)
        .toSet();
    final activeWeekdays =
        (validWeekdays != null && validWeekdays.isNotEmpty)
            ? validWeekdays
            : const {1, 2, 3, 4, 5, 6, 7};

    String keyFor(DateTime d) =>
        '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

    final today = DateTime(referenceDate.year, referenceDate.month, referenceDate.day);
    DateTime cursor = today;
    int streak = 0;

    if (completedDateKeys.contains(keyFor(cursor))) {
      streak++;
    }
    cursor = cursor.subtract(const Duration(days: 1));

    while (true) {
      final isScheduled = activeWeekdays.contains(cursor.weekday);
      final isCompleted = completedDateKeys.contains(keyFor(cursor));
      if (isScheduled) {
        if (!isCompleted) break;
        streak++;
      } else if (isCompleted) {
        streak++;
      }
      cursor = cursor.subtract(const Duration(days: 1));
    }
    return streak;
  }
}
