import 'package:flutter/material.dart';
import 'package:solducci/features/time_management/services/device_calendar.dart';
import 'package:solducci/features/time_management/utils/scenario_dates.dart';
import 'package:solducci/models/alarm_clock.dart';
import 'package:solducci/models/routine.dart';
import 'package:solducci/models/task.dart';
import 'package:solducci/models/time_scenario.dart';
import 'package:solducci/service/context_manager.dart';
import 'package:solducci/service/task_service.dart';
import 'package:solducci/service/time_management_service.dart';

enum AgendaKind {
  routine('Routine', Icons.repeat, Color(0xFF10B981)),
  alarm('Sveglia', Icons.alarm, Color(0xFFEF4444)),
  reminder('Promemoria', Icons.notifications_none, Color(0xFFF59E0B)),
  scenario('Programma', Icons.event, Color(0xFF6366F1)),
  task('Task', Icons.check_circle_outline, Color(0xFF3B82F6)),
  external('Calendario', Icons.calendar_today, Color(0xFF14B8A6));

  final String label;
  final IconData icon;
  final Color color;
  const AgendaKind(this.label, this.icon, this.color);
}

/// Something happening on a given day.
@immutable
class AgendaItem {
  /// Stable across reloads, so the selection survives a refresh.
  final String id;
  final AgendaKind kind;
  final String title;
  final String? subtitle;

  /// Null = all day.
  final DateTime? start;
  final DateTime? end;
  final String route;

  /// Set only for routines: they can be checked off.
  final String? routineId;
  final bool isDone;

  /// [TimeScenario], [Task] or [DeviceEvent] behind the item.
  final Object? source;

  /// Overrides the colour of [kind].
  final Color? tint;

  Color get color => tint ?? kind.color;

  /// Programmes and tasks can be moved to another day.
  bool get isMovable => source is TimeScenario || source is Task;

  const AgendaItem({
    required this.id,
    required this.kind,
    required this.title,
    this.subtitle,
    this.start,
    this.end,
    required this.route,
    this.routineId,
    this.isDone = false,
    this.source,
    this.tint,
  });
}

/// Raw data of the agenda, independent of the day being looked at.
class AgendaSources {
  final List<RoutineTemplate> routines;
  final List<RoutineSchedule> schedules;
  final List<RoutineAlarm> alarms;
  final List<AlarmClock> clocks;
  final List<TimeScenario> scenarios;
  final List<Task> tasks;

  /// Events of the phone calendars, read for the period on screen.
  final List<DeviceEvent> deviceEvents;

  const AgendaSources({
    this.routines = const [],
    this.schedules = const [],
    this.alarms = const [],
    this.clocks = const [],
    this.scenarios = const [],
    this.tasks = const [],
    this.deviceEvents = const [],
  });

  AgendaSources withDeviceEvents(List<DeviceEvent> events) => AgendaSources(
        routines: routines,
        schedules: schedules,
        alarms: alarms,
        clocks: clocks,
        scenarios: scenarios,
        tasks: tasks,
        deviceEvents: events,
      );

  static Future<AgendaSources> fetch() async {
    final service = TimeManagementService();
    final routines = await service.getRoutines();
    final ids = routines.map((r) => r.id).toList();
    // Started together: the clock should not wait for five round trips.
    final schedules = service.getSchedulesForTemplates(ids);
    final alarms = service.getAlarmsForTemplates(ids);
    final clocks = service.getAlarmClocks();
    final scenarios = service.getTimeScenarios();
    final tasks = TaskService().fetchTasksForContext(ContextManager().currentContext);
    await Future.wait([schedules, alarms, clocks, scenarios, tasks]);
    return AgendaSources(
      routines: routines,
      schedules: await schedules,
      alarms: await alarms,
      clocks: await clocks,
      scenarios: await scenarios,
      tasks: await tasks,
    );
  }
}

