import 'package:flutter/material.dart';
import 'package:solducci/models/alarm_clock.dart';
import 'package:solducci/models/routine.dart';

/// One moment of the week: ISO weekday (1 = Monday .. 7 = Sunday) and time.
typedef RoutineSlot = ({int day, TimeOfDay time});

/// An alarm being edited, before it becomes a [RoutineAlarm].
typedef RoutineAlarmDraft = ({
  RoutineTrigger trigger,
  int offset,
  String label,
  String type,
});

const _card = Color(0xFF1E1E22);

int _minutes(TimeOfDay t) => t.hour * 60 + t.minute;

String formatTime(TimeOfDay t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

String describeDays(Set<int> days) {
  const names = ['Lun', 'Mar', 'Mer', 'Gio', 'Ven', 'Sab', 'Dom'];
  if (days.length == 7) return 'Tutti i giorni';
  if (days.length == 5 && !days.contains(6) && !days.contains(7)) return 'Lun - Ven';
  if (days.length == 2 && days.contains(6) && days.contains(7)) return 'Weekend';
  return (days.toList()..sort()).map((d) => names[d - 1]).join(', ');
}

/// Compact description of a week, e.g. "07:30 · Lun - Ven".
String describeSlots(Iterable<RoutineSlot> slots) {
  if (slots.isEmpty) return 'Nessun orario';
  final byTimes = <String, Set<int>>{};
  for (int day = 1; day <= 7; day++) {
    final times = slots.where((s) => s.day == day).map((s) => _minutes(s.time)).toSet().toList()
      ..sort();
    if (times.isEmpty) continue;
    final label =
        times.map((m) => formatTime(TimeOfDay(hour: m ~/ 60, minute: m % 60))).join(', ');
    byTimes.putIfAbsent(label, () => {}).add(day);
  }
  return byTimes.entries.map((e) => '${e.key} · ${describeDays(e.value)}').join('\n');
}

class WeekdayPicker extends StatelessWidget {
  final Set<int> selected;
  final Color color;
  final String keyPrefix;
  final ValueChanged<int> onToggle;

  const WeekdayPicker({
    super.key,
    required this.selected,
    required this.color,
    required this.onToggle,
    this.keyPrefix = 'routine_day_',
  });

  static const initials = ['L', 'M', 'M', 'G', 'V', 'S', 'D'];
  static const names = [
    'Lunedì', 'Martedì', 'Mercoledì', 'Giovedì', 'Venerdì', 'Sabato', 'Domenica', //
  ];

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        for (int day = 1; day <= 7; day++)
          Semantics(
            button: true,
            selected: selected.contains(day),
            label: names[day - 1],
            excludeSemantics: true,
            child: GestureDetector(
              key: Key('$keyPrefix$day'),
              onTap: () => onToggle(day),
              child: Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: selected.contains(day) ? color : _card,
                ),
                child: Text(
                  initials[day - 1],
                  style: TextStyle(
                    color: selected.contains(day) ? Colors.white : Colors.white54,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class AlarmTypePicker extends StatelessWidget {
  final String value;
  final ValueChanged<String> onChanged;

  const AlarmTypePicker({super.key, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final (type, label, icon, color) in const [
          (AlarmClock.typeAlarm, 'Sveglia', Icons.alarm, Color(0xFFEF4444)),
          (
            AlarmClock.typeNotification,
            'Solo notifica',
            Icons.notifications_none,
            Color(0xFF3B82F6)
          ),
        ])
          ChoiceChip(
            key: Key('alarm_type_$type'),
            avatar: Icon(icon, size: 18, color: Colors.white),
            showCheckmark: false,
            label: Text(label, style: const TextStyle(color: Colors.white)),
            selected: value == type,
            selectedColor: color,
            backgroundColor: _card,
            onSelected: (_) => onChanged(type),
          ),
      ],
    );
  }
}

/// When the routine happens. "Semplice": one time on several days.
/// "Dettagliata": each day has its own times, as many as needed.
class RoutineScheduleEditor extends StatefulWidget {
  final List<RoutineSlot> slots;
  final ValueChanged<List<RoutineSlot>> onChanged;
  final Color color;

  const RoutineScheduleEditor({
    super.key,
    required this.slots,
    required this.onChanged,
    this.color = const Color(0xFF8B5CF6),
  });

  /// True when [slots] fits the simple mode (same single time every day).
  static bool isSimple(List<RoutineSlot> slots) =>
      slots.map((s) => _minutes(s.time)).toSet().length <= 1;

  @override
  State<RoutineScheduleEditor> createState() => _RoutineScheduleEditorState();
}

class _RoutineScheduleEditorState extends State<RoutineScheduleEditor> {
  late bool _detailed = !RoutineScheduleEditor.isSimple(widget.slots);

  /// Kept so that peeking at the simple mode does not lose the detailed week.
  List<RoutineSlot>? _detailedBackup;

  /// Remembered while no day is selected in simple mode.
  late TimeOfDay _simpleTime = widget.slots.isEmpty
      ? const TimeOfDay(hour: 8, minute: 0)
      : widget.slots.first.time;

  Set<int> get _days => widget.slots.map((s) => s.day).toSet();

  void _emit(Iterable<RoutineSlot> slots) {
    final unique = <int, RoutineSlot>{
      for (final s in slots) s.day * 1440 + _minutes(s.time): s,
    };
    widget.onChanged((unique.keys.toList()..sort()).map((k) => unique[k]!).toList());
  }

  void _setMode(bool detailed) {
    if (detailed == _detailed) return;
    setState(() => _detailed = detailed);
    if (detailed) {
      final backup = _detailedBackup;
      if (backup != null) _emit(backup);
      return;
    }
    _detailedBackup = List.of(widget.slots);
    if (widget.slots.isNotEmpty) _simpleTime = widget.slots.first.time;
    _emit(_days.map((d) => (day: d, time: _simpleTime)));
  }

  void _emitSimple(Iterable<RoutineSlot> slots) {
    _detailedBackup = null;
    _emit(slots);
  }

  Future<TimeOfDay?> _pick(TimeOfDay initial) =>
      showTimePicker(context: context, initialTime: initial);

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Quando',
                style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
            SegmentedButton<bool>(
              key: const Key('routine_schedule_mode'),
              showSelectedIcon: false,
              style: const ButtonStyle(visualDensity: VisualDensity.compact),
              segments: const [
                ButtonSegment(value: false, label: Text('Semplice')),
                ButtonSegment(value: true, label: Text('Dettagliata')),
              ],
              selected: {_detailed},
              onSelectionChanged: (s) => _setMode(s.first),
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (_detailed) ..._buildDetailed() else ..._buildSimple(),
      ],
    );
  }

  List<Widget> _buildSimple() {
    return [
      InkWell(
        key: const Key('routine_simple_time'),
        borderRadius: BorderRadius.circular(16),
        onTap: () async {
          final t = await _pick(_simpleTime);
          if (t == null) return;
          setState(() => _simpleTime = t);
          _emitSimple(_days.map((d) => (day: d, time: t)));
        },
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: const Color(0xFF141417),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: widget.color.withOpacity(0.5)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('Orario', style: TextStyle(color: Colors.white70, fontSize: 16)),
              Text(
                formatTime(_simpleTime),
                style: TextStyle(
                  color: widget.color,
                  fontSize: 24,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 16),
      WeekdayPicker(
        selected: _days,
        color: widget.color,
        onToggle: (day) {
          final days = _days;
          days.contains(day) ? days.remove(day) : days.add(day);
          _emitSimple(days.map((d) => (day: d, time: _simpleTime)));
        },
      ),
      const SizedBox(height: 10),
      Wrap(
        spacing: 8,
        children: [
          for (final (label, days) in const [
            ('Ogni giorno', [1, 2, 3, 4, 5, 6, 7]),
            ('Lun - Ven', [1, 2, 3, 4, 5]),
            ('Weekend', [6, 7]),
          ])
            ActionChip(
              label: Text(label, style: const TextStyle(color: Colors.white70, fontSize: 12)),
              backgroundColor: _card,
              onPressed: () => _emitSimple(days.map((d) => (day: d, time: _simpleTime))),
            ),
        ],
      ),
    ];
  }

  List<Widget> _buildDetailed() {
    return [
      for (int day = 1; day <= 7; day++)
        Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.fromLTRB(14, 6, 4, 6),
          decoration: BoxDecoration(
            color: const Color(0xFF141417),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 44,
                child: Text(
                  WeekdayPicker.names[day - 1].substring(0, 3),
                  style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.bold),
                ),
              ),
              Expanded(child: _buildDayTimes(day)),
              if (_days.contains(day))
                IconButton(
                  key: Key('routine_copy_day_$day'),
                  tooltip: 'Copia su tutti i giorni',
                  icon: const Icon(Icons.copy_all, size: 18, color: Colors.white38),
                  onPressed: () {
                    final times = widget.slots.where((s) => s.day == day).toList();
                    _emit([
                      for (int d = 1; d <= 7; d++)
                        for (final s in times) (day: d, time: s.time),
                    ]);
                  },
                ),
              IconButton(
                key: Key('routine_add_time_$day'),
                tooltip: 'Aggiungi orario',
                icon: Icon(Icons.add_circle_outline, color: widget.color),
                onPressed: () async {
                  final t = await _pick(_simpleTime);
                  if (t != null) _emit([...widget.slots, (day: day, time: t)]);
                },
              ),
            ],
          ),
        ),
    ];
  }

  Widget _buildDayTimes(int day) {
    final slots = widget.slots.where((s) => s.day == day).toList();
    if (slots.isEmpty) return const Text('—', style: TextStyle(color: Colors.white24));
    return Wrap(
      spacing: 6,
      children: [
        for (final slot in slots)
          InputChip(
            key: Key('routine_slot_${day}_${formatTime(slot.time)}'),
            label: Text(formatTime(slot.time), style: const TextStyle(color: Colors.white)),
            backgroundColor: widget.color.withOpacity(0.25),
            deleteIconColor: Colors.white54,
            deleteButtonTooltipMessage: 'Rimuovi orario',
            onPressed: () async {
              final t = await _pick(slot.time);
              if (t == null) return;
              _emit([
                for (final s in widget.slots)
                  if (s != slot) s,
                (day: day, time: t),
              ]);
            },
            onDeleted: () => _emit(widget.slots.where((s) => s != slot)),
          ),
      ],
    );
  }
}

