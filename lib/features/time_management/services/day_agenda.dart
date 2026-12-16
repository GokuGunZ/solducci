import 'package:flutter/material.dart';
import 'package:solducci/features/time_management/services/calendar_sync_service.dart';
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
  /// Same things, but belonging to a context other than the active one.
  elsewhere('Altri contesti', Icons.layers_outlined, Color(0xFFA5B4FC)),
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

  AgendaItem _from(String contextName) => AgendaItem(
        id: id,
        kind: AgendaKind.elsewhere,
        title: title,
        subtitle: [contextName, if (subtitle?.isNotEmpty ?? false) subtitle!].join(' · '),
        start: start,
        end: end,
        route: route,
        routineId: routineId,
        isDone: isDone,
        source: source,
        tint: tint,
      );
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

  /// Context name of the programmes, routines and tasks (by id) that do not
  /// belong to the active context.
  final Map<String, String> elsewhere;

  /// What could not be read, in words; the rest is still good.
  final Set<String> failures;

  const AgendaSources({
    this.routines = const [],
    this.schedules = const [],
    this.alarms = const [],
    this.clocks = const [],
    this.scenarios = const [],
    this.tasks = const [],
    this.deviceEvents = const [],
    this.elsewhere = const {},
    this.failures = const {},
  });

  AgendaSources withDeviceEvents(List<DeviceEvent> events) => AgendaSources(
        routines: routines,
        schedules: schedules,
        alarms: alarms,
        clocks: clocks,
        scenarios: scenarios,
        tasks: tasks,
        deviceEvents: events,
        elsewhere: elsewhere,
        failures: failures,
      );

  /// Programmes come from every context, like in the phone calendar; routines
  /// and deadlines only for the kinds written there ([exported]), so nothing
  /// found in that calendar is missing here. A source that fails keeps its
  /// [previous] data and leaves the others alone.
  static Future<AgendaSources> fetch({
    AgendaSources previous = const AgendaSources(),
    Set<ExportKind> exported = const {},
  }) async {
    final service = TimeManagementService();
    final manager = ContextManager();
    final context = manager.currentContext;
    final failures = <String>{};
    Future<T> read<T>(String name, Future<T> Function() load, T fallback) async {
      try {
        return await load().timeout(const Duration(seconds: 15));
      } catch (e) {
        debugPrint('AgendaSources.fetch $name: $e');
        failures.add(name);
        return fallback;
      }
    }

    // None of these throws, so they can run while the routines are read.
    final clocks = read('sveglie', service.getAlarmClocks, previous.clocks);
    final allScenarios =
        read('programmi', service.getAllTimeScenarios, previous.scenarios);
    final documentGroups =
        read('programmi', service.getDocumentGroups, const <String, String?>{});
    final tasks = read(
      'task',
      () async {
        final own = await TaskService().fetchTasksForContext(context);
        if (!exported.contains(ExportKind.task)) return own;
        final groups = await service.getDocumentGroups();
        return [
          ...own,
          for (final t in await CalendarSyncService.openDeadlines())
            if (groups.containsKey(t.documentId) &&
                !contextCovers(context, groups[t.documentId]))
              t,
        ];
      },
      previous.tasks,
    );
    final routines = await read(
      'routine',
      () async {
        final own = await service.getRoutines();
        if (!exported.contains(ExportKind.routine)) return own;
        final ids = {for (final r in own) r.id};
        return [
          ...own,
          for (final r in await service.getOwnActiveRoutines())
            if (!ids.contains(r.id)) r,
        ];
      },
      previous.routines,
    );
    final ids = routines.map((r) => r.id).toList();
    final schedules =
        read('routine', () => service.getSchedulesForTemplates(ids), previous.schedules);
    final alarms =
        read('routine', () => service.getAlarmsForTemplates(ids), previous.alarms);

    final groups = await documentGroups;
    String nameOf(String? groupId) => groupId == null
        ? 'Personale'
        : manager.userGroups.where((g) => g.id == groupId).firstOrNull?.name ?? 'Gruppo';
    bool isElsewhere(String documentId) =>
        groups.containsKey(documentId) && !contextCovers(context, groups[documentId]);

    final scenarios = [
      for (final s in await allScenarios)
        // Radars only make sense inside their own context.
        if (!isElsewhere(s.documentId) ||
            const {'event', 'trip', 'outing'}.contains(s.scenarioType))
          s,
    ];
    final allTasks = await tasks;
    return AgendaSources(
      routines: routines,
      schedules: await schedules,
      alarms: await alarms,
      clocks: await clocks,
      scenarios: scenarios,
      tasks: allTasks,
      elsewhere: {
        for (final s in scenarios)
          if (isElsewhere(s.documentId)) s.id: nameOf(groups[s.documentId]),
        for (final r in routines)
          if (!contextCovers(context, r.groupId)) r.id: nameOf(r.groupId),
        for (final t in allTasks)
          if (isElsewhere(t.documentId)) t.id: nameOf(groups[t.documentId]),
      },
      failures: failures,
    );
  }
}

/// Whether what belongs to [groupId] (null = personal) is part of [context].
/// Same rule as the queries in `filterByContext`.
bool contextCovers(ExpenseContext context, String? groupId) {
  if (context.isPersonal) return groupId == null;
  if (groupId == null) return context.isView && context.includesPersonal;
  return context.groupIds.contains(groupId);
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
  void add(String ownerId, AgendaItem item) {
    final contextName = sources.elsewhere[ownerId];
    items.add(contextName == null ? item : item._from(contextName));
  }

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
          add(
            routine.id,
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
          add(
            routine.id,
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
    add(
      s.id,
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
        add(
          t.id,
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
