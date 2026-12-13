import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:solducci/features/time_management/services/day_agenda.dart';
import 'package:solducci/models/time_scenario.dart';

/// Month or week grid with what happens on each day. The period on screen is the
/// one containing [day]; the agenda of [day] itself is shown by the page.
class TimeCalendar extends StatelessWidget {
  final DateTime day;
  final List<AgendaItem> Function(DateTime day) agendaOf;
  final bool weekOnly;
  final Set<AgendaKind> hiddenKinds;
  final ValueChanged<DateTime> onDayChanged;
  final ValueChanged<bool> onWeekOnlyChanged;
  final ValueChanged<AgendaKind> onKindToggled;
  final ValueChanged<DateTime> onAdd;
  final VoidCallback onOpenSync;

  /// Long press on the filter of the phone events.
  final VoidCallback onPickCalendars;
  final bool isSynced;
  final Widget? trailing;

  /// Overridable in tests.
  final DateTime Function() clock;

  const TimeCalendar({
    super.key,
    required this.day,
    required this.agendaOf,
    this.weekOnly = false,
    this.hiddenKinds = const {},
    required this.onDayChanged,
    required this.onWeekOnlyChanged,
    required this.onKindToggled,
    required this.onAdd,
    required this.onOpenSync,
    required this.onPickCalendars,
    this.isSynced = false,
    this.trailing,
    this.clock = DateTime.now,
  });

  static const _accent = Color(0xFF6366F1);

  DateTime _monday(DateTime d) => DateTime(d.year, d.month, d.day - d.weekday + 1);

  List<DateTime> get _cells {
    final first = _monday(weekOnly ? day : DateTime(day.year, day.month));
    final int count;
    if (weekOnly) {
      count = 7;
    } else {
      final lead = DateTime(day.year, day.month).weekday - 1;
      count = ((lead + DateUtils.getDaysInMonth(day.year, day.month)) / 7).ceil() * 7;
    }
    return [
      for (int i = 0; i < count; i++) DateTime(first.year, first.month, first.day + i),
    ];
  }

  /// Opens the adjacent period on today, when inside it, or on its first day.
  void _shift(int direction) {
    final today = DateUtils.dateOnly(clock());
    final DateTime target;
    final bool hasToday;
    if (weekOnly) {
      final monday = _monday(day);
      target = DateTime(monday.year, monday.month, monday.day + 7 * direction);
      hasToday = _monday(today) == target;
    } else {
      target = DateTime(day.year, day.month + direction);
      hasToday = DateUtils.isSameMonth(today, target);
    }
    onDayChanged(hasToday ? today : target);
  }

  String get _title {
    if (!weekOnly) {
      return toBeginningOfSentenceCase(DateFormat('MMMM yyyy', 'it_IT').format(day));
    }
    final first = _monday(day);
    final last = DateTime(first.year, first.month, first.day + 6);
    final from = DateFormat(first.month == last.month ? 'd' : 'd MMM', 'it_IT').format(first);
    return '$from – ${DateFormat('d MMM yyyy', 'it_IT').format(last)}';
  }

