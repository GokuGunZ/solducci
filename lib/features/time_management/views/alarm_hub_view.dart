import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:solducci/features/time_management/services/alarm_platform.dart';
import 'package:solducci/features/time_management/widgets/active_alarm_banner.dart';
import 'package:solducci/features/time_management/widgets/alarm_clock_editor_sheet.dart';
import 'package:solducci/features/time_management/widgets/routine_editor_sections.dart';
import 'package:solducci/models/alarm_clock.dart';
import 'package:solducci/models/routine.dart';
import 'package:solducci/service/context_manager.dart';
import 'package:solducci/service/time_management_service.dart';
import 'package:solducci/widgets/solducci_app_bar.dart';

/// "Hub Sveglie": standalone alarms first, then the ones that follow a routine.
class AlarmHubView extends StatefulWidget {
  final TimeManagementService? service;

  const AlarmHubView({super.key, this.service});

  @override
  State<AlarmHubView> createState() => _AlarmHubViewState();
}

typedef _HubData = ({
  List<AlarmClock> clocks,
  List<RoutineTemplate> routines,
  List<RoutineSchedule> schedules,
  List<RoutineAlarm> alarms,
  NextAlarm? next,
});

class _AlarmHubViewState extends State<AlarmHubView> {
  static const _accent = Color(0xFFEF4444);

  late final TimeManagementService _service = widget.service ?? TimeManagementService();
  StreamSubscription<void>? _changes;
  _HubData? _data;
  Object? _error;
  int _loadId = 0;

  @override
  void initState() {
    super.initState();
    _changes = _service.changes.listen((_) => _load());
    ContextManager().addListener(_load);
    _load();
  }

  @override
  void dispose() {
    _changes?.cancel();
    ContextManager().removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final id = ++_loadId;
    try {
      final clocks = await _service.getAlarmClocks();
      final routines = await _service.getRoutines(allContexts: true);
      final ids = routines.map((r) => r.id).toList();
      final schedules = await _service.getSchedulesForTemplates(ids);
      final alarms = await _service.getAlarmsForTemplates(ids);
      NextAlarm? next;
      if (AlarmPlatform.isSupported) {
        next = await const AlarmPlatform().nextAlarm();
      }
      if (!mounted || id != _loadId) return;
      setState(() {
        _error = null;
        _data = (
          clocks: clocks,
          routines: routines,
          schedules: schedules,
          alarms: alarms,
          next: next,
        );
      });
    } catch (e) {
      if (mounted && id == _loadId) setState(() => _error = e);
    }
  }

  Future<void> _guard(Future<void> Function() action) async {
    try {
      await action();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Operazione non riuscita: $e')));
    }
  }

  void _edit([AlarmClock? clock]) => showAlarmClockEditor(
        context,
        clock: clock,
        routines: _data?.routines ?? const [],
        service: _service,
      );

