import 'dart:async';
import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:solducci/features/time_management/services/day_agenda.dart';
import 'package:solducci/features/time_management/widgets/routine_editor_sections.dart';

/// 24-hour clock of a day: shows the current time, the commitments around the
/// dial, and lets the user move through them.
///
/// - arrows: previous / next commitment, continuing on the adjacent day;
/// - tap on a marker: that commitment;
/// - drag along the dial: any free moment, to set an alarm there;
/// - "Adesso": back to the live time.
class DayClock extends StatefulWidget {
  final DateTime day;
  final List<AgendaItem> items;

  /// False while [items] still belong to another day.
  final bool isReady;
  final ValueChanged<DateTime> onDayChanged;
  final ValueChanged<AgendaItem> onOpen;
  final ValueChanged<AgendaItem> onToggleDone;
  final ValueChanged<TimeOfDay> onCreateAlarm;

  /// Shown at the end of the day bar.
  final Widget? trailing;

  /// Overridable in tests.
  final DateTime Function() clock;

  const DayClock({
    super.key,
    required this.day,
    required this.items,
    this.isReady = true,
    required this.onDayChanged,
    required this.onOpen,
    required this.onToggleDone,
    required this.onCreateAlarm,
    this.trailing,
    this.clock = DateTime.now,
  });

  @override
  State<DayClock> createState() => _DayClockState();
}

enum _Pending { first, last }

class _DayClockState extends State<DayClock> with WidgetsBindingObserver {
  static const _nowColor = Color(0xFF38BDF8);

  late DateTime _now = widget.clock();
  late final Timer _ticker;

  /// Selected commitment; null = live time or free moment.
  String? _selectedId;

  /// Minute of the day reached by dragging the hand.
  int? _scrubbed;

  /// Commitment to select once the adjacent day has loaded.
  _Pending? _pending;

