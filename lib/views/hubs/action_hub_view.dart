import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:solducci/features/time_management/services/day_agenda.dart';
import 'package:solducci/features/time_management/services/calendar_sync_service.dart';
import 'package:solducci/features/time_management/services/device_calendar.dart';
import 'package:solducci/features/time_management/utils/scenario_dates.dart';
import 'package:solducci/features/time_management/widgets/alarm_clock_editor_sheet.dart';
import 'package:solducci/features/time_management/widgets/day_clock.dart';
import 'package:solducci/features/time_management/widgets/routine_editor_sections.dart';
import 'package:solducci/features/time_management/widgets/scenario_board.dart';
import 'package:solducci/features/time_management/widgets/time_calendar.dart';
import 'package:solducci/models/task.dart';
import 'package:solducci/models/time_scenario.dart';
import 'package:solducci/service/context_manager.dart';
import 'package:solducci/service/task_service.dart';
import 'package:solducci/service/time_management_service.dart';
import 'package:solducci/widgets/solducci_app_bar.dart';

class ActionHubView extends StatefulWidget {
  const ActionHubView({super.key});

  @override
  State<ActionHubView> createState() => _ActionHubViewState();
}

class _ActionHubViewState extends State<ActionHubView> with WidgetsBindingObserver {
  final _service = TimeManagementService();
  late final Stream<List<TimeScenario>> _scenariosStream;
  late final StreamSubscription<void> _changes;
  final _calendarSync = CalendarSyncService.instance;

  bool _showCalendar = false;
  bool _weekOnly = false;
  final _hiddenKinds = <AgendaKind>{};

  /// Agendas already computed for the calendar, dropped when the data changes.
  final _agendaCache = <DateTime, List<AgendaItem>>{};

  /// Days covered by the phone events in [_sources].
  DateTimeRange? _deviceRange;

  AgendaSources _sources = const AgendaSources();
  DateTime _day = DateUtils.dateOnly(DateTime.now());