  void _toggle(AlarmClock clock, bool enabled) => _guard(
        () => _service.saveAlarmClock(
          clock.copyWith(
            isEnabled: enabled,
            ringOn: clock.isOneShot && enabled
                ? AlarmClock.nextDayFor(clock.time, DateTime.now())
                : null,
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF121212),
      appBar: SolducciAppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: const Text(
          'Hub Sveglie',
          style: TextStyle(fontWeight: FontWeight.w700, color: Colors.white),
        ),
        actions: [
          IconButton(
            tooltip: 'Routine',
            onPressed: () => context.push('/habits'),
            icon: const Icon(Icons.repeat),
          ),
          IconButton(
            key: const Key('alarm_settings_btn'),
            tooltip: 'Impostazioni sveglie',
            onPressed: () => context.push('/space/time_management/alarm_settings'),
            icon: const Icon(Icons.tune),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        key: const Key('new_alarm_btn'),
        tooltip: 'Nuova sveglia',
        backgroundColor: _accent,
        foregroundColor: Colors.white,
        onPressed: _edit,
        child: const Icon(Icons.alarm_add),
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    final data = _data;
    if (data == null) {
      return Center(
        child: _error == null
            ? const CircularProgressIndicator(color: _accent)
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Errore: $_error', style: const TextStyle(color: Colors.redAccent)),
                  TextButton(onPressed: _load, child: const Text('Riprova')),
                ],
              ),
      );
    }
    final withAlarms = data.routines
        .where((r) => data.alarms.any((a) => a.routineTemplateId == r.id))
        .toList();
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        children: [
          const ActiveAlarmBanner(),
          if (data.next != null) _buildNext(data.next!),
          _title('Sveglie'),
          if (data.clocks.isEmpty)
            const Text(
              'Nessuna sveglia. Creane una con "Nuova sveglia": non serve una routine.',
              style: TextStyle(color: Colors.white54),
            ),
          for (final clock in data.clocks) _buildClock(clock, data.routines),
          const SizedBox(height: 24),
          _title('Dalle tue routine'),
          if (withAlarms.isEmpty)
            const Text(
              'Nessuna routine ha una sveglia. Puoi aggiungerla aprendo la routine.',
              style: TextStyle(color: Colors.white54),
            ),
          for (final routine in withAlarms) _buildRoutine(routine, data),
        ],
      ),
    );
  }

  Widget _title(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 12, top: 8),
        child: Text(
          text,
          style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
        ),
      );

  Widget _buildNext(NextAlarm next) {
    final left = next.at.difference(DateTime.now());
    final hours = left.inHours;
    final wait = hours >= 24
        ? '${left.inDays} g ${hours % 24} h'
        : hours > 0
            ? '$hours h ${left.inMinutes % 60} min'
            : '${left.inMinutes + 1} min';
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _accent.withOpacity(0.12),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          const Icon(Icons.alarm_on, color: _accent),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'La prossima suona tra $wait: ${next.title}, '
              '${formatTime(TimeOfDay.fromDateTime(next.at))}',
              style: const TextStyle(color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildClock(AlarmClock clock, List<RoutineTemplate> routines) {
    final active = clock.isActiveAt(DateTime.now());
    final routine = routines.where((r) => r.id == clock.routineTemplateId).firstOrNull;
    final details = [
      if (clock.label.isNotEmpty) clock.label,
      clock.isOneShot ? 'Una volta' : describeDays(clock.days),
      if (!clock.isFullAlarm) 'solo notifica',
      if (routine != null) 'per ${routine.name}',
    ].join(' · ');
    return _card(
      key: Key('alarm_clock_${clock.id}'),
      onTap: () => _edit(clock),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  formatTime(clock.time),
                  style: TextStyle(
                    color: active ? Colors.white : Colors.white38,
                    fontSize: 36,
                    fontWeight: FontWeight.w300,
                  ),
                ),
                Text(
                  details,
                  style: TextStyle(color: active ? Colors.white70 : Colors.white38),
                ),
              ],
            ),
          ),
          Switch(
            key: Key('alarm_switch_${clock.id}'),
            value: active,
            activeColor: _accent,
            onChanged: (value) => _toggle(clock, value),
          ),
        ],
      ),
    );
  }

  Widget _buildRoutine(RoutineTemplate routine, _HubData data) {
    final now = DateTime.now();
    final schedules = data.schedules.where((s) => s.routineTemplateId == routine.id).toList();
    final today = schedules.where((s) => s.dayOfWeek == now.weekday).toList();
    final paused = today.isNotEmpty &&
        today.every((s) => TimeManagementService.isPausedOnDate(s.isPausedForToday, now));
    final alarms = data.alarms.where((a) => a.routineTemplateId == routine.id).toList()
      ..sort((a, b) => a
          .minutesFromStart(routine.durationMinutes)
          .compareTo(b.minutesFromStart(routine.durationMinutes)));

    return _card(
      key: Key('routine_alarms_${routine.id}'),
      onTap: () => context.push('/space/time_management/routines/${routine.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  routine.name,
                  style: TextStyle(
                    color: routine.isActive ? Colors.white : Colors.white38,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              Switch(
                value: routine.isActive,
                activeColor: const Color(0xFF10B981),
                onChanged: (v) => _guard(() => _service.updateRoutineStatus(routine.id, v)),
              ),
            ],
          ),
          Text(
            describeSlots(schedules.map((s) => (day: s.dayOfWeek, time: s.targetTime))),
            style: const TextStyle(color: Colors.white54, fontSize: 13),
          ),
          const SizedBox(height: 10),
          for (final a in alarms)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                children: [
                  Icon(
                    a.alarmType == AlarmClock.typeAlarm ? Icons.alarm : Icons.notifications_none,
                    size: 16,
                    color: a.alarmType == AlarmClock.typeAlarm
                        ? _accent
                        : const Color(0xFF3B82F6),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${a.label} · ${RoutineAlarmsEditor.describe((
                        trigger: a.trigger,
                        offset: a.offsetMinutes,
                        label: a.label,
                        type: a.alarmType,
                      ))}',
                      style: const TextStyle(color: Colors.white70, fontSize: 13),
                    ),
                  ),
                ],
              ),
            ),
          if (routine.isActive && today.isNotEmpty)
            TextButton.icon(
              key: Key('routine_pause_today_${routine.id}'),
              onPressed: () =>
                  _guard(() => _service.setRoutinePausedToday(routine.id, !paused)),
              icon: Icon(paused ? Icons.play_circle_outline : Icons.pause_circle_outline, size: 16),
              label: Text(paused ? 'Riprendi oggi' : 'Salta per oggi'),
              style: TextButton.styleFrom(
                foregroundColor: paused ? Colors.greenAccent : Colors.orangeAccent,
                padding: EdgeInsets.zero,
              ),
            ),
        ],
      ),
    );
  }

  Widget _card({required Key key, required VoidCallback onTap, required Widget child}) {
    return Padding(
      key: key,
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: const Color(0xFF1E1E1E),
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(padding: const EdgeInsets.all(18), child: child),
        ),
      ),
    );
  }
}