  bool get _isToday => DateUtils.isSameDay(widget.day, _now);
  List<AgendaItem> get _timed =>
      widget.items.where((i) => i.start != null).toList(growable: false);
  AgendaItem? get _selected =>
      widget.items.where((i) => i.id == _selectedId).firstOrNull;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ticker = Timer.periodic(const Duration(seconds: 5), (_) => _tick());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _tick();
  }

  void _tick() {
    final before = _now;
    final now = widget.clock();
    if (now.minute == before.minute && DateUtils.isSameDay(now, before)) return;
    final wasToday = _isToday;
    setState(() => _now = now);
    // Midnight: keep following today unless the user is looking elsewhere.
    if (wasToday && !_isToday) widget.onDayChanged(DateUtils.dateOnly(now));
  }

  @override
  void didUpdateWidget(DayClock old) {
    super.didUpdateWidget(old);
    final pending = _pending;
    if (pending != null && widget.isReady) {
      _pending = null;
      final timed = _timed;
      if (timed.isNotEmpty) {
        _selectedId = (pending == _Pending.first ? timed.first : timed.last).id;
      }
    }
  }

  void _select(AgendaItem item) {
    HapticFeedback.selectionClick();
    setState(() {
      _selectedId = item.id;
      _scrubbed = null;
    });
  }

  void _goToNow() {
    setState(() {
      _now = widget.clock();
      _selectedId = null;
      _scrubbed = null;
      _pending = null;
    });
    if (!_isToday) widget.onDayChanged(DateUtils.dateOnly(_now));
  }

  void _shiftDay(int delta, {_Pending? select}) {
    setState(() {
      _selectedId = null;
      _scrubbed = null;
      _pending = select;
    });
    widget.onDayChanged(
      DateTime(widget.day.year, widget.day.month, widget.day.day + delta),
    );
  }

  /// Moves from the current hand position to the adjacent commitment.
  void _step(int direction) {
    final timed = _timed;
    final index = timed.indexWhere((i) => i.id == _selectedId);
    AgendaItem? target;
    if (index >= 0) {
      target = timed.elementAtOrNull(index + direction < 0 ? timed.length : index + direction);
    } else if (_isToday || _scrubbed != null) {
      final from = _scrubbed ?? _minuteOf(_now);
      target = direction > 0
          ? timed.where((i) => _minuteOf(i.start!) > from).firstOrNull
          : timed.where((i) => _minuteOf(i.start!) < from).lastOrNull;
    } else {
      target = direction > 0 ? timed.firstOrNull : null;
    }
    if (target != null) {
      _select(target);
    } else {
      _shiftDay(direction, select: direction > 0 ? _Pending.first : _Pending.last);
    }
  }

  static int _minuteOf(DateTime t) => t.hour * 60 + t.minute;

  void _onTap(Offset position, double size) {
    final center = Offset(size / 2, size / 2);
    AgendaItem? nearest;
    var best = 28.0;
    for (final item in _timed) {
      final marker = _DayClockPainter.pointAt(_minuteOf(item.start!), center, size * 0.43);
      final distance = (marker - position).distance;
      if (distance < best) {
        best = distance;
        nearest = item;
      }
    }
    if (nearest != null) {
      _select(nearest);
    } else if ((position - center).distance < size * 0.28) {
      _goToNow();
    }
  }

  void _onDrag(Offset position, double size) {
    final vector = position - Offset(size / 2, size / 2);
    if (vector.distance < size * 0.12) return;
    final turn = (atan2(vector.dy, vector.dx) + pi / 2) / (2 * pi);
    final minute = (((turn % 1) * 1440) / 5).round() * 5 % 1440;
    if (minute == _scrubbed) return;
    if (minute % 60 == 0) HapticFeedback.selectionClick();
    setState(() {
      _scrubbed = minute;
      _selectedId = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _buildDayBar(),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (context, constraints) {
            final size = min(constraints.maxWidth, 340.0);
            return Center(
              child: RawGestureDetector(
                key: const Key('day_clock_dial'),
                gestures: {
                  _DialDragRecognizer:
                      GestureRecognizerFactoryWithHandlers<_DialDragRecognizer>(
                    () => _DialDragRecognizer(size),
                    (recognizer) => recognizer
                      ..size = size
                      ..onStart = ((d) => _onDrag(d.localPosition, size))
                      ..onUpdate = ((d) => _onDrag(d.localPosition, size)),
                  ),
                  TapGestureRecognizer:
                      GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
                    TapGestureRecognizer.new,
                    (recognizer) =>
                        recognizer.onTapUp = (d) => _onTap(d.localPosition, size),
                  ),
                },
                child: SizedBox.square(
                  dimension: size,
                  child: CustomPaint(
                    painter: _DayClockPainter(
                      items: _timed,
                      nowMinute: _isToday ? _minuteOf(_now) : null,
                      handMinute: _scrubbed ??
                          (_selected?.start == null ? null : _minuteOf(_selected!.start!)),
                      selectedId: _selectedId,
                      nowColor: _nowColor,
                    ),
                    child: Center(
                      child: SizedBox(width: size * 0.5, child: _buildCenter()),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 8),
        _buildControls(),
        const SizedBox(height: 12),
        _buildDetail(),
      ],
    );
  }

  Widget _buildDayBar() {
    final difference = DateUtils.dateOnly(widget.day)
        .difference(DateUtils.dateOnly(_now))
        .inHours;
    final name = switch ((difference / 24).round()) {
      -1 => 'Ieri',
      0 => 'Oggi',
      1 => 'Domani',
      _ => toBeginningOfSentenceCase(DateFormat('EEEE', 'it_IT').format(widget.day)),
    };
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        IconButton(
          key: const Key('day_clock_prev_day'),
          tooltip: 'Giorno precedente',
          icon: const Icon(Icons.chevron_left, color: Colors.white70),
          onPressed: () => _shiftDay(-1),
        ),
        Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              '$name, ${DateFormat('d MMMM', 'it_IT').format(widget.day)}',
              key: const Key('day_clock_day'),
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
            ),
          ),
        ),
        IconButton(
          key: const Key('day_clock_next_day'),
          tooltip: 'Giorno successivo',
          icon: const Icon(Icons.chevron_right, color: Colors.white70),
          onPressed: () => _shiftDay(1),
        ),
        if (widget.trailing != null) widget.trailing!,
      ],
    );
  }

  Widget _buildCenter() {
    final selected = _selected;
    final String time;
    final String caption;
    Color color = Colors.white;
    if (selected?.start != null) {
      time = formatTime(TimeOfDay.fromDateTime(selected!.start!));
      caption = selected.title;
      color = selected.color;
    } else if (_scrubbed != null) {
      time = formatTime(TimeOfDay(hour: _scrubbed! ~/ 60, minute: _scrubbed! % 60));
      caption = _isToday ? describeDistance(_scrubbedAt, _now) : 'Momento scelto';
      color = const Color(0xFFF59E0B);
    } else if (_isToday) {
      time = formatTime(TimeOfDay.fromDateTime(_now));
      final next = nextAgendaItem(_timed, _now);
      caption = next == null
          ? 'Niente altro in programma oggi'
          : '${next.title} ${describeDistance(next.start!, _now)}';
      color = _nowColor;
    } else {
      time = '${widget.items.length}';
      caption = widget.items.length == 1 ? 'impegno' : 'impegni';
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        FittedBox(
          child: Text(
            time,
            key: const Key('day_clock_time'),
            style: TextStyle(
              color: color,
              fontSize: 48,
              height: 1.1,
              fontWeight: FontWeight.bold,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
        Text(
          caption,
          key: const Key('day_clock_caption'),
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: Colors.white70, fontSize: 13),
        ),
      ],
    );
  }

  DateTime get _scrubbedAt => DateTime(
        widget.day.year,
        widget.day.month,
        widget.day.day,
        _scrubbed! ~/ 60,
        _scrubbed! % 60,
      );

  Widget _buildControls() {
    final isLive = _isToday && _selectedId == null && _scrubbed == null;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        IconButton.filledTonal(
          key: const Key('day_clock_prev'),
          tooltip: 'Impegno precedente',
          onPressed: widget.isReady ? () => _step(-1) : null,
          icon: const Icon(Icons.skip_previous),
        ),
        const SizedBox(width: 12),
        FilledButton.tonalIcon(
          key: const Key('day_clock_now'),
          onPressed: isLive ? null : _goToNow,
          icon: const Icon(Icons.my_location, size: 18),
          label: const Text('Adesso'),
        ),
        const SizedBox(width: 12),
        IconButton.filledTonal(
          key: const Key('day_clock_next'),
          tooltip: 'Impegno successivo',
          onPressed: widget.isReady ? () => _step(1) : null,
          icon: const Icon(Icons.skip_next),
        ),
      ],
    );
  }

  Widget _buildDetail() {
    final scrubbed = _scrubbed;
    if (scrubbed != null) {
      final time = TimeOfDay(hour: scrubbed ~/ 60, minute: scrubbed % 60);
      return OutlinedButton.icon(
        key: const Key('day_clock_create_alarm'),
        onPressed: () => widget.onCreateAlarm(time),
        icon: const Icon(Icons.alarm_add),
        label: Text('Nuova sveglia alle ${formatTime(time)}'),
      );
    }
    final item = _selected;
    if (item == null) {
      return const Text(
        'Scorri gli impegni con le frecce o trascina la lancetta per scegliere un orario.',
        textAlign: TextAlign.center,
        style: TextStyle(color: Colors.white38, fontSize: 12),
      );
    }
    final start = item.start;
    final when = [
      item.kind.label,
      if (item.subtitle != null && item.subtitle!.isNotEmpty) item.subtitle!,
      if (item.end != null) 'fino alle ${formatTime(TimeOfDay.fromDateTime(item.end!))}',
      if (_isToday && start != null) describeDistance(start, _now),
    ].join(' · ');
    return Container(
      key: const Key('day_clock_detail'),
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
      decoration: BoxDecoration(
        color: item.color.withOpacity(0.12),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: item.color.withOpacity(0.4)),
      ),
      child: Row(
        children: [
          Icon(item.kind.icon, color: item.color),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.title,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                ),
                Text(when, style: const TextStyle(color: Colors.white60, fontSize: 12)),
              ],
            ),
          ),
          if (item.routineId != null)
            IconButton(
              key: const Key('day_clock_done'),
              tooltip: item.isDone ? 'Segna da fare' : 'Segna come fatta',
              icon: Icon(
                item.isDone ? Icons.check_circle : Icons.radio_button_unchecked,
                color: item.color,
              ),
              onPressed: () => widget.onToggleDone(item),
            ),
          IconButton(
            key: const Key('day_clock_open'),
            tooltip: 'Apri',
            icon: const Icon(Icons.chevron_right, color: Colors.white70),
            onPressed: () => widget.onOpen(item),
          ),
        ],
      ),
    );
  }
}

