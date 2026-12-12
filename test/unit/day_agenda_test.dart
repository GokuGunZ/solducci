import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:solducci/features/time_management/services/day_agenda.dart';
import 'package:solducci/models/alarm_clock.dart';
import 'package:solducci/models/routine.dart';
import 'package:solducci/models/task.dart';
import 'package:solducci/models/time_scenario.dart';

void main() {
  final stamp = DateTime(2026, 12, 1);
  final friday = DateTime(2026, 12, 4);

  final routine = RoutineTemplate(
    id: 'r1',
    userId: 'u1',
    name: 'Medicine',
    durationMinutes: 10,
    createdAt: stamp,
    updatedAt: stamp,
  );
  RoutineSchedule slot(int day, int hour, {int minute = 0, DateTime? paused}) => RoutineSchedule(
        id: '$day-$hour',
        routineTemplateId: 'r1',
        targetTime: TimeOfDay(hour: hour, minute: minute),
        dayOfWeek: day,
        isPausedForToday: paused,
        createdAt: stamp,
        updatedAt: stamp,
      );
  RoutineAlarm alarm(int offset, {String type = 'native_aggressive'}) => RoutineAlarm(
        id: 'a$offset',
        routineTemplateId: 'r1',
        offsetMinutes: offset,
        label: 'Ping',
        alarmType: type,
        createdAt: stamp,
        updatedAt: stamp,
      );

  test('mixes every source, all-day first, then by time', () {
    final items = buildDayAgenda(
      friday,
      AgendaSources(
        routines: [routine],
        schedules: [slot(5, 20), slot(5, 8), slot(6, 8)],
        alarms: [alarm(5)],
        clocks: [
          const AlarmClock(
            id: 'c1',
            userId: 'u1',
            time: TimeOfDay(hour: 6, minute: 30),
            days: {5},
          ),
        ],
        scenarios: [
          TimeScenario(
            id: 't1',
            documentId: 'd1',
            scenarioType: 'trip',
            startDate: DateTime(2026, 12, 3),
            endDate: DateTime(2026, 12, 6),
            metadata: const {'title': 'Lisbona'},
            createdAt: stamp,
            updatedAt: stamp,
          ),
        ],
        tasks: [
          Task(
            id: 'k1',
            documentId: 'd2',
            title: 'Bolletta',
            status: TaskStatus.pending,
            dueDate: DateTime(2026, 12, 4, 18),
            position: 0,
            createdAt: stamp,
            updatedAt: stamp,
          ),
        ],
      ),
      completedRoutineIds: const {'r1'},
    );

    expect(
      items.map((i) => '${i.title} ${i.start?.hour ?? '-'}:${i.start?.minute ?? '-'}'),
      [
        'Lisbona -:-',
        'Sveglia 6:30',
        'Medicine 8:0',
        'Ping 8:5',
        'Bolletta 18:0',
        'Medicine 20:0',
        'Ping 20:5',
      ],
    );
    expect(items.where((i) => i.routineId != null).every((i) => i.isDone), isTrue);
    expect(items.first.route, '/space/time_management/scenario/trip/t1');
  });

  test('skips paused routines and other days', () {
    expect(
      buildDayAgenda(
        friday,
        AgendaSources(routines: [routine], schedules: [slot(5, 8, paused: friday), slot(4, 8)]),
      ),
      isEmpty,
    );
  });

  test("an alarm crossing midnight shows on the day it strikes", () {
    final sources = AgendaSources(
      routines: [routine],
      schedules: [slot(5, 0, minute: 10)],
      alarms: [alarm(-30)],
    );

    final thursday = buildDayAgenda(DateTime(2026, 12, 3), sources);
    expect(thursday.single.start, DateTime(2026, 12, 3, 23, 40));
    expect(buildDayAgenda(friday, sources).single.kind, AgendaKind.routine);
  });

  test('nextAgendaItem ignores what is past or done', () {
    AgendaItem item(String id, int hour, {bool done = false}) => AgendaItem(
          id: id,
          kind: AgendaKind.routine,
          title: id,
          start: DateTime(2026, 12, 4, hour),
          route: '/',
          isDone: done,
        );
    final items = [item('past', 8), item('done', 11, done: true), item('next', 15)];

    expect(nextAgendaItem(items, DateTime(2026, 12, 4, 10))?.id, 'next');
    expect(nextAgendaItem(items, DateTime(2026, 12, 4, 16)), isNull);
  });

  test('describeDistance reads naturally', () {
    final now = DateTime(2026, 12, 4, 10, 0, 20);
    expect(describeDistance(DateTime(2026, 12, 4, 10, 20), now), 'tra 20 min');
    expect(describeDistance(DateTime(2026, 12, 4, 12, 10), now), 'tra 2 h 10 min');
    expect(describeDistance(DateTime(2026, 12, 4, 9, 0), now), '1 h fa');
    expect(describeDistance(DateTime(2026, 12, 4, 10), now), 'adesso');
  });
}
