import 'package:flutter/material.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/capture_kind.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/task_choices.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/text_readers/task_reader.dart';
import 'package:solducci/features/life_os/external_capture/capture_controller.dart';
import 'package:solducci/features/life_os/presentation/capture_kinds/capture_chip.dart';
import 'package:solducci/models/task.dart';

enum _Choosing { due, priority }

/// What can be said about the tasks being written: how many they are, their
/// list, by when and how urgent. Choosing happens in the same row, so that the
/// keyboard stays open.
class TaskChips extends StatefulWidget {
  final CaptureController controller;

  /// The tasks read in the text.
  final List<TaskLine> lines;
  final Widget listChip;
  final ValueChanged<DateTime?> onDue;

  /// "It is ordinary text".
  final ValueChanged<String> onIgnore;
  final VoidCallback onBack;

  const TaskChips({
    super.key,
    required this.controller,
    required this.lines,
    required this.listChip,
    required this.onDue,
    required this.onIgnore,
    required this.onBack,
  });

  static String dayLabel(DateTime day) {
    final now = DateTime.now();
    if (day == DateTime(now.year, now.month, now.day)) return 'Oggi';
    if (day == DateTime(now.year, now.month, now.day + 1)) return 'Domani';
    const names = ['lun', 'mar', 'mer', 'gio', 'ven', 'sab', 'dom'];
    return '${names[day.weekday - 1]} ${day.day}/${day.month}'
        '${day.year == now.year ? '' : '/${day.year}'}';
  }

  @override
  State<TaskChips> createState() => _TaskChipsState();
}

class _TaskChipsState extends State<TaskChips> {
  static final _color = CaptureKind.task.color;
  _Choosing? _choosing;

  TaskChoices get _choices => widget.controller.entity.task;

  void _choose(TaskChoices choices) {
    setState(() => _choosing = null);
    widget.controller.chooseForTask(choices);
    widget.onBack();
  }

  void _chooseDue(DateTime day) {
    setState(() => _choosing = null);
    widget.onDue(day);
    widget.onBack();
  }

  Future<void> _pickDue() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final due = _choices.due;
    final day = await showDatePicker(
      context: context,
      initialDate: due == null || due.isBefore(today) ? today : due,
      firstDate: today,
      lastDate: DateTime(now.year + 20),
    );
    if (!mounted) return;
    day == null ? widget.onBack() : _chooseDue(day);
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      // Choosing starts from the first option
      key: ValueKey(_choosing ?? 'capture_chips'),
      scrollDirection: Axis.horizontal,
      child: Row(
        spacing: 8,
        children: switch (_choosing) {
          null => _buildChips(),
          _Choosing.due => _buildDays(),
          _Choosing.priority => _buildPriorities(),
        },
      ),
    );
  }

  List<Widget> _buildChips() {
    final lines = widget.lines;
    final inside = lines.where((line) => line.parent != null).length;
    final written = [
      for (final line in lines)
        if (line.due case final due?) due
    ];
    final priority = _choices.priority;
    return [
      if (lines.length > 1)
        CaptureChip(
          key: const Key('task_count_chip'),
          icon: Icons.checklist_rounded,
          label: '${lines.length} task${inside == 0 ? '' : ', $inside dentro altre'}',
          description: '${lines.length} task, una per riga'
              '${inside == 0 ? '' : ', di cui $inside dentro altre'}',
          state: CaptureChipState.filled,
          color: _color,
        ),
      widget.listChip,
      if (written.length > 1)
        CaptureChip(
          key: const Key('due_chip'),
          icon: Icons.event_rounded,
          label: '${written.length} scadenze',
          description: '${written.length} scadenze scritte nel testo',
          state: CaptureChipState.filled,
          color: _color,
        )
      else if (written.length == 1)
        _buildDue(written.single.day, () => widget.onIgnore(written.single.raw),
            'Fa parte del testo: ${written.single.raw}')
      else if (_choices.due case final due?)
        _buildDue(due, () => _choose(_choices.copyWith(due: () => null)), 'Togli la scadenza')
      else
        CaptureChip(
          key: const Key('due_chip'),
          icon: Icons.event_rounded,
          label: 'Scadenza',
          description: 'Scadenza, nessuna. Tocca per scegliere',
          state: CaptureChipState.empty,
          color: _color,
          onTap: () => setState(() => _choosing = _Choosing.due),
        ),
      CaptureChip(
        key: const Key('priority_chip'),
        icon: Icons.flag_outlined,
        label: priority?.label ?? 'Priorità',
        description: 'Priorità ${priority?.label ?? 'nessuna'}. Tocca per scegliere',
        state: priority == null ? CaptureChipState.empty : CaptureChipState.filled,
        color: priority?.color ?? _color,
        onTap: () => setState(() => _choosing = _Choosing.priority),
        onRemove: priority == null ? null : () => _choose(_choices.copyWith(priority: () => null)),
        removeTooltip: 'Togli la priorità',
      ),
    ];
  }

  Widget _buildDue(DateTime day, VoidCallback onRemove, String tooltip) {
    final label = TaskChips.dayLabel(day);
    return CaptureChip(
      key: const Key('due_chip'),
      icon: Icons.event_rounded,
      label: label,
      description: 'Scadenza $label. Tocca per cambiare',
      state: CaptureChipState.filled,
      color: _color,
      onTap: () => setState(() => _choosing = _Choosing.due),
      onRemove: onRemove,
      removeTooltip: tooltip,
    );
  }

  List<Widget> _buildDays() {
    final now = DateTime.now();
    DateTime after(int days) => DateTime(now.year, now.month, now.day + days);
    final monday = after(8 - now.weekday);
    return [
      _buildBack(),
      _option('Oggi', Icons.today_rounded, () => _chooseDue(after(0))),
      _option('Domani', Icons.event_rounded, () => _chooseDue(after(1))),
      if (monday != after(1)) _option('Lunedì', Icons.event_rounded, () => _chooseDue(monday)),
      _option('Altro giorno', Icons.calendar_month_rounded, _pickDue),
    ];
  }

  List<Widget> _buildPriorities() => [
        _buildBack(),
        for (final priority in TaskPriority.values.reversed)
          CaptureChip(
            icon: Icons.flag_outlined,
            label: priority.label,
            description: 'Priorità ${priority.label}',
            state:
                priority == _choices.priority ? CaptureChipState.filled : CaptureChipState.preset,
            color: priority.color,
            onTap: () => _choose(_choices.copyWith(priority: () => priority)),
          ),
      ];

  Widget _option(String label, IconData icon, VoidCallback onTap) => CaptureChip(
        icon: icon,
        label: label,
        description: label,
        state: CaptureChipState.preset,
        color: _color,
        onTap: onTap,
      );

  Widget _buildBack() => IconButton(
        onPressed: () => setState(() => _choosing = null),
        tooltip: 'Indietro',
        icon: const Icon(Icons.arrow_back_rounded, size: 18, color: Colors.white70),
        constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
        padding: EdgeInsets.zero,
      );
}