/// Claims a drag only when it starts on the ring, so the page can still be
/// scrolled from the rest of the clock.
class _DialDragRecognizer extends PanGestureRecognizer {
  double size;

  _DialDragRecognizer(this.size);

  @override
  void addAllowedPointer(PointerDownEvent event) {
    final distance = (event.localPosition - Offset(size / 2, size / 2)).distance;
    if (distance < size * 0.33 || distance > size * 0.5) return;
    super.addAllowedPointer(event);
    // On the ring there is no ambiguity with the vertical scroll of the page.
    _onRing = true;
  }

  bool _onRing = false;

  @override
  void handleEvent(PointerEvent event) {
    super.handleEvent(event);
    if (_onRing && event is PointerMoveEvent && event.localDelta != Offset.zero) {
      _onRing = false;
      resolve(GestureDisposition.accepted);
    }
  }
}

class _DayClockPainter extends CustomPainter {
  final List<AgendaItem> items;
  final int? nowMinute;
  final int? handMinute;
  final String? selectedId;
  final Color nowColor;

  _DayClockPainter({
    required this.items,
    required this.nowMinute,
    required this.handMinute,
    required this.selectedId,
    required this.nowColor,
  });

  static double angleAt(int minute) => minute / 1440 * 2 * pi - pi / 2;

