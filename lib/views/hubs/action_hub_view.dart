import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:solducci/features/time_management/services/day_agenda.dart';
import 'package:solducci/features/time_management/widgets/alarm_clock_editor_sheet.dart';
import 'package:solducci/features/time_management/widgets/day_clock.dart';
import 'package:solducci/features/time_management/widgets/routine_editor_sections.dart';
import 'package:solducci/models/time_scenario.dart';
import 'package:solducci/service/context_manager.dart';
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
    _reload();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _changes.cancel();
    ContextManager().removeListener(_reload);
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
      _sources = sources;
      await _showDay(_day);
    } catch (e) {
      debugPrint('ActionHubView agenda error: $e');
      if (mounted && id == _loadId) setState(() => _loadFailed = true);
    }
  }

  Future<void> _showDay(DateTime day) async {
    setState(() => _day = day);
    final sources = _sources;
    var completed = const <String>{};
    try {
      completed = await _service.getCompletedRoutineIds(
        sources.routines.map((r) => r.id).toList(),
        day,
      );
    } catch (e) {
      debugPrint('ActionHubView completions error: $e');
    }
    if (!mounted || day != _day || !identical(sources, _sources)) return;
    setState(() {
      _loadFailed = false;
      _itemsDay = day;
      _items = buildDayAgenda(day, sources, completedRoutineIds: completed);
    });
  }

  void _open(AgendaItem item) => context.push(item.route);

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
    return Scaffold(
      appBar: SolducciAppBar(
        title: const Text('Tempo & Azione'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          DayClock(
            day: _day,
            items: items,
            isReady: isReady,
            onDayChanged: _showDay,
            onOpen: _open,
            onToggleDone: _toggleDone,
            onCreateAlarm: (time) => showAlarmClockEditor(
              context,
              initialTime: time,
              routines: _sources.routines,
            ),
          ),
          const SizedBox(height: 24),
          Row(
            children: [
              Expanded(
                child: _buildActionCard('Scenari', Icons.event, const Color(0xFF6366F1),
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
          _buildTitle('In agenda'),
          if (_loadFailed)
            TextButton.icon(
              onPressed: _reload,
              icon: const Icon(Icons.refresh),
              label: const Text('Agenda non caricata, riprova'),
            )
          else if (!isReady)
            const Center(child: CircularProgressIndicator())
          else if (items.isEmpty)
            const Text('Giornata libera', style: TextStyle(color: Colors.white54))
          else
            ...items.map(_buildAgendaTile),
          const SizedBox(height: 32),
          _buildTitle('Programmi'),
          StreamBuilder<List<TimeScenario>>(
            stream: _scenariosStream,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
              if (!snapshot.hasData || snapshot.data!.isEmpty) return const Text('Nessuno scenario in vista', style: TextStyle(color: Colors.white54));

              return Column(
                children: snapshot.data!.take(3).map((s) => Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    leading: const Icon(Icons.calendar_month, color: Color(0xFF6366F1)),
                    title: Text(s.title, style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.white)),
                    subtitle: Text(s.scenarioType.toUpperCase(), style: const TextStyle(color: Colors.white54, fontSize: 12)),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: const Icon(Icons.delete, color: Colors.redAccent),
                          onPressed: () {
                            TimeManagementService().deleteTimeScenario(s.id);
                          },
                        ),
                        const Icon(Icons.chevron_right, color: Colors.white),
                      ],
                    ),
                    onTap: () => context.push('/space/time_management/scenario/${s.scenarioType}/${s.id}'),
                  ),
                )).toList(),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildTitle(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Text(
          text,
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.white),
        ),
      );

  Widget _buildAgendaTile(AgendaItem item) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: Icon(item.kind.icon, color: item.kind.color),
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
        trailing: Text(
          item.start == null
              ? 'Tutto il giorno'
              : formatTime(TimeOfDay.fromDateTime(item.start!)),
          style: const TextStyle(color: Colors.white70),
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