  @override
  Widget build(BuildContext context) {
    final today = DateUtils.dateOnly(clock());
    final cells = _cells;
    final agendas = {for (final d in cells) d: agendaOf(d)};
    final kinds = {
      for (final items in agendas.values) ...items.map((i) => i.kind),
      // Always there when synced, or hidden calendars could not be brought back.
      if (isSynced) AgendaKind.external,
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            IconButton(
              key: const Key('calendar_prev'),
              tooltip: 'Periodo precedente',
              icon: const Icon(Icons.chevron_left, color: Colors.white70),
              onPressed: () => _shift(-1),
            ),
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  _title,
                  key: const Key('calendar_title'),
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                ),
              ),
            ),
            IconButton(
              key: const Key('calendar_next'),
              tooltip: 'Periodo successivo',
              icon: const Icon(Icons.chevron_right, color: Colors.white70),
              onPressed: () => _shift(1),
            ),
            if (trailing != null) trailing!,
          ],
        ),
        const SizedBox(height: 8),
        GestureDetector(
          key: const Key('calendar_grid'),
          onHorizontalDragEnd: (d) {
            final speed = d.primaryVelocity ?? 0;
            if (speed.abs() > 200) _shift(speed < 0 ? 1 : -1);
          },
          child: Container(
            padding: const EdgeInsets.fromLTRB(6, 10, 6, 6),
            decoration: BoxDecoration(
              color: const Color(0xFF18181B),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    for (final name in const ['L', 'M', 'M', 'G', 'V', 'S', 'D'])
                      Expanded(
                        child: Text(
                          name,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white38, fontSize: 12),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                for (int row = 0; row < cells.length; row += 7)
                  Row(
                    children: [
                      for (final d in cells.sublist(row, row + 7))
                        Expanded(child: _buildCell(d, agendas[d]!, today)),
                    ],
                  ),
              ],
            ),
          ),
        ),
        if (kinds.isNotEmpty) ...[
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final kind in AgendaKind.values.where(kinds.contains))
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: GestureDetector(
                      onLongPress: kind == AgendaKind.external ? onPickCalendars : null,
                      child: FilterChip(
                        key: Key('calendar_kind_${kind.name}'),
                        visualDensity: VisualDensity.compact,
                        showCheckmark: false,
                        avatar: Icon(kind.icon, size: 16, color: kind.color),
                        label: kind == AgendaKind.external
                            ? Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(kind.label),
                                  const SizedBox(width: 4),
                                  const Icon(Icons.tune, size: 14),
                                ],
                              )
                            : Text(kind.label),
                        selected: !hiddenKinds.contains(kind),
                        onSelected: (_) => onKindToggled(kind),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 4),
        Wrap(
          spacing: 8,
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            TextButton(
              key: const Key('calendar_today'),
              onPressed: day == today ? null : () => onDayChanged(today),
              child: const Text('Oggi'),
            ),
            TextButton(
              key: const Key('calendar_mode'),
              onPressed: () => onWeekOnlyChanged(!weekOnly),
              child: Text(weekOnly ? 'Mese' : 'Settimana'),
            ),
            TextButton.icon(
              key: const Key('calendar_sync'),
              onPressed: onOpenSync,
              icon: Icon(isSynced ? Icons.cloud_done_outlined : Icons.sync, size: 18),
              label: Text(isSynced ? 'Calendari' : 'Sincronizza'),
            ),
            FilledButton.tonalIcon(
              key: const Key('calendar_add'),
              onPressed: () => onAdd(day),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Aggiungi'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildCell(DateTime d, List<AgendaItem> all, DateTime today) {
    final items = all.where((i) => !hiddenKinds.contains(i.kind)).toList();
    final selected = d == day;
    final isToday = d == today;
    final outside = !weekOnly && d.month != day.month;
    // Programmes first: they matter more than what repeats every day.
    final colors = <Color>{
      for (final i in items.where((i) => i.source is TimeScenario)) i.color,
      for (final i in items) i.color,
    };
    return Semantics(
      button: true,
      selected: selected,
      label: '${DateFormat('EEEE d MMMM', 'it_IT').format(d)}, ${items.length} impegni',
      excludeSemantics: true,
      child: InkWell(
        key: Key('calendar_day_${d.month}_${d.day}'),
        borderRadius: BorderRadius.circular(12),
        onTap: () => onDayChanged(d),
        onLongPress: () => onAdd(d),
        child: Container(
          height: 50,
          margin: const EdgeInsets.all(1.5),
          decoration: BoxDecoration(
            color: selected ? _accent : null,
            borderRadius: BorderRadius.circular(12),
            border: isToday && !selected ? Border.all(color: _accent, width: 1.5) : null,
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                '${d.day}',
                style: TextStyle(
                  color: outside && !selected ? Colors.white24 : Colors.white,
                  fontWeight: isToday || selected ? FontWeight.bold : FontWeight.normal,
                ),
              ),
              const SizedBox(height: 4),
              SizedBox(
                height: 6,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (final color in colors.take(4))
                      Container(
                        width: 6,
                        height: 6,
                        margin: const EdgeInsets.symmetric(horizontal: 1),
                        decoration: BoxDecoration(
                          color: color.withOpacity(outside ? 0.4 : 1),
                          shape: BoxShape.circle,
                          border: selected ? Border.all(color: Colors.white, width: 0.8) : null,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
