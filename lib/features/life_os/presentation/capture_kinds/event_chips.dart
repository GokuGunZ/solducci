import 'package:flutter/material.dart';
import 'package:solducci/features/life_os/domain/capture/capture_dates.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/capture_kind.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/event_choices.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/recipes/event_recipe.dart';
import 'package:solducci/features/life_os/external_capture/capture_controller.dart';
import 'package:solducci/features/life_os/presentation/capture_kinds/capture_chip.dart';

/// When an event is, and where.
class EventChips extends StatefulWidget {
  final CaptureController controller;
  final EventReading reading;

  /// After trying to send without knowing when.
  final bool needed;
  final ValueChanged<DateTime> onDay;

  /// In minutes from midnight.
  final ValueChanged<int> onTime;

  /// "It is ordinary text".
  final ValueChanged<String> onIgnore;

  /// After a sheet, which takes the keyboard away.
  final VoidCallback onBack;

  const EventChips({
    super.key,
    required this.controller,
    required this.reading,
    required this.needed,
    required this.onDay,
    required this.onTime,
    required this.onIgnore,
    required this.onBack,
  });

  @override
  State<EventChips> createState() => _EventChipsState();
}

class _EventChipsState extends State<EventChips> {
  static final _color = CaptureKind.event.color;
  bool _choosingDay = false;

  EventChoices get _choices => widget.controller.entity.event;
  EventReading get _reading => widget.reading;

  void _choose(EventChoices choices) => widget.controller.chooseForEvent(choices);

  void _chooseDay(DateTime day) {
    setState(() => _choosingDay = false);
    widget.onDay(day);
  }

  Future<void> _pickDay() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final current = _reading.day;
    final day = await showDatePicker(
      context: context,
      initialDate: current == null || current.isBefore(today) ? today : current,
      firstDate: DateTime(now.year - 1, now.month, now.day),
      lastDate: DateTime(now.year + 20),
    );
    if (!mounted) return;
    if (day != null) _chooseDay(day);
    widget.onBack();
  }

  Future<void> _pickTime() async {
    final current = _reading.time;
    final time = await showTimePicker(
      context: context,
      initialTime: current == null
          ? TimeOfDay(hour: (TimeOfDay.now().hour + 1) % 24, minute: 0)
          : TimeOfDay(hour: current ~/ 60, minute: current % 60),
    );
    if (!mounted) return;
    if (time != null) widget.onTime(time.hour * 60 + time.minute);
    widget.onBack();
  }

  Future<void> _pickLocation() async {
    final location = await showDialog<String>(
      context: context,
      builder: (_) => _LocationDialog(initial: _choices.location ?? ''),
    );
    if (!mounted) return;
    if (location != null) {
      _choose(_choices.copyWith(location: () => location.isEmpty ? null : location));
    }
    widget.onBack();
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        key: ValueKey('event_chips_$_choosingDay'),
        scrollDirection: Axis.horizontal,
        child: Row(spacing: 8, children: _choosingDay ? _buildDays() : _buildChips()),
      );

  List<Widget> _buildChips() {
    final day = _reading.day;
    final time = _reading.time;
    final dayWritten = _reading.writtenDay;
    final timeWritten = _reading.writtenTime;
    final dayLabel = day == null ? 'Giorno' : CaptureDates.label(day, DateTime.now());
    final end = _reading.endTime;
    final timeLabel = time == null
        ? 'Ora'
        : '${EventRecipe.clock(time)}${end == null ? '' : '–${EventRecipe.clock(end)}'}';
    final location = _choices.location;
    CaptureChipState missing() => widget.needed ? CaptureChipState.needed : CaptureChipState.empty;
    return [
      CaptureChip(
        key: const Key('event_day_chip'),
        icon: Icons.event_rounded,
        label: dayLabel,
        description: day == null
            ? 'Giorno, vuoto. Tocca per scegliere'
            : 'Giorno: $dayLabel. Tocca per cambiare',
        state: day == null
            ? missing()
            : dayWritten == null && _choices.day == null
                ? CaptureChipState.preset
                : CaptureChipState.filled,
        color: _color,
        onTap: () => setState(() => _choosingDay = true),
        onRemove: dayWritten != null
            ? () => widget.onIgnore(dayWritten.raw)
            : _choices.day != null
                ? () => _choose(_choices.copyWith(day: () => null))
                : null,
        removeTooltip:
            dayWritten != null ? 'Non è il giorno: ${dayWritten.raw}' : 'Togli il giorno',
      ),
      CaptureChip(
        key: const Key('event_time_chip'),
        icon: Icons.schedule_rounded,
        label: timeLabel,
        description: time == null
            ? 'Ora, vuota. Tocca per scegliere'
            : 'Ora: $timeLabel. Tocca per cambiare',
        state: time == null ? missing() : CaptureChipState.filled,
        color: _color,
        onTap: _pickTime,
        onRemove: timeWritten != null
            ? () => widget.onIgnore(timeWritten.raw)
            : _choices.time != null
                ? () => _choose(_choices.copyWith(time: () => null))
                : null,
        removeTooltip: timeWritten != null ? 'Non è l\'ora: ${timeWritten.raw}' : 'Togli l\'ora',
      ),
      CaptureChip(
        key: const Key('event_place_chip'),
        icon: Icons.place_outlined,
        label: location ?? 'Luogo',
        description: location == null
            ? 'Luogo, nessuno. Tocca per scrivere'
            : 'Luogo: $location. Tocca per cambiare',
        state: location == null ? CaptureChipState.empty : CaptureChipState.filled,
        color: _color,
        onTap: _pickLocation,
        onRemove: location == null ? null : () => _choose(_choices.copyWith(location: () => null)),
        removeTooltip: 'Togli il luogo',
      ),
    ];
  }

  List<Widget> _buildDays() {
    final now = DateTime.now();
    DateTime after(int days) => DateTime(now.year, now.month, now.day + days);
    Widget option(String label, IconData icon, VoidCallback onTap) => CaptureChip(
          icon: icon,
          label: label,
          description: label,
          state: CaptureChipState.preset,
          color: _color,
          onTap: onTap,
        );
    return [
      IconButton(
        onPressed: () => setState(() => _choosingDay = false),
        tooltip: 'Indietro',
        icon: const Icon(Icons.chevron_left_rounded, color: Colors.white),
        style: IconButton.styleFrom(backgroundColor: const Color(0xFF18181B)),
        constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
        padding: EdgeInsets.zero,
      ),
      option('Oggi', Icons.today_rounded, () => _chooseDay(after(0))),
      option('Domani', Icons.event_rounded, () => _chooseDay(after(1))),
      option('Altro giorno', Icons.calendar_month_rounded, _pickDay),
    ];
  }
}

class _LocationDialog extends StatefulWidget {
  final String initial;
  const _LocationDialog({required this.initial});

  @override
  State<_LocationDialog> createState() => _LocationDialogState();
}

class _LocationDialogState extends State<_LocationDialog> {
  late final _text = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _done() => Navigator.pop(context, _text.text.trim());

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Luogo'),
        content: TextField(
          key: const Key('event_place_field'),
          controller: _text,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _done(),
          decoration: const InputDecoration(hintText: 'Indirizzo o nome del posto'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annulla')),
          TextButton(onPressed: _done, child: const Text('Ok')),
        ],
      );
}
