import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solducci/features/time_management/models/scenario_preview.dart';
import 'package:solducci/features/time_management/services/calendar_sync_service.dart';
import 'package:solducci/features/time_management/services/day_agenda.dart';
import 'package:solducci/features/time_management/services/device_calendar.dart';
import 'package:solducci/features/time_management/views/calendar_sync_view.dart';
import 'package:solducci/features/time_management/widgets/scenario_board.dart';
import 'package:solducci/features/time_management/widgets/time_calendar.dart';
import 'package:solducci/models/time_scenario.dart';

class _Platform extends DeviceCalendarPlatform {
  bool granted = false;

  @override
  Future<bool> hasPermission() async => granted;
  @override
  Future<bool> requestPermission() async => granted;
  @override
  Future<List<DeviceCalendar>> calendars() async => const [
        DeviceCalendar(
          id: 1,
          name: 'Personale',
          account: 'a@b.c',
          accountType: 'com.google',
          color: Colors.red,
          canWrite: true,
        ),
      ];
  @override
  Future<List<StoredExport>> exported(int calendarId, String marker) async => const [];
}

void main() {
  setUpAll(() => initializeDateFormatting('it_IT', null));
  final now = DateTime(2026, 12, 12, 12);

  void phone(WidgetTester tester) {
    tester.view.physicalSize = const Size(360, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  testWidgets('calendar: month, week, navigation, filters and long press', (tester) async {
    phone(tester);
    var day = DateTime(2026, 12, 12);
    var week = false;
    DateTime? added;
    final hidden = <AgendaKind>{};
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => TimeCalendar(
              day: day,
              weekOnly: week,
              hiddenKinds: hidden,
              clock: () => now,
              agendaOf: (d) => [
                if (d == DateTime(2026, 12, 19))
                  const AgendaItem(
                    id: 'x',
                    kind: AgendaKind.scenario,
                    title: 'Festa',
                    route: '/x',
                  ),
              ],
              onDayChanged: (d) => setState(() => day = d),
              onWeekOnlyChanged: (v) => setState(() => week = v),
              onKindToggled: (k) => setState(() => hidden.add(k)),
              onAdd: (d) => added = d,
              onOpenSync: () {},
              trailing: const SizedBox(width: 84),
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    String title() => tester.widget<Text>(find.byKey(const Key('calendar_title'))).data!;
    Finder dots() => find.descendant(
          of: find.byKey(const Key('calendar_day_12_19')),
          matching: find.byWidgetPredicate(
            (w) => w is Container && (w.decoration as BoxDecoration?)?.shape == BoxShape.circle,
          ),
        );
    expect(title(), 'Dicembre 2026');
    expect(dots(), findsOneWidget);

    await tester.longPress(find.byKey(const Key('calendar_day_12_24')));
    expect(added, DateTime(2026, 12, 24));
    await tester.tap(find.byKey(const Key('calendar_kind_scenario')));
    await tester.pump();
    expect(dots(), findsNothing);

    await tester.tap(find.byKey(const Key('calendar_next')));
    await tester.pump();
    expect(title(), 'Gennaio 2027');
    expect(day, DateTime(2027));
    await tester.fling(find.byKey(const Key('calendar_grid')), const Offset(200, 0), 1000);
    await tester.pumpAndSettle();
    expect(day, DateTime(2026, 12, 12), reason: 'back on today in the current month');

    await tester.tap(find.byKey(const Key('calendar_mode')));
    await tester.pump();
    expect(title(), '7 – 13 dic 2026');
    expect(find.byKey(const Key('calendar_day_12_14')), findsNothing);
  });

  testWidgets('board: sections, details by type, past ones folded', (tester) async {
    phone(tester);
    TimeScenario make(String id, String type, int day, [Map<String, dynamic> meta = const {}]) =>
        TimeScenario(
          id: id,
          documentId: 'd$id',
          scenarioType: type,
          startDate: DateTime(2026, 12, day, 20),
          endDate: type == 'trip' ? DateTime(2026, 12, day + 3, 10) : null,
          metadata: {'title': id, ...meta},
          createdAt: DateTime(2026, 12, 11, 20),
          updatedAt: now,
        );
    TimeScenario? opened;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: ScenarioBoard(
              clock: () => now,
              scenarios: [
                make('Cena', 'event', 13),
                make('Compleanno', 'event', 18),
                make('Lisbona', 'trip', 20),
                make('Pizza', 'outing', 13, {'timeframe': 'Questo Weekend'}),
                make('Concerto', 'event', 1),
              ],
              loadPreviews: (_) async => {
                'Lisbona': const ScenarioPreview(
                  attending: 2,
                  expensesCount: 1,
                  expensesTotal: 40,
                  pantryItems: 3,
                  myRsvp: 'attending',
                ),
              },
              onOpen: (s) => opened = s,
              onDelete: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('In evidenza'), findsOneWidget);
    expect(find.text('Da decidere'), findsOneWidget);
    expect(find.text('Viaggi'), findsOneWidget);
    expect(find.text('12 – 13 dic · da decidere'), findsOneWidget);
    expect(find.text('3 notti'), findsOneWidget);
    expect(find.text('Dispensa: 3 cose'), findsOneWidget);
    expect(find.text('2 partecipano'), findsOneWidget);
    expect(find.text('Domani'), findsOneWidget);
    expect(find.text('Concerto'), findsNothing);

    await tester.ensureVisible(find.byKey(const Key('board_past')));
    await tester.tap(find.byKey(const Key('board_past')));
    await tester.pumpAndSettle();
    expect(find.text('Concerto'), findsOneWidget);
    await tester.tap(find.text('Lisbona'));
    expect(opened?.id, 'Lisbona');
  });

  testWidgets('sync page: denied, then calendars and export options', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    phone(tester);
    SharedPreferences.setMockInitialValues({});
    final platform = _Platform();
    final service = CalendarSyncService(
      platform: platform,
      userId: () => 'u1',
      collect: (_) async => const [],
    );
    await tester.pumpWidget(
      MaterialApp(theme: ThemeData.dark(), home: CalendarSyncView(service: service)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('calendar_sync_switch')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Permesso negato'), findsOneWidget);

    platform.granted = true;
    await tester.tap(find.byKey(const Key('calendar_sync_switch')));
    await tester.pumpAndSettle();
    expect(find.text('Google · a@b.c'), findsOneWidget);
    await tester.tap(find.byKey(const Key('calendar_show_1')));
    await tester.pumpAndSettle();
    expect(service.isShown(service.calendars.single), isFalse);

    expect(find.byKey(const Key('calendar_export_routine')), findsNothing);
    await tester.tap(find.text('Non scrivere'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Personale (Google)').last);
    await tester.pumpAndSettle();
    expect(service.targetId, 1);
    expect(find.byKey(const Key('calendar_export_routine')), findsOneWidget);
    expect(tester.takeException(), isNull);
    debugDefaultTargetPlatformOverride = null;
  });
}
