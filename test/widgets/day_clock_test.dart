import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:solducci/features/time_management/services/day_agenda.dart';
import 'package:solducci/features/time_management/widgets/day_clock.dart';

void main() {
  setUpAll(() => initializeDateFormatting('it_IT', null));

  final today = DateTime(2026, 12, 4);
  late DateTime now;
  AgendaItem? opened;
  AgendaItem? toggled;
  TimeOfDay? alarmAt;

  AgendaItem item(String title, DateTime start, {String? routineId}) => AgendaItem(
        id: title,
        kind: AgendaKind.routine,
        title: title,
        start: start,
        route: '/$title',
        routineId: routineId,
      );

  final agenda = {
    today: [
      item('Colazione', DateTime(2026, 12, 4, 8)),
      item('Palestra', DateTime(2026, 12, 4, 18), routineId: 'r1'),
    ],
    DateTime(2026, 12, 5): [item('Mercato', DateTime(2026, 12, 5, 9))],
  };

  setUp(() {
    now = DateTime(2026, 12, 4, 10, 15);
    opened = null;
    toggled = null;
    alarmAt = null;
  });

  Future<void> pump(WidgetTester tester) async {
    var day = today;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => SingleChildScrollView(
              child: DayClock(
                day: day,
                items: agenda[day] ?? const [],
                clock: () => now,
                onDayChanged: (d) => setState(() => day = d),
                onOpen: (i) => opened = i,
                onToggleDone: (i) => toggled = i,
                onCreateAlarm: (t) => alarmAt = t,
              ),
            ),
          ),
        ),
      ),
    );
  }

  String textOf(WidgetTester tester, String key) =>
      tester.widget<Text>(find.byKey(Key(key))).data!;

  testWidgets('shows the live time by default and keeps it up to date', (tester) async {
    await pump(tester);
    expect(textOf(tester, 'day_clock_time'), '10:15');
    expect(textOf(tester, 'day_clock_caption'), 'Palestra tra 7 h 45 min');
    expect(textOf(tester, 'day_clock_day'), 'Oggi, 4 dicembre');

    now = DateTime(2026, 12, 4, 10, 16);
    await tester.pump(const Duration(seconds: 5));
    expect(textOf(tester, 'day_clock_time'), '10:16');
  });

  testWidgets('arrows walk the commitments and continue on the next day', (tester) async {
    await pump(tester);

    await tester.tap(find.byKey(const Key('day_clock_prev')));
    await tester.pump();
    expect(textOf(tester, 'day_clock_caption'), 'Colazione');

    await tester.tap(find.byKey(const Key('day_clock_next')));
    await tester.pump();
    expect(textOf(tester, 'day_clock_time'), '18:00');
    await tester.tap(find.byKey(const Key('day_clock_done')));
    expect(toggled?.title, 'Palestra');
    await tester.tap(find.byKey(const Key('day_clock_open')));
    expect(opened?.title, 'Palestra');

    await tester.tap(find.byKey(const Key('day_clock_next')));
    await tester.pump();
    expect(textOf(tester, 'day_clock_day'), 'Domani, 5 dicembre');
    expect(textOf(tester, 'day_clock_caption'), 'Mercato');

    await tester.tap(find.byKey(const Key('day_clock_now')));
    await tester.pump();
    expect(textOf(tester, 'day_clock_time'), '10:15');
  });

  testWidgets('tapping a marker selects it', (tester) async {
    await pump(tester);
    final dial = tester.getRect(find.byKey(const Key('day_clock_dial')));
    // 18:00 sits on the left of a 24-hour dial.
    await tester.tapAt(dial.center - Offset(dial.width * 0.43, 0));
    await tester.pump();
    expect(textOf(tester, 'day_clock_caption'), 'Palestra');
  });

  testWidgets('dragging the ring picks a time to set an alarm', (tester) async {
    await pump(tester);
    final dial = tester.getRect(find.byKey(const Key('day_clock_dial')));
    final radius = dial.width * 0.43;
    final gesture = await tester.startGesture(dial.center + Offset(radius * 0.7, -radius * 0.7));
    await gesture.moveTo(dial.center + Offset(radius, -10));
    await gesture.moveTo(dial.center + Offset(radius, 0));
    await gesture.up();
    await tester.pump();

    // 06:00 sits on the right.
    expect(textOf(tester, 'day_clock_time'), '06:00');
    await tester.tap(find.byKey(const Key('day_clock_create_alarm')));
    expect(alarmAt, const TimeOfDay(hour: 6, minute: 0));
  });

  testWidgets('follows today across midnight', (tester) async {
    now = DateTime(2026, 12, 4, 23, 59);
    await pump(tester);
    now = DateTime(2026, 12, 5, 0, 0);
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    expect(textOf(tester, 'day_clock_day'), 'Oggi, 5 dicembre');
    expect(textOf(tester, 'day_clock_time'), '00:00');
  });
}