  /// Agenda on screen and the day it belongs to (null until the first load).
  List<AgendaItem> _items = const [];
  DateTime? _itemsDay;
  bool _loadFailed = false;
  int _loadId = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scenariosStream = _service.timeScenariosStream;
    _changes = _service.changes.listen((_) => _reload());
    ContextManager().addListener(_reload);
    _calendarSync.addListener(_onCalendarSync);
    _reload();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _changes.cancel();
    ContextManager().removeListener(_reload);
    _calendarSync.removeListener(_onCalendarSync);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _reload();
  }

  Future<void> _reload() async {
    final id = ++_loadId;
    try {
      final sources = await AgendaSources.fetch();
      if (!mounted || id != _loadId) return;
      _setSources(sources.withDeviceEvents(_sources.deviceEvents));
      _deviceRange = null;
      await _showDay(_day);
      // Scenarios may have changed: keep the phone calendar up to date too.
      unawaited(_calendarSync.sync());
    } catch (e) {
      debugPrint('ActionHubView agenda error: $e');
      if (mounted && id == _loadId) setState(() => _loadFailed = true);
    }
  }

  void _setSources(AgendaSources sources) {
    _sources = sources;
    _agendaCache.clear();
  }

  void _onCalendarSync() {
    _deviceRange = null;
    _loadDeviceEvents();
  }

  /// Reads the phone calendars around [_day], unless already on screen.
  Future<void> _loadDeviceEvents() async {
    final day = _day;
    final loaded = _deviceRange;
    if (loaded != null && !day.isBefore(loaded.start) && day.isBefore(loaded.end)) return;
    final month = DateTimeRange(
      start: DateTime(day.year, day.month),
      end: DateTime(day.year, day.month + 1),
    );
    _deviceRange = month;
    var events = const <DeviceEvent>[];
    try {
      // The grid also shows the last and first days of the adjacent months.
      events = await _calendarSync.eventsBetween(
        DateTime(day.year, day.month, -6),
        DateTime(day.year, day.month + 1, 8),
      );
    } catch (e) {
      debugPrint('ActionHubView phone calendar error: $e');
    }
    if (!mounted || _deviceRange != month) return;
    if (events.isEmpty && _sources.deviceEvents.isEmpty) return;
    setState(() {
      _setSources(_sources.withDeviceEvents(events));
      final shown = _itemsDay;
      if (shown != null) {
        final done = {
          for (final i in _items)
            if (i.isDone && i.routineId != null) i.routineId!,
        };
        _items = buildDayAgenda(shown, _sources, completedRoutineIds: done);
      }
    });
  }

  List<AgendaItem> _agendaOf(DateTime day) =>
      _agendaCache.putIfAbsent(day, () => buildDayAgenda(day, _sources));

  Future<void> _showDay(DateTime day) async {
    setState(() => _day = day);
    unawaited(_loadDeviceEvents());
    final loadId = _loadId;
    final routineIds = _sources.routines.map((r) => r.id).toList();
    var completed = const <String>{};
    try {
      completed = await _service.getCompletedRoutineIds(
        routineIds,
        day,
      );
    } catch (e) {
      debugPrint('ActionHubView completions error: $e');
    }
    if (!mounted || day != _day || loadId != _loadId) return;
    setState(() {
      _loadFailed = false;
      _itemsDay = day;
      _items = buildDayAgenda(day, _sources, completedRoutineIds: completed);
    });
  }

  void _open(AgendaItem item) {
    final source = item.source;
    if (source is DeviceEvent) {
      _try(() => _calendarSync.platform.openEvent(source), 'Evento non aperto');
    } else {
      context.push(item.route);
    }
  }

  Future<void> _try(Future<void> Function() action, String failure) async {
    try {
      await action();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$failure: $e')));
    }
  }

  /// Moves a programme or a task to another day, keeping its time.
  Future<void> _move(AgendaItem item) async {
    final source = item.source;
    final from = source is TimeScenario ? scenarioDays(source).first : _day;
    final day = await showDatePicker(
      context: context,
      initialDate: from,
      firstDate: DateTime(from.year - 1),
      lastDate: DateTime(from.year + 5),
      helpText: 'Sposta "${item.title}" al',
    );
    if (day == null || !mounted) return;
    await _try(() async {
      if (source is TimeScenario) {
        if (day == from && !source.isDateTentative) return;
        await TimeManagementService().moveScenario(source, day);
      } else if (source is Task) {
        final due = source.dueDate!;
        // Same kind of DateTime as before: deadlines are wall-clock time.
        await TaskService().updateTask(
          source.copyWith(
            dueDate: due.isUtc
                ? DateTime.utc(day.year, day.month, day.day, due.hour, due.minute)
                : DateTime(day.year, day.month, day.day, due.hour, due.minute),
          ),
        );
        await _reload();
      }
    }, 'Spostamento non riuscito');
  }

  Future<void> _add(DateTime day) async {
    final date = TimeManagementService.formatDateOnly(day);
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: const Color(0xFF1E1E1E),
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Aggiungi a ${DateFormat('EEEE d MMMM', 'it_IT').format(day)}',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            for (final (value, label, icon, color) in [
              ('event', 'Evento', Icons.event, const Color(0xFF10B981)),
              ('trip', 'Viaggio', Icons.flight_takeoff, const Color(0xFF6366F1)),
              ('outing', 'Uscita da proporre', Icons.local_bar, const Color(0xFFF43F5E)),
              ('alarm', 'Sveglia', Icons.alarm, const Color(0xFFEF4444)),
              ('routine', 'Routine', Icons.repeat, const Color(0xFF10B981)),
            ])
              ListTile(
                key: Key('add_$value'),
                leading: Icon(icon, color: color),
                title: Text(label, style: const TextStyle(color: Colors.white)),
                onTap: () => Navigator.pop(sheet, value),
              ),
          ],
        ),
      ),
    );
    if (choice == null || !mounted) return;
    switch (choice) {
      case 'alarm':
        await showAlarmClockEditor(context, day: day, routines: _sources.routines);
      case 'routine':
        await context.push('/space/time_management/create_routine');
      case 'outing':
        await context.push('/space/time_management/create/outing');
      default:
        await context.push('/space/time_management/create/$choice?date=$date');
    }
  }

  Widget _buildSwitch() => Container(
        margin: const EdgeInsets.only(left: 4),
        decoration: BoxDecoration(
          color: const Color(0xFF27272A),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (calendar, icon, label) in [
              (false, Icons.schedule, 'Orologio'),
              (true, Icons.calendar_month, 'Calendario'),
            ])
              IconButton(
                key: Key(calendar ? 'view_calendar' : 'view_clock'),
                tooltip: label,
                isSelected: _showCalendar == calendar,
                visualDensity: VisualDensity.compact,
                style: IconButton.styleFrom(
                  backgroundColor:
                      _showCalendar == calendar ? const Color(0xFF6366F1) : null,
                ),
                icon: Icon(icon, size: 18, color: Colors.white),
                onPressed: () => setState(() => _showCalendar = calendar),
              ),
          ],
        ),
      );

  Future<void> _toggleDone(AgendaItem item) async {
    try {
      await _service.setRoutineCompletionForDate(item.routineId!, _day, done: !item.isDone);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Check-in non salvato: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final isReady = _itemsDay == _day;
    final items = isReady ? _items : const <AgendaItem>[];
    final listed = _showCalendar
        ? items.where((i) => !_hiddenKinds.contains(i.kind)).toList()
        : items;
    return Scaffold(
      appBar: SolducciAppBar(
        title: const Text('Tempo'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_showCalendar)
            TimeCalendar(
              day: _day,
              agendaOf: _agendaOf,
              weekOnly: _weekOnly,
              hiddenKinds: _hiddenKinds,
              onDayChanged: _showDay,
              onWeekOnlyChanged: (v) => setState(() => _weekOnly = v),
              onKindToggled: (kind) => setState(
                () => _hiddenKinds.contains(kind)
                    ? _hiddenKinds.remove(kind)
                    : _hiddenKinds.add(kind),
              ),
              onAdd: _add,
              onOpenSync: () => context.push('/space/time_management/calendar_sync'),
              isSynced: _calendarSync.isEnabled,
              trailing: _buildSwitch(),
            )
          else
            DayClock(
              day: _day,
              items: items,
              isReady: isReady,
              onDayChanged: _showDay,
              onOpen: _open,
              onToggleDone: _toggleDone,
              trailing: _buildSwitch(),
              onCreateAlarm: (time) => showAlarmClockEditor(
                context,
                initialTime: time,
                day: _day,
                routines: _sources.routines,
              ),
            ),
          const SizedBox(height: 24),
          Row(
            children: [
              Expanded(
                child: _buildActionCard('Bacheca', Icons.push_pin, const Color(0xFF6366F1),
                    () => context.push('/space/time_management')),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: _buildActionCard('Sveglie', Icons.alarm, const Color(0xFFEF4444),
                    () => context.push('/space/time_management/routines')),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: _buildActionCard('Routine', Icons.repeat, const Color(0xFF10B981),
                    () => context.push('/habits')),
              ),
            ],
          ),
          const SizedBox(height: 32),
          _buildTitle(
            'Agenda quotidiana',
            detail: DateUtils.isSameDay(_day, DateTime.now())
                ? null
                : DateFormat('EEE d MMM', 'it_IT').format(_day),
          ),
          if (_loadFailed)
            TextButton.icon(
              onPressed: _reload,
              icon: const Icon(Icons.refresh),
              label: const Text('Agenda non caricata, riprova'),
            )
          else if (!isReady)
            const Center(child: CircularProgressIndicator())
          else if (listed.isEmpty)
            const Text('Giornata libera', style: TextStyle(color: Colors.white54))
          else
            ...listed.map(_buildAgendaTile),
          const SizedBox(height: 32),
          _buildTitle('Programmi'),
          StreamBuilder<List<TimeScenario>>(
            stream: _scenariosStream,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
              final upcoming = upcomingScenarios(snapshot.data ?? const [], DateTime.now());
              if (upcoming.isEmpty) {
                return const Text(
                  'Nessun programma in vista',
                  style: TextStyle(color: Colors.white54),
                );
              }
              return Column(children: upcoming.take(5).map(_buildProgramTile).toList());
            },
          ),
        ],
      ),
    );
  }

  Widget _buildTitle(String text, {String? detail}) => Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Text.rich(
          TextSpan(
            text: text,
            children: [
              if (detail != null)
                TextSpan(
                  text: '  $detail',
                  style: const TextStyle(fontSize: 14, color: Colors.white54),
                ),
            ],
          ),
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.white),
        ),
      );

  Widget _buildProgramTile(TimeScenario s) {
    final style = scenarioStyle(s.scenarioType);
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: Icon(style.icon, color: style.color),
        title: Text(
          s.title,
          style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.white),
        ),
        subtitle: Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: describeScenarioDate(s),
                style: TextStyle(color: style.color, fontWeight: FontWeight.w600),
              ),
              TextSpan(text: ' · ${style.label}'),
            ],
          ),
          style: const TextStyle(color: Colors.white54, fontSize: 12),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: 'Elimina',
              icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
              onPressed: () async {
                if (await confirmDeleteScenario(context, s)) {
                  await _try(() => _service.deleteTimeScenario(s.id), 'Non eliminato');
                }
              },
            ),
            const Icon(Icons.chevron_right, color: Colors.white),
          ],
        ),
        onTap: () => context.push(scenarioRoute(s)),
      ),
    );
  }

  Widget _buildAgendaTile(AgendaItem item) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: Icon(item.kind.icon, color: item.color),
        title: Text(
          item.title,
          style: TextStyle(
            fontWeight: FontWeight.bold,
            color: item.isDone ? Colors.white38 : Colors.white,
            decoration: item.isDone ? TextDecoration.lineThrough : null,
          ),
        ),
        subtitle: Text(
          [item.kind.label, if (item.subtitle?.isNotEmpty ?? false) item.subtitle!].join(' · '),
          style: const TextStyle(color: Colors.white54, fontSize: 12),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              item.start == null
                  ? 'Tutto il giorno'
                  : formatTime(TimeOfDay.fromDateTime(item.start!)),
              style: const TextStyle(color: Colors.white70),
            ),
            if (item.routineId != null)
              IconButton(
                tooltip: item.isDone ? 'Segna da fare' : 'Segna come fatta',
                icon: Icon(
                  item.isDone ? Icons.check_circle : Icons.radio_button_unchecked,
                  color: item.color,
                ),
                onPressed: () => _toggleDone(item),
              )
            else if (item.isMovable)
              IconButton(
                tooltip: 'Sposta a un altro giorno',
                icon: const Icon(Icons.edit_calendar, color: Colors.white54, size: 20),
                onPressed: () => _move(item),
              ),
          ],
        ),
        onTap: () => _open(item),
      ),
    );
  }

  Widget _buildActionCard(String title, IconData icon, Color color, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 8),
        decoration: BoxDecoration(
          color: color.withOpacity(0.1),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: color.withOpacity(0.3)),
        ),
        child: Column(
          children: [
            Icon(icon, color: color, size: 32),
            const SizedBox(height: 8),
            Text(title, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.bold)),
          ],
        ),
      ),
    );
  }
}