/// Alarms attached to the routine: they mark its start, its end or a moment in
/// between, and follow its schedule.
class RoutineAlarmsEditor extends StatelessWidget {
  final List<RoutineAlarmDraft> alarms;
  final ValueChanged<List<RoutineAlarmDraft>> onAlarmsChanged;
  final int? durationMinutes;
  final ValueChanged<int?> onDurationChanged;

  /// Used to show the resulting clock time when the routine has a single time.
  final List<RoutineSlot> slots;
  final Color color;

  const RoutineAlarmsEditor({
    super.key,
    required this.alarms,
    required this.onAlarmsChanged,
    required this.durationMinutes,
    required this.onDurationChanged,
    required this.slots,
    this.color = const Color(0xFF8B5CF6),
  });

  static String describe(RoutineAlarmDraft a) {
    final n = a.offset.abs();
    return switch (a.trigger) {
      RoutineTrigger.ping when a.offset >= 0 => "$n min dopo l'inizio",
      RoutineTrigger.end when a.offset == 0 => 'Alla fine',
      RoutineTrigger.end => '$n min ${a.offset < 0 ? 'prima della' : 'dopo la'} fine',
      _ when a.offset == 0 => "All'inizio",
      _ => "$n min ${a.offset < 0 ? "prima dell'" : "dopo l'"}inizio",
    };
  }

