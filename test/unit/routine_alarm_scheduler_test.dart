import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:solducci/features/time_management/services/routine_alarm_scheduler.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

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

    test('pickLocalLocation honours DST and prefers Europe/Rome', () {
      tz_data.initializeTimeZones();
      final winter = DateTime.utc(2026, 12, 12, 12);
      final summer = DateTime.utc(2027, 6, 12, 12);

      final rome = RoutineAlarmScheduler.pickLocalLocation(
        tz.timeZoneDatabase.locations.values,
        nowUtc: winter,
        laterUtc: summer,
        offsetNow: const Duration(hours: 1),
        offsetLater: const Duration(hours: 2),
      );
      expect(rome?.name, 'Europe/Rome');

      // +1h all year (no DST) must not resolve to a DST zone such as Rome.
      final noDst = RoutineAlarmScheduler.pickLocalLocation(
        tz.timeZoneDatabase.locations.values,
        nowUtc: winter,
        laterUtc: summer,
        offsetNow: const Duration(hours: 1),
        offsetLater: const Duration(hours: 1),
      );
      expect(noDst, isNotNull);
      expect(
        noDst!.timeZone(summer.millisecondsSinceEpoch).offset,
        const Duration(hours: 1).inMilliseconds,
      );
    });
  });
}
