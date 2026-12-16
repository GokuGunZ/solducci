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
import 'package:solducci/features/time_management/widgets/calendar_picker.dart';
import 'package:solducci/features/time_management/widgets/device_event_sheet.dart';
import 'package:solducci/features/time_management/widgets/scenario_board.dart';
import 'package:solducci/features/time_management/widgets/shortcut_pill.dart';
import 'package:solducci/features/time_management/widgets/time_calendar.dart';
import 'package:solducci/models/time_scenario.dart';

class _Platform extends DeviceCalendarPlatform {
  bool granted = false;
  List<int> extra = const [];

  @override
  Future<bool> hasPermission() async => granted;
  @override
  Future<bool> requestPermission() async => granted;
  @override
  Future<List<DeviceCalendar>> calendars() async => [
        for (final id in extra)
          DeviceCalendar(
            id: id,
            name: 'Extra $id',
            account: id == 9 ? 'altro@b.c' : 'a@b.c',
            accountType: 'com.google',
            color: Colors.blue,
            canWrite: false,
          ),
        const DeviceCalendar(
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
    var picked = 0;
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
              onPickCalendars: () => picked++,
              isSynced: true,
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
    // Present even with no phone event in sight; long press does not toggle it.
    await tester.longPress(find.byKey(const Key('calendar_kind_external')));
    expect(picked, 1);
    expect(hidden, isEmpty);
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

  testWidgets('calendars are picked one by one or by account', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    phone(tester);
    SharedPreferences.setMockInitialValues({});
    final service = CalendarSyncService(
      platform: _Platform()
        ..granted = true
        ..extra = [2, 3, 9],
      userId: () => 'u1',
      collect: (_) async => const [],
    );
    await service.enable();
    var settings = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showCalendarPicker(
              context,
              service: service,
              onOpenSettings: () => settings++,
            ),
            child: const Text('apri'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('apri'));
    await tester.pumpAndSettle();
    final account = find.byKey(const Key('calendar_account_Google · a@b.c'));
    Set<int> shown() =>
        {for (final c in service.calendars) if (service.isShown(c)) c.id};
    bool? box() => tester.widget<CheckboxListTile>(account).value;
    expect(box(), isTrue);

    await tester.tap(account);
    await tester.pumpAndSettle();
    expect(shown(), {9}, reason: 'the other account is untouched');
    expect(box(), isFalse);

    await tester.tap(find.byKey(const Key('calendar_show_2')));
    await tester.pumpAndSettle();
    expect(shown(), {2, 9});
    expect(box(), isNull);

    await tester.tap(account);
    await tester.pumpAndSettle();
    expect(shown(), {1, 2, 3, 9});

    await tester.tap(find.byKey(const Key('calendar_picker_settings')));
    await tester.pumpAndSettle();
    expect(settings, 1);
    expect(find.byType(CalendarPicker), findsNothing);
    expect(tester.takeException(), isNull);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('a phone event shows its details before leaving the app', (tester) async {
    phone(tester);
    var opened = 0;
    final event = DeviceEvent(
      id: 1,
      title: 'Dentista',
      location: 'Via Roma 1',
      calendarName: 'Lavoro',
      start: DateTime(2026, 12, 19, 20, 30),
      end: DateTime(2026, 12, 19, 22),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () =>
                showDeviceEventSheet(context, event, onOpenExternally: () => opened++),
            child: const Text('apri'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('apri'));
    await tester.pumpAndSettle();
    for (final text in ['Dentista', 'Via Roma 1', 'Lavoro']) {
      expect(find.text(text), findsOneWidget);
    }
    expect(find.text('sab 19 dicembre · 20:30 – 22:00'), findsOneWidget);
    expect(opened, 0);
    await tester.tap(find.byKey(const Key('device_event_open')));
    await tester.pumpAndSettle();
    expect(opened, 1);
    expect(tester.takeException(), isNull);

    DeviceEvent allDay(int last) => DeviceEvent(
          id: 2,
          title: '',
          start: DateTime(2026, 12, 24),
          end: DateTime(2026, 12, last + 1),
          allDay: true,
        );
    expect(describeDeviceEventTime(allDay(24)), 'gio 24 dicembre · tutto il giorno');
    expect(
      describeDeviceEventTime(allDay(25)),
      'gio 24 dicembre – ven 25 dicembre · tutto il giorno',
    );
  });

  testWidgets('shortcuts fit a narrow phone with large text', (tester) async {
    phone(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: Scaffold(
            body: Row(
              children: [
                for (final label in ['Bacheca', 'Sveglie', 'Routine'])
                  Expanded(
                    child: ShortcutPill(
                      label: label,
                      icon: Icons.alarm,
                      color: Colors.red,
                      onTap: () {},
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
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
