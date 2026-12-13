import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:solducci/features/time_management/widgets/routine_editor_sections.dart';
import 'package:solducci/models/alarm_clock.dart';
import 'package:solducci/models/routine.dart';
import 'package:solducci/service/time_management_service.dart';

/// Creates or edits a standalone [AlarmClock]. A new one rings on [day], when it
/// is still ahead, unless weekdays are chosen.
Future<void> showAlarmClockEditor(
  BuildContext context, {
  AlarmClock? clock,
  TimeOfDay? initialTime,
  DateTime? day,
  List<RoutineTemplate> routines = const [],
  TimeManagementService? service,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: const Color(0xFF141417),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => _AlarmClockEditor(
      clock: clock,
      initialTime: initialTime,
      day: day,
      routines: routines,
      service: service ?? TimeManagementService(),
    ),
  );
}

class _AlarmClockEditor extends StatefulWidget {
  final AlarmClock? clock;
  final TimeOfDay? initialTime;
  final DateTime? day;
  final List<RoutineTemplate> routines;
  final TimeManagementService service;

  const _AlarmClockEditor({
    this.clock,
    this.initialTime,
    this.day,
    required this.routines,
    required this.service,
  });

  @override
  State<_AlarmClockEditor> createState() => _AlarmClockEditorState();
}

class _AlarmClockEditorState extends State<_AlarmClockEditor> {
  static const _accent = Color(0xFFEF4444);

  late TimeOfDay _time =
      widget.clock?.time ?? widget.initialTime ?? const TimeOfDay(hour: 7, minute: 0);
  late final Set<int> _days = {...?widget.clock?.days};
  late final _label = TextEditingController(text: widget.clock?.label ?? '');
  late String _type = widget.clock?.alarmType ?? AlarmClock.typeAlarm;
  late String? _routineId = widget.clock?.routineTemplateId;
  bool _saving = false;

  @override
  void dispose() {
    _label.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _saving = true);
    try {
      await action();
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Sveglia non salvata: $e')));
    }
  }

  /// Day of a one-off alarm.
  DateTime get _ringOn {
    final now = DateTime.now();
    final day = widget.day ?? widget.clock?.ringOn;
    if (day != null &&
        DateTime(day.year, day.month, day.day, _time.hour, _time.minute).isAfter(now)) {
      return DateUtils.dateOnly(day);
    }
    return AlarmClock.nextDayFor(_time, now);
  }

  Future<void> _save() => _run(() async {
        final userId = widget.service.currentUserId;
        if (userId == null) throw StateError('accedi di nuovo');
        await widget.service.saveAlarmClock(
          AlarmClock(
            id: widget.clock?.id ?? '',
            userId: userId,
            routineTemplateId: _routineId,
            label: _label.text.trim(),
            time: _time,
            days: _days,
            ringOn: _days.isEmpty ? _ringOn : null,
            alarmType: _type,
          ),
        );
      });

  @override
  Widget build(BuildContext context) {
    final routineIds = widget.routines.map((r) => r.id).toSet();
    return Padding(
      padding: EdgeInsets.fromLTRB(
        24,
        20,
        24,
        MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    widget.clock == null ? 'Nuova sveglia' : 'Modifica sveglia',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                if (widget.clock != null)
                  IconButton(
                    key: const Key('delete_alarm_btn'),
                    tooltip: 'Elimina sveglia',
                    icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
                    onPressed: _saving
                        ? null
                        : () => _run(() => widget.service.deleteAlarmClock(widget.clock!.id)),
                  ),
              ],
            ),
            Center(
              child: TextButton(
                key: const Key('alarm_time_btn'),
                onPressed: () async {
                  final picked = await showTimePicker(context: context, initialTime: _time);
                  if (picked != null) setState(() => _time = picked);
                },
                child: Text(
                  formatTime(_time),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 64,
                    fontWeight: FontWeight.w300,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            WeekdayPicker(
              selected: _days,
              color: _accent,
              keyPrefix: 'alarm_day_',
              onToggle: (day) =>
                  setState(() => _days.contains(day) ? _days.remove(day) : _days.add(day)),
            ),
            const SizedBox(height: 8),
            Text(
              _days.isEmpty
                  ? 'Suona una volta: ${DateFormat('EEEE d MMMM', 'it_IT').format(_ringOn)}'
                  : 'Si ripete: ${describeDays(_days)}',
              style: const TextStyle(color: Colors.white54, fontSize: 12),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('alarm_label_field'),
              controller: _label,
              style: const TextStyle(color: Colors.white),
              decoration: const InputDecoration(
                labelText: 'Nome (opzionale)',
                labelStyle: TextStyle(color: Colors.white54),
              ),
            ),
            const SizedBox(height: 16),
            AlarmTypePicker(value: _type, onChanged: (t) => setState(() => _type = t)),
            if (widget.routines.isNotEmpty) ...[
              const SizedBox(height: 16),
              DropdownButtonFormField<String?>(
                value: routineIds.contains(_routineId) ? _routineId : null,
                isExpanded: true,
                dropdownColor: const Color(0xFF1E1E1E),
                style: const TextStyle(color: Colors.white, fontSize: 16),
                decoration: const InputDecoration(
                  labelText: 'Collega a una routine (opzionale)',
                  labelStyle: TextStyle(color: Colors.white54),
                ),
                items: [
                  const DropdownMenuItem(value: null, child: Text('Nessuna')),
                  for (final r in widget.routines)
                    DropdownMenuItem(
                      value: r.id,
                      child: Text(r.name, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (id) => setState(() => _routineId = id),
              ),
            ],
            const SizedBox(height: 24),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                key: const Key('save_alarm_btn'),
                onPressed: _saving ? null : _save,
                style: FilledButton.styleFrom(
                  backgroundColor: _accent,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                ),
                child: const Text('Salva sveglia', style: TextStyle(fontWeight: FontWeight.bold)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
