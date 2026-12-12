import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:solducci/features/time_management/widgets/routine_editor_sections.dart';
import 'package:solducci/models/alarm_clock.dart';
import 'package:solducci/models/routine.dart';

void main() {
  const eight = TimeOfDay(hour: 8, minute: 0);
  const twenty = TimeOfDay(hour: 20, minute: 0);

  testWidgets('schedule: simple toggles days, detailed allows several times a day',
      (tester) async {
    var slots = <RoutineSlot>[(day: 1, time: eight), (day: 2, time: eight)];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => SingleChildScrollView(
              child: RoutineScheduleEditor(
                slots: slots,
                onChanged: (s) => setState(() => slots = s),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('routine_day_3')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('routine_day_1')));
    await tester.pump();
    expect(slots, [(day: 2, time: eight), (day: 3, time: eight)]);

    await tester.tap(find.text('Dettagliata'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('routine_slot_2_08:00')), findsOneWidget);

    // Add a second time on Tuesday through the time picker.
    await tester.tap(find.byKey(const Key('routine_add_time_2')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('PM'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(slots, [
      (day: 2, time: eight),
      (day: 2, time: twenty),
      (day: 3, time: eight),
    ]);

    // Peeking at the simple mode and back keeps the detailed week.
    await tester.tap(find.text('Semplice'));
    await tester.pumpAndSettle();
    expect(slots, [(day: 2, time: eight), (day: 3, time: eight)]);
    await tester.tap(find.text('Dettagliata'));
    await tester.pumpAndSettle();
    expect(slots.length, 3);

    await tester.tap(find.byKey(const Key('routine_copy_day_2')));
    await tester.pumpAndSettle();
    expect(slots.length, 14);
  });

  testWidgets('alarms: the end needs a duration; start, during and end are added',
      (tester) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var alarms = <RoutineAlarmDraft>[];
    int? duration;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => RoutineAlarmsEditor(
              alarms: alarms,
              onAlarmsChanged: (a) => setState(() => alarms = a),
              durationMinutes: duration,
              onDurationChanged: (d) => setState(() => duration = d),
              slots: const [(day: 1, time: eight)],
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('routine_add_alarm_btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('routine_trigger_end')));
    await tester.pumpAndSettle();
    expect(
      tester.widget<FilledButton>(find.byKey(const Key('routine_alarm_confirm'))).onPressed,
      isNull,
    );
    Navigator.of(tester.element(find.byKey(const Key('routine_alarm_confirm')))).pop();
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('routine_duration')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('45 min').last);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('routine_add_alarm_btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('routine_trigger_end')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('routine_alarm_confirm')));
    await tester.pumpAndSettle();

    expect(alarms.single.trigger, RoutineTrigger.end);
    expect(alarms.single.type, AlarmClock.typeAlarm);
    expect(find.text('Alla fine'), findsOneWidget);
    expect(find.text('08:45'), findsOneWidget);
  });

  test('descriptions', () {
    String d(RoutineTrigger t, int offset) =>
        RoutineAlarmsEditor.describe((trigger: t, offset: offset, label: '', type: 'push'));
    expect(d(RoutineTrigger.start, 0), "All'inizio");
    expect(d(RoutineTrigger.start, -10), "10 min prima dell'inizio");
    expect(d(RoutineTrigger.ping, -30), "30 min prima dell'inizio");
    expect(d(RoutineTrigger.ping, 15), "15 min dopo l'inizio");
    expect(d(RoutineTrigger.end, -5), '5 min prima della fine');
    expect(
      describeSlots([
        for (int day = 1; day <= 5; day++) (day: day, time: eight),
        (day: 6, time: eight),
        (day: 6, time: twenty),
      ]),
      '08:00 · Lun - Ven\n08:00, 20:00 · Sab',
    );
  });
}
