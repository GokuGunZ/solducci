import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solducci/features/time_management/services/device_calendar.dart';
import 'package:solducci/features/time_management/utils/scenario_dates.dart';
import 'package:solducci/models/routine.dart';
import 'package:solducci/models/task.dart';
import 'package:solducci/models/time_scenario.dart';
import 'package:solducci/service/time_management_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// What Solducci can write in a calendar of the phone.
enum ExportKind { scenario, routine, task }

/// An event as it must appear in the phone calendar.
@immutable
class CalendarExport {
  final ExportKind kind;

  /// Stable identity inside [kind].
  final String id;
  final String title;
  final String location;

  /// Local time; for all-day events only the date counts and [end] is excluded.
  final DateTime start;
  final DateTime end;
  final bool allDay;

  /// ISO weekdays of a weekly repetition; empty = once.
  final List<int> weekdays;

  const CalendarExport({
    required this.kind,
    required this.id,
    required this.title,
    this.location = '',
    required this.start,
    required this.end,
    this.allDay = false,
    this.weekdays = const [],
  });

  String get key => '${kind.name}:$id';

  /// FNV-1a: must give the same value on every phone and version.
  String get hash {
    final text = [
      title, location, start.toUtc().toIso8601String(), //
      end.toUtc().toIso8601String(), allDay, weekdays.join(','),
    ].join('|');
    var h = 0x811c9dc5;
    for (final unit in text.codeUnits) {
      h = ((h ^ unit) * 0x01000193) & 0xFFFFFFFF;
    }
    return h.toRadixString(16);
  }

  static const _byDay = ['MO', 'TU', 'WE', 'TH', 'FR', 'SA', 'SU'];

  Map<String, Object?> toNative(String ownMarker) {
    int millis(DateTime d) =>
        (allDay ? DateTime.utc(d.year, d.month, d.day) : d).millisecondsSinceEpoch;
    return {
      'title': title,
      'location': location,
      'description': 'Creato da Solducci, modificalo dall\'app.\n$ownMarker$key:$hash]',
      'begin': millis(start),
      'end': millis(end),
      'allDay': allDay,
      'rrule': weekdays.isEmpty
          ? null
          : 'FREQ=WEEKLY;WKST=MO;BYDAY=${weekdays.map((d) => _byDay[d - 1]).join(',')}',
    };
  }
}

/// Changes that bring the phone calendar in line with Solducci.
typedef ExportPlan = ({
  List<CalendarExport> inserts,
  Map<int, CalendarExport> updates,
  List<int> deletes,
});

/// Shows the calendars of the phone inside Solducci and, if asked, writes
/// programmes, routines and deadlines in one of them.
///
/// Going through the phone covers every provider it already syncs. The exported
/// events carry a marker in their description, so there is no state to lose:
/// reinstalling, or using two phones on the same account, creates no duplicates.
class CalendarSyncService extends ChangeNotifier {
  static final CalendarSyncService _instance = CalendarSyncService();
  static CalendarSyncService get instance => _instance;

  static const _enabledKey = 'calendar_sync_enabled';
  static const _hiddenKey = 'calendar_sync_hidden_ids';
  static const _targetKey = 'calendar_sync_target_id';
  static const _kindsKey = 'calendar_sync_kinds';


  final DeviceCalendarPlatform platform;

  /// Test seams.
  final String? Function()? _userId;
  final Future<List<CalendarExport>> Function(Set<ExportKind>)? _collect;

  CalendarSyncService({
    this.platform = const DeviceCalendarPlatform(),
    String? Function()? userId,
    Future<List<CalendarExport>> Function(Set<ExportKind>)? collect,
  })  : _userId = userId,
        _collect = collect;

  SharedPreferences? _prefs;
  bool _hasPermission = false;
  List<DeviceCalendar> _calendars = const [];
  Future<void>? _running;
  bool _again = false;
  DateTime? lastSync;
  String? lastError;

  bool get isSupported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  bool get isEnabled => _hasPermission && (_prefs?.getBool(_enabledKey) ?? false);
  List<DeviceCalendar> get calendars => _calendars;

  Set<int> get _hidden =>
      (_prefs?.getStringList(_hiddenKey) ?? const []).map(int.parse).toSet();
  bool isShown(DeviceCalendar c) => !_hidden.contains(c.id);

  /// Calendar Solducci writes to; null = export off.
  int? get targetId => _prefs?.getInt(_targetKey);

  Set<ExportKind> get kinds {
    final saved = _prefs?.getStringList(_kindsKey);
    if (saved == null) return {ExportKind.scenario};
    return ExportKind.values.where((k) => saved.contains(k.name)).toSet();
  }

  /// Kinds being written right now: none when the export is off.
  Set<ExportKind> get exportedKinds =>
      isEnabled && targetId != null ? kinds : const {};

  /// Opening of the marker, one per user: a shared calendar can hold the events
  /// of several people using Solducci.
  String? get _ownMarker {
    final user = _userId == null ? TimeManagementService().currentUserId : _userId();
    return user == null ? null : '[solducci:${user.split('-').first}:';
  }

