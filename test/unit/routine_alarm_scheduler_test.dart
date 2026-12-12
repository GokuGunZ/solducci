import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:solducci/features/time_management/services/routine_alarm_scheduler.dart';
import 'package:solducci/models/alarm_clock.dart';
import 'package:solducci/models/routine.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

void main() {
  group('RoutineAlarmScheduler pure logic (M4)', () {
    final created = DateTime(2026, 12, 1);

    RoutineAlarm alarm(String type, {int offset = 0, RoutineTrigger? trigger}) => RoutineAlarm(
          id: 'a',
          routineTemplateId: 'r1',
          offsetMinutes: offset,
          label: 'Etichetta',
          alarmType: type,
          trigger: trigger ?? RoutineTrigger.ping,
          createdAt: created,
          updatedAt: created,
        );

    RoutineSchedule slot(int day, int hour, {DateTime? paused}) => RoutineSchedule(
          id: 's$day$hour',
          routineTemplateId: 'r1',
          targetTime: TimeOfDay(hour: hour, minute: 0),
          dayOfWeek: day,
          isPausedForToday: paused,
          createdAt: created,
          updatedAt: created,
        );

    final routine = RoutineTemplate(
      id: 'r1',
      userId: 'u1',
      name: 'Palestra',
      durationMinutes: 45,
      createdAt: created,
      updatedAt: created,
    );
    // Friday
    final now = DateTime(2026, 12, 4, 7, 0);

    test('a notification and an alarm at the same minute are both planned', () {
      final plan = RoutineAlarmScheduler.planRoutine(
        template: routine,
        schedules: [slot(5, 8)],
        alarms: [alarm('push'), alarm('native_aggressive')],
        now: now,
      );

      expect(plan.map((a) => a.isFullAlarm), unorderedEquals([true, false]));
      expect(plan.map((a) => a.next).toSet(), {DateTime(2026, 12, 4, 8, 0)});
      expect(
        plan.map((a) => RoutineAlarmScheduler.notificationIdForKey(a.key)).toSet().length,
        2,
      );
    });

    test('several times in the same day get distinct alarms', () {
      final plan = RoutineAlarmScheduler.planRoutine(
        template: routine,
        schedules: [slot(5, 8), slot(5, 14), slot(5, 20), slot(6, 8)],
        alarms: [alarm('native_aggressive')],
        now: now,
      );

      expect(plan.map((a) => a.key).toSet().length, 4);
      expect(
        plan.map((a) => RoutineAlarmScheduler.notificationIdForKey(a.key)).toSet().length,
        4,
      );
      expect(
        plan.map((a) => RoutineAlarmScheduler.notificationIdForKey(a.key)),
        everyElement(inInclusiveRange(0, 0x7FFFFFFF)),
      );
    });

    test('an end alarm is measured from the end of the routine', () {
      final plan = RoutineAlarmScheduler.planRoutine(
        template: routine,
        schedules: [slot(5, 8)],
        alarms: [alarm('push', offset: -5, trigger: RoutineTrigger.end)],
        now: now,
      );

      expect(plan.single.next, DateTime(2026, 12, 4, 8, 40));
    });

    test('an inactive routine plans nothing', () {
      expect(
        RoutineAlarmScheduler.planRoutine(
          template: routine.copyWith(isActive: false),
          schedules: [slot(5, 8)],
          alarms: [alarm('push')],
          now: now,
        ),
        isEmpty,
      );
    });

    test('a paused day is held until the following week', () {
      final planned = RoutineAlarmScheduler.planRoutine(
        template: routine,
        schedules: [slot(5, 8, paused: DateTime(2026, 12, 4))],
        alarms: [alarm('native_aggressive')],
        now: now,
      ).single;

      expect(planned.next, DateTime(2026, 12, 11, 8, 0));
      expect(
        planned.toNative()['notBefore'],
        DateTime(2026, 12, 11, 8, 0).millisecondsSinceEpoch,
      );
    });

    test('native payload uses the weekday the alarm actually strikes on', () {
      // Monday 00:00 minus 30 minutes strikes on Sunday evening.
      final native = RoutineAlarmScheduler.planRoutine(
        template: routine,
        schedules: [slot(1, 0)],
        alarms: [alarm('native_aggressive', offset: -30)],
        now: now,
      ).single.toNative();

      expect(native['weekday'], DateTime.sunday);
      expect(native['minuteOfDay'], 23 * 60 + 30);
    });

    test('computeNextTriggerTime finds an offset crossing midnight', () {
      // Sunday 23:50 + 30 min = Monday 00:20, seen from Monday 00:10.
      final next = RoutineAlarmScheduler.computeNextTriggerTime(
        now: DateTime(2026, 12, 7, 0, 10),
        dayOfWeek: DateTime.sunday,
        targetTime: const TimeOfDay(hour: 23, minute: 50),
        offsetMinutes: 30,
      );

      expect(next, DateTime(2026, 12, 7, 0, 20));
    });

    test('standalone alarms: weekly, one-shot, expired and disabled', () {
      AlarmClock clock({Set<int> days = const {}, DateTime? ringOn, bool enabled = true}) =>
          AlarmClock(
            id: 'c1',
            userId: 'u1',
            time: const TimeOfDay(hour: 6, minute: 30),
            days: days,
            ringOn: ringOn,
            isEnabled: enabled,
          );

      final weekly = RoutineAlarmScheduler.planClock(clock(days: {5, 6}), now);
      expect(weekly.map((a) => a.next), [
        DateTime(2026, 12, 11, 6, 30), // today's 6:30 is gone
        DateTime(2026, 12, 5, 6, 30),
      ]);

      final once =
          RoutineAlarmScheduler.planClock(clock(ringOn: DateTime(2026, 12, 5)), now).single;
      expect(once.weekly, isFalse);
      expect(
        once.toNative()['onceAt'],
        DateTime(2026, 12, 5, 6, 30).millisecondsSinceEpoch,
      );

      expect(
        RoutineAlarmScheduler.planClock(clock(ringOn: DateTime(2026, 12, 4)), now),
        isEmpty,
      );
      expect(RoutineAlarmScheduler.planClock(clock(days: {6}, enabled: false), now), isEmpty);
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