  int _fromStart(RoutineAlarmDraft a) =>
      a.offset + (a.trigger == RoutineTrigger.end ? (durationMinutes ?? 0) : 0);

  Future<void> _add(BuildContext context) async {
    final draft = await showModalBottomSheet<RoutineAlarmDraft>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: const Color(0xFF141417),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _AddRoutineAlarmSheet(hasDuration: durationMinutes != null, color: color),
    );
    if (draft == null) return;
    onAlarmsChanged(
      [...alarms, draft]..sort((a, b) => _fromStart(a).compareTo(_fromStart(b))),
    );
  }

  @override
  Widget build(BuildContext context) {
    final singleTime = RoutineScheduleEditor.isSimple(slots) && slots.isNotEmpty
        ? slots.first.time
        : null;
    final durations = {null, 5, 10, 15, 20, 30, 45, 60, 90, 120, durationMinutes}.toList()
      ..sort((a, b) => (a ?? 0).compareTo(b ?? 0));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text('Durata', style: TextStyle(color: Colors.white70, fontSize: 16)),
            ),
            DropdownButton<int?>(
              key: const Key('routine_duration'),
              value: durationMinutes,
              dropdownColor: _card,
              underline: const SizedBox.shrink(),
              style: const TextStyle(color: Colors.white, fontSize: 16),
              items: [
                for (final d in durations)
                  DropdownMenuItem(
                    value: d,
                    child: Text(d == null ? 'Non impostata' : '$d min'),
                  ),
              ],
              onChanged: onDurationChanged,
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            const Expanded(
              child: Text(
                'Sveglie della routine',
                style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
            IconButton(
              key: const Key('routine_add_alarm_btn'),
              tooltip: 'Aggiungi sveglia',
              icon: Icon(Icons.add_circle, color: color),
              onPressed: () => _add(context),
            ),
          ],
        ),
        if (alarms.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 4),
            child: Text(
              "Nessuna: aggiungine una per l'inizio, la fine o un momento intermedio.",
              style: TextStyle(color: Colors.white38, fontSize: 13),
            ),
          ),
        for (final alarm in alarms) _buildAlarm(alarm, singleTime),
      ],
    );
  }

  Widget _buildAlarm(RoutineAlarmDraft alarm, TimeOfDay? singleTime) {
    final isAlarm = alarm.type == AlarmClock.typeAlarm;
    final tint = isAlarm ? const Color(0xFFEF4444) : const Color(0xFF3B82F6);
    final at = singleTime == null ? null : (_minutes(singleTime) + _fromStart(alarm)) % 1440;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(14, 8, 4, 8),
      decoration: BoxDecoration(
        color: const Color(0xFF141417),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: tint.withOpacity(0.3)),
      ),
      child: Row(
        children: [
          Icon(isAlarm ? Icons.alarm : Icons.notifications_none, color: tint, size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  alarm.label,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                ),
                Text(
                  describe(alarm),
                  style: const TextStyle(color: Colors.white54, fontSize: 12),
                ),
              ],
            ),
          ),
          if (at != null)
            Text(
              formatTime(TimeOfDay(hour: at ~/ 60, minute: at % 60)),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
            ),
          IconButton(
            tooltip: 'Rimuovi sveglia',
            icon: const Icon(Icons.close, color: Colors.white38, size: 18),
            onPressed: () {
              // Identical drafts are equal records: drop only one of them.
              onAlarmsChanged(List.of(alarms)..remove(alarm));
            },
          ),
        ],
      ),
    );
  }
}