  Future<void> ensureLoaded() async {
    if (_prefs == null) await load();
  }

  Future<void> load() async {
    _prefs ??= await SharedPreferences.getInstance();
    if (!isSupported) return;
    try {
      _hasPermission = await platform.hasPermission();
      _calendars = isEnabled ? await platform.calendars() : const [];
    } catch (e) {
      debugPrint('CalendarSyncService.load: $e');
    }
    notifyListeners();
  }

  /// Returns false when the user denied access to the calendars.
  Future<bool> enable() async {
    _prefs ??= await SharedPreferences.getInstance();
    if (!await platform.requestPermission()) return false;
    await _prefs!.setBool(_enabledKey, true);
    await load();
    return true;
  }

  /// Stops showing the calendars and removes what was exported.
  Future<void> disable() async {
    await setTarget(null);
    await _prefs!.setBool(_enabledKey, false);
    await load();
  }

  Future<void> setShown(Iterable<DeviceCalendar> calendars, bool shown) async {
    final ids = calendars.map((c) => c.id);
    final hidden = shown ? _hidden.difference(ids.toSet()) : _hidden.union(ids.toSet());
    await _prefs!.setStringList(_hiddenKey, hidden.map((i) => '$i').toList());
    notifyListeners();
  }

  /// Moves the export to another calendar, cleaning the previous one.
  Future<void> setTarget(int? id) async {
    final old = targetId;
    if (old == id) return;
    await _running;
    if (old != null) await _removeExported(old, ExportKind.values.toSet());
    id == null ? await _prefs!.remove(_targetKey) : await _prefs!.setInt(_targetKey, id);
    notifyListeners();
    await sync();
  }

  Future<void> setKind(ExportKind kind, bool enabled) async {
    final next = kinds;
    enabled ? next.add(kind) : next.remove(kind);
    await _running;
    final target = targetId;
    if (!enabled && target != null) await _removeExported(target, {kind});
    await _prefs!.setStringList(_kindsKey, next.map((k) => k.name).toList());
    notifyListeners();
    await sync();
  }

  Future<void> _removeExported(int calendarId, Set<ExportKind> removed) async {
    final marker = _ownMarker;
    if (marker == null || !_calendars.any((c) => c.id == calendarId)) return;
    final stored = await platform.exported(calendarId, marker);
    final ids = [
      for (final s in stored)
        if (removed.any((k) => s.description.contains('$marker${k.name}:'))) s.eventId,
    ];
    if (ids.isNotEmpty) await platform.apply(calendarId, deletes: ids);
  }

  /// Events of the visible phone calendars between two days ([to] excluded).
  Future<List<DeviceEvent>> eventsBetween(DateTime from, DateTime to) async {
    if (_prefs == null) await load();
    if (!isEnabled) return const [];
    return platform.events(
      from,
      to,
      calendarIds: _calendars.where(isShown).map((c) => c.id).toSet(),
      // Without a user nothing is ours; an impossible marker hides nothing.
      ownMarker: _ownMarker ?? '[solducci:-:',
    );
  }

  /// Brings the target calendar up to date. Calls made while one is running are
  /// merged into a single further run.
  Future<void> sync() {
    if (_running != null) {
      _again = true;
      return _running!;
    }
    return _running = _loop().whenComplete(() => _running = null);
  }

  Future<void> _loop() async {
    do {
      _again = false;
      await _syncOnce();
    } while (_again);
  }

  Future<void> _syncOnce() async {
    if (_prefs == null) await load();
    final target = targetId;
    final marker = _ownMarker;
    if (!isEnabled || target == null || marker == null) return;
    try {
      if (!_calendars.any((c) => c.id == target)) {
        throw StateError('il calendario scelto non esiste più');
      }
      final enabled = kinds;
      // Throws when offline: nothing may be deleted on a partial read.
      final wanted = await (_collect ?? _collectExports)(enabled);
      final stored = await platform.exported(target, marker);
      final plan = planExport(wanted, stored, marker, enabled, DateTime.now());
      if (plan.inserts.isNotEmpty || plan.updates.isNotEmpty || plan.deletes.isNotEmpty) {
        await platform.apply(
          target,
          inserts: [for (final e in plan.inserts) e.toNative(marker)],
          updates: {
            for (final e in plan.updates.entries) e.key: e.value.toNative(marker),
          },
          deletes: plan.deletes,
        );
      }
      lastSync = DateTime.now();
      lastError = null;
    } catch (e) {
      debugPrint('CalendarSyncService.sync: $e');
      lastError = '$e'.replaceFirst('Bad state: ', '');
    }
    notifyListeners();
  }

