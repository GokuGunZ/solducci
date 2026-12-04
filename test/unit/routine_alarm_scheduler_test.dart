import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:solducci/features/time_management/services/routine_alarm_scheduler.dart';

void main() {
  group('RoutineAlarmScheduler pure logic (M4)', () {
    test('notificationIdFor is deterministic, positive, and distinct per day/alarm', () {
      final idMon0 = RoutineAlarmScheduler.notificationIdFor(
        templateId: 'routine-abc',
        dayOfWeek: 1,
        alarmIndex: 0,
      );
      final idMon1 = RoutineAlarmScheduler.notificationIdFor(
        templateId: 'routine-abc',
        dayOfWeek: 1,
        alarmIndex: 1,
      );
      final idTue0 = RoutineAlarmScheduler.notificationIdFor(
        templateId: 'routine-abc',
        dayOfWeek: 2,
        alarmIndex: 0,
      );
      final idOther = RoutineAlarmScheduler.notificationIdFor(
        templateId: 'routine-xyz',
        dayOfWeek: 1,
        alarmIndex: 0,
      );

      expect(idMon0, greaterThanOrEqualTo(0));
      expect(
        idMon0,
        RoutineAlarmScheduler.notificationIdFor(
          templateId: 'routine-abc',
          dayOfWeek: 1,
          alarmIndex: 0,
        ),
      );
      expect({idMon0, idMon1, idTue0, idOther}.length, 4);
    });

    test('computeNextTriggerTime schedules today when trigger is still in the future', () {
      // Friday 2026-12-04 07:00 -> target 08:00, offset -30m -> 07:30 today
      final now = DateTime(2026, 12, 4, 7, 0);
      final next = RoutineAlarmScheduler.computeNextTriggerTime(
        now: now,
        dayOfWeek: DateTime.friday,
        targetTime: const TimeOfDay(hour: 8, minute: 0),
        offsetMinutes: -30,
      );

      expect(next, DateTime(2026, 12, 4, 7, 30));
    });

    test('computeNextTriggerTime rolls to next week if trigger already passed today', () {
      // Friday 2026-12-04 07:45 -> target 08:00, offset -30m -> 07:30 already passed -> next Friday
      final now = DateTime(2026, 12, 4, 7, 45);
      final next = RoutineAlarmScheduler.computeNextTriggerTime(
        now: now,
        dayOfWeek: DateTime.friday,
        targetTime: const TimeOfDay(hour: 8, minute: 0),
        offsetMinutes: -30,
      );

      expect(next, DateTime(2026, 12, 11, 7, 30));
    });

    test('computeNextTriggerTime skips today when isPausedForToday matches trigger day', () {
      final now = DateTime(2026, 12, 4, 7, 0);
      final next = RoutineAlarmScheduler.computeNextTriggerTime(
        now: now,
        dayOfWeek: DateTime.friday,
        targetTime: const TimeOfDay(hour: 8, minute: 0),
        offsetMinutes: -30,
        isPausedForToday: DateTime(2026, 12, 4),
      );

      expect(next, DateTime(2026, 12, 11, 7, 30));
    });
  });
}