  static Offset pointAt(int minute, Offset center, double radius) =>
      center + Offset(cos(angleAt(minute)), sin(angleAt(minute))) * radius;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final ring = size.width * 0.43;
    const band = 22.0;

    canvas.drawCircle(center, size.width / 2, Paint()..color = const Color(0xFF18181B));
    final ringRect = Rect.fromCircle(center: center, radius: ring);
    final bandPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = band
      ..color = const Color(0xFF27272A);
    canvas.drawCircle(center, ring, bandPaint);

    // The part of today already gone.
    final now = nowMinute;
    if (now != null) {
      canvas.drawArc(
        ringRect,
        -pi / 2,
        now / 1440 * 2 * pi,
        false,
        bandPaint..color = nowColor.withOpacity(0.14),
      );
    }

    for (int hour = 0; hour < 24; hour++) {
      final major = hour % 6 == 0;
      final tick = Paint()
        ..color = major ? Colors.white54 : Colors.white24
        ..strokeWidth = major ? 2 : 1;
      canvas.drawLine(
        pointAt(hour * 60, center, ring - band / 2 - (major ? 8 : 5)),
        pointAt(hour * 60, center, ring - band / 2 - 1),
        tick,
      );
      if (hour % 3 == 0) {
        final text = TextPainter(
          text: TextSpan(
            text: '$hour',
            style: TextStyle(
              color: major ? Colors.white70 : Colors.white38,
              fontSize: major ? 13 : 10,
              fontWeight: major ? FontWeight.bold : FontWeight.normal,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        text.paint(
          canvas,
          pointAt(hour * 60, center, ring - band / 2 - 20) -
              Offset(text.width / 2, text.height / 2),
        );
        text.dispose();
      }
    }

    // Duration of what lasts, clipped at midnight.
    for (final item in items.where((i) => i.end != null)) {
      final start = item.start!.hour * 60 + item.start!.minute;
      final length = min(item.end!.difference(item.start!).inMinutes, 1440 - start);
      canvas.drawArc(
        ringRect,
        angleAt(start),
        length / 1440 * 2 * pi,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = band - 8
          ..strokeCap = StrokeCap.round
          ..color = item.color.withOpacity(item.isDone ? 0.25 : 0.5),
      );
    }

    if (now != null) _drawHand(canvas, center, now, ring, nowColor, 3);
    final hand = handMinute;
    if (hand != null) _drawHand(canvas, center, hand, ring, const Color(0xFFF59E0B), 2);

    for (final item in items) {
      final selected = item.id == selectedId;
      final point = pointAt(item.start!.hour * 60 + item.start!.minute, center, ring);
      canvas.drawCircle(
        point,
        selected ? 11 : 7,
        Paint()..color = item.isDone ? Color.lerp(item.color, Colors.black, 0.5)! : item.color,
      );
      canvas.drawCircle(
        point,
        selected ? 11 : 7,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = selected ? 3 : 1.5
          ..color = Colors.white,
      );
    }
  }

  void _drawHand(Canvas canvas, Offset center, int minute, double ring, Color color, double width) {
    canvas.drawLine(
      pointAt(minute, center, ring * 0.66),
      pointAt(minute, center, ring + 13),
      Paint()
        ..color = color
        ..strokeWidth = width
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_DayClockPainter old) =>
      old.items != items ||
      old.nowMinute != nowMinute ||
      old.handMinute != handMinute ||
      old.selectedId != selectedId;
}