  /// Compares what must be in the calendar with what Solducci wrote there.
  static ExportPlan planExport(
    List<CalendarExport> wanted,
    List<StoredExport> stored,
    String marker,
    Set<ExportKind> enabled,
    DateTime now,
  ) {
    final byKey = {for (final w in wanted) w.key: w};
    final seen = <String>{};
    final updates = <int, CalendarExport>{};
    final deletes = <int>[];

    for (final s in stored) {
      final from = s.description.indexOf(marker);
      final to = from < 0 ? -1 : s.description.indexOf(']', from);
      if (to < 0) continue;
      final body = s.description.substring(from + marker.length, to);
      final split = body.lastIndexOf(':');
      if (split < 0) continue;
      final key = body.substring(0, split);
      if (!enabled.any((k) => key.startsWith('${k.name}:'))) continue;

      final want = byKey[key];
      if (want == null || !seen.add(key)) {
        deletes.add(s.eventId);
      } else if (want.hash != body.substring(split + 1)) {
        updates[s.eventId] = want;
      }
    }

    final recent = now.subtract(const Duration(days: 30));
    final inserts = wanted
        .where((w) => !seen.contains(w.key))
        .where((w) => w.weekdays.isNotEmpty || w.end.isAfter(recent))
        .toList();
    return (inserts: inserts, updates: updates, deletes: deletes);
  }

  static Future<List<CalendarExport>> _collectExports(Set<ExportKind> kinds) async {
    final service = TimeManagementService();
    final exports = <CalendarExport>[];
    if (kinds.contains(ExportKind.scenario)) {
      exports.addAll(exportScenarios(await service.getAllTimeScenarios()));
    }
    if (kinds.contains(ExportKind.routine)) {
      final routines = await service.getOwnActiveRoutines();
      final schedules =
          await service.getSchedulesForTemplates(routines.map((r) => r.id).toList());
      exports.addAll(exportRoutines(routines, schedules));
    }
    if (kinds.contains(ExportKind.task)) {
      exports.addAll(exportTasks(await openDeadlines()));
    }
    return exports;
  }

  /// Tasks still to do with a deadline, in all contexts. Throws when offline.
  static Future<List<Task>> openDeadlines() async {
    final rows = await Supabase.instance.client
        .from('tasks')
        .select()
        .not('due_date', 'is', null)
        .neq('status', TaskStatus.completed.value);
    return [for (final r in rows as List) Task.fromMap(r as Map<String, dynamic>)];
  }

  /// Only what has a date: radars and outings still to decide stay out.
  static List<CalendarExport> exportScenarios(List<TimeScenario> scenarios) => [
        for (final s in scenarios)
          if (const {'event', 'trip', 'outing'}.contains(s.scenarioType) &&
              !s.isDateTentative)
            _exportScenario(s),
      ];

  static CalendarExport _exportScenario(TimeScenario s) {
    final days = scenarioDays(s);
    final start = s.startDate.toLocal();
    final end = s.endDate?.toLocal();
    final allDay = days.first != days.last || (start.hour == 0 && start.minute == 0);
    return CalendarExport(
      kind: ExportKind.scenario,
      id: s.id,
      title: s.title,
      location: s.location ?? '',
      start: allDay ? days.first : start,
      end: allDay
          ? DateTime(days.last.year, days.last.month, days.last.day + 1)
          : end != null && end.isAfter(start)
              ? end
              : start.add(const Duration(hours: 1)),
      allDay: allDay,
    );
  }

  /// One weekly event for each time of the day.
  static List<CalendarExport> exportRoutines(
    List<RoutineTemplate> routines,
    List<RoutineSchedule> schedules,
  ) {
    final exports = <CalendarExport>[];
    for (final r in routines) {
      final byTime = <int, Set<int>>{};
      for (final s in schedules.where((s) => s.routineTemplateId == r.id)) {
        byTime
            .putIfAbsent(s.targetTime.hour * 60 + s.targetTime.minute, () => {})
            .add(s.dayOfWeek);
      }
      final created = r.createdAt.toLocal();
      byTime.forEach((minute, days) {
        // Fixed starting point, or the event would be rewritten every day.
        var first = DateTime(created.year, created.month, created.day, 0, minute);
        while (!days.contains(first.weekday)) {
          first = DateTime(first.year, first.month, first.day + 1, 0, minute);
        }
        exports.add(
          CalendarExport(
            kind: ExportKind.routine,
            id: '${r.id}:$minute',
            title: r.name,
            start: first,
            end: first.add(Duration(minutes: r.durationMinutes ?? 15)),
            weekdays: days.toList()..sort(),
          ),
        );
      });
    }
    return exports;
  }

  static List<CalendarExport> exportTasks(List<Task> tasks) => [
        for (final t in tasks)
          if (t.dueDate case final due?) _exportTask(t, due),
      ];

  static CalendarExport _exportTask(Task t, DateTime due) {
    // Deadlines are stored as wall-clock time, whatever the offset says.
    final start = DateTime(due.year, due.month, due.day, due.hour, due.minute);
    final allDay = due.hour == 0 && due.minute == 0;
    return CalendarExport(
      kind: ExportKind.task,
      id: t.id,
      title: t.title,
      start: start,
      end: allDay
          ? DateTime(due.year, due.month, due.day + 1)
          : start.add(const Duration(minutes: 30)),
      allDay: allDay,
    );
  }
}