/// Everything planned on [day], all-day items first, then by time.
List<AgendaItem> buildDayAgenda(
  DateTime day,
  AgendaSources sources, {
  Set<String> completedRoutineIds = const {},
}) {
  final date = DateTime(day.year, day.month, day.day);
  bool sameDay(DateTime d) => d.year == date.year && d.month == date.month && d.day == date.day;

  final items = <AgendaItem>[];

  for (final routine in sources.routines.where((r) => r.isActive)) {
    final route = '/space/time_management/routines/${routine.id}';
    final schedules = sources.schedules.where((s) => s.routineTemplateId == routine.id);
    final alarms = sources.alarms.where((a) => a.routineTemplateId == routine.id).toList();

    // Yesterday's and tomorrow's routines can have an alarm falling on [date].
    for (int delta = -1; delta <= 1; delta++) {
      final base = DateTime(date.year, date.month, date.day + delta);
      for (final s in schedules.where((s) => s.dayOfWeek == base.weekday)) {
        if (TimeManagementService.isPausedOnDate(s.isPausedForToday, base)) continue;
        DateTime at(int minutes) => DateTime(
              base.year,
              base.month,
              base.day,
              s.targetTime.hour,
              s.targetTime.minute + minutes,
            );
        final slot = '${s.targetTime.hour}:${s.targetTime.minute}';

        if (delta == 0) {
          items.add(
            AgendaItem(
              id: 'routine:${routine.id}:$slot',
              kind: AgendaKind.routine,
              title: routine.name,
              start: at(0),
              end: routine.durationMinutes == null ? null : at(routine.durationMinutes!),
              route: route,
              routineId: routine.id,
              isDone: completedRoutineIds.contains(routine.id),
            ),
          );
        }
        for (final a in alarms) {
          final minutes = a.minutesFromStart(routine.durationMinutes);
          final strike = at(minutes);
          // At minute 0 the routine itself is already on the clock.
          if (minutes == 0 || !sameDay(strike)) continue;
          items.add(
            AgendaItem(
              id: 'ralarm:${routine.id}:$slot:${a.trigger.name}:${a.offsetMinutes}:${a.label}',
              kind: a.alarmType == AlarmClock.typeAlarm ? AgendaKind.alarm : AgendaKind.reminder,
              title: a.label,
              subtitle: routine.name,
              start: strike,
              route: route,
            ),
          );
        }
      }
    }
  }

  for (final clock in sources.clocks) {
    if (!clock.isEnabled || !clock.ringsOnDate(date)) continue;
    items.add(
      AgendaItem(
        id: 'clock:${clock.id}',
        kind: clock.isFullAlarm ? AgendaKind.alarm : AgendaKind.reminder,
        title: clock.label.isEmpty ? 'Sveglia' : clock.label,
        start: DateTime(date.year, date.month, date.day, clock.time.hour, clock.time.minute),
        route: '/space/time_management/routines',
      ),
    );
  }

  for (final s in sources.scenarios) {
    final start = s.startDate.toLocal();
    final end = s.endDate?.toLocal();
    final days = scenarioDays(s);
    if (days.first.isAfter(date) || days.last.isBefore(date)) continue;
    final hasTime = !s.isDateTentative &&
        sameDay(start) && (start.hour != 0 || start.minute != 0);
    items.add(
      AgendaItem(
        id: 'scenario:${s.id}',
        kind: AgendaKind.scenario,
        title: s.title,
        subtitle: s.isDateTentative ? 'da decidere' : s.location,
        start: hasTime ? start : null,
        end: hasTime && end != null && end.isAfter(start) ? end : null,
        route: scenarioRoute(s),
        source: s,
      ),
    );
  }

  void addTasks(List<Task> tasks) {
    for (final t in tasks) {
      final due = t.dueDate;
      if (due != null && sameDay(due)) {
        items.add(
          AgendaItem(
            id: 'task:${t.id}',
            kind: AgendaKind.task,
            title: t.title,
            start: due.hour == 0 && due.minute == 0 ? null : due,
            route: '/space/tasks/${t.documentId}',
            isDone: t.isCompleted,
            source: t,
          ),
        );
      }
      addTasks(t.subtasks ?? const []);
    }
  }

  addTasks(sources.tasks);

  for (final e in sources.deviceEvents) {
    // The end is exclusive: midnight belongs to the day before.
    final nextDay = DateTime(date.year, date.month, date.day + 1);
    final covers = e.start.isBefore(nextDay) &&
        (e.end.isAfter(date) || (e.start == e.end && sameDay(e.start)));
    if (!covers) continue;
    final hasTime = !e.allDay && sameDay(e.start);
    items.add(
      AgendaItem(
        id: 'device:${e.id}:${e.start.millisecondsSinceEpoch}',
        kind: AgendaKind.external,
        title: e.title.isEmpty ? '(senza titolo)' : e.title,
        subtitle: [e.calendarName, if (e.location.isNotEmpty) e.location].join(' · '),
        start: hasTime ? e.start : null,
        end: hasTime && e.end.isAfter(e.start) ? e.end : null,
        route: '',
        source: e,
        tint: e.color,
      ),
    );
  }

  items.sort((a, b) {
    if (a.start == null || b.start == null) {
      return (a.start == null ? 0 : 1) - (b.start == null ? 0 : 1);
    }
    return a.start!.compareTo(b.start!);
  });
  return items;
}

/// First timed item still ahead of [now], if any.
AgendaItem? nextAgendaItem(List<AgendaItem> items, DateTime now) {
  for (final item in items) {
    if (item.start != null && item.start!.isAfter(now) && !item.isDone) return item;
  }
  return null;
}

/// "tra 2 h 10 min", "20 min fa", "adesso".
String describeDistance(DateTime target, DateTime now) {
  final minutes = (target.difference(now).inSeconds / 60).ceil();
  if (minutes == 0) return 'adesso';
  final n = minutes.abs();
  final text = n < 60
      ? '$n min'
      : n % 60 == 0
          ? '${n ~/ 60} h'
          : '${n ~/ 60} h ${n % 60} min';
  return minutes > 0 ? 'tra $text' : '$text fa';
}