class _AddRoutineAlarmSheet extends StatefulWidget {
  final bool hasDuration;
  final Color color;

  const _AddRoutineAlarmSheet({required this.hasDuration, required this.color});

  @override
  State<_AddRoutineAlarmSheet> createState() => _AddRoutineAlarmSheetState();
}

class _AddRoutineAlarmSheetState extends State<_AddRoutineAlarmSheet> {
  RoutineTrigger _trigger = RoutineTrigger.start;
  int _offset = 0;
  String _type = AlarmClock.typeAlarm;
  final _label = TextEditingController();

  @override
  void dispose() {
    _label.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isPing = _trigger == RoutineTrigger.ping;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        24,
        24,
        24,
        MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Sveglia della routine',
              style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              children: [
                for (final t in RoutineTrigger.values)
                  ChoiceChip(
                    key: Key('routine_trigger_${t.name}'),
                    avatar: Icon(t.icon, size: 18, color: Colors.white),
                    showCheckmark: false,
                    label: Text(t.label, style: const TextStyle(color: Colors.white)),
                    selected: _trigger == t,
                    selectedColor: widget.color,
                    backgroundColor: _card,
                    onSelected: (_) => setState(() {
                      _trigger = t;
                      _offset = t == RoutineTrigger.ping ? 10 : 0;
                    }),
                  ),
              ],
            ),
            if (_trigger == RoutineTrigger.end && !widget.hasDuration)
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: Text(
                  'Per usare la fine imposta prima la durata della routine.',
                  style: TextStyle(color: Colors.orangeAccent, fontSize: 13),
                ),
              ),
            const SizedBox(height: 16),
            Text(
              RoutineAlarmsEditor.describe(
                (trigger: _trigger, offset: _offset, label: '', type: _type),
              ),
              key: const Key('routine_alarm_offset_label'),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            Slider(
              key: const Key('routine_alarm_offset'),
              value: _offset.toDouble(),
              min: isPing ? 5 : -120,
              max: isPing ? 180 : 60,
              divisions: isPing ? 35 : 36,
              activeColor: widget.color,
              onChanged: (v) => setState(() => _offset = v.round()),
            ),
            TextField(
              key: const Key('routine_alarm_label'),
              controller: _label,
              style: const TextStyle(color: Colors.white),
              decoration: const InputDecoration(
                labelText: 'Etichetta (es. Prepara borsa)',
                labelStyle: TextStyle(color: Colors.white54),
              ),
            ),
            const SizedBox(height: 18),
            AlarmTypePicker(value: _type, onChanged: (t) => setState(() => _type = t)),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                key: const Key('routine_alarm_confirm'),
                style: FilledButton.styleFrom(
                  backgroundColor: widget.color,
                  foregroundColor: Colors.white,
                ),
                onPressed: _trigger == RoutineTrigger.end && !widget.hasDuration
                    ? null
                    : () {
                        final label = _label.text.trim();
                        Navigator.pop<RoutineAlarmDraft>(context, (
                          trigger: _trigger,
                          offset: _offset,
                          label: label.isEmpty ? _trigger.label : label,
                          type: _type,
                        ));
                      },
                child: const Text('Aggiungi'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
