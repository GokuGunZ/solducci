import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solducci/features/time_management/models/scenario_preview.dart';
import 'package:solducci/features/time_management/services/calendar_sync_service.dart';
import 'package:solducci/features/time_management/services/day_agenda.dart';
import 'package:solducci/features/time_management/services/device_calendar.dart';
import 'package:solducci/features/time_management/utils/scenario_dates.dart';
import 'package:solducci/models/routine.dart';
import 'package:solducci/models/time_scenario.dart';
import 'package:solducci/service/time_management_service.dart';

/// In-memory phone calendar.
class FakePlatform extends DeviceCalendarPlatform {
  bool granted = true;
  int nextId = 1;
  final store = <int, Map<int, Map<String, Object?>>>{1: {}, 2: {}};
  int applied = 0;

  @override
  Future<bool> hasPermission() async => granted;
  @override
  Future<bool> requestPermission() async => granted;
  @override
  Future<List<DeviceCalendar>> calendars() async => [
        for (final id in store.keys)
          DeviceCalendar(
            id: id,
            name: 'Cal $id',
            account: 'a@b.c',
            accountType: 'com.google',
            color: Colors.red,
            canWrite: true,
          ),
      ];
  @override
  Future<List<StoredExport>> exported(int calendarId, String marker) async => [
        for (final e in store[calendarId]!.entries)
          if ('${e.value['description']}'.contains(marker))
            StoredExport(e.key, '${e.value['description']}'),
      ];
  @override
  Future<void> apply(
    int calendarId, {
    List<Map<String, Object?>> inserts = const [],
    Map<int, Map<String, Object?>> updates = const {},
    List<int> deletes = const [],
  }) async {
    applied++;
    final events = store[calendarId]!;
    for (final e in inserts) {
      events[nextId++] = e;
    }
    events.addAll(updates);
    deletes.forEach(events.remove);
  }

  List<Object?> titles(int calendarId) =>
      store[calendarId]!.values.map((e) => e['title']).toList();
}

void main() {
  setUpAll(() => initializeDateFormatting('it_IT', null));

  final now = DateTime(2026, 12, 12, 12);

  TimeScenario scenario(
    String type,
    DateTime start, {
    DateTime? end,
    DateTime? created,
    Map<String, dynamic> metadata = const {},
  }) =>
      TimeScenario(
        id: 's-$type',
        documentId: 'd-$type',
        scenarioType: type,
        startDate: start,
        endDate: end,
        metadata: {'title': type, ...metadata},
        createdAt: created ?? now,
        updatedAt: now,
      );

  group('dates', () {
    // Thursday.
    final created = DateTime(2026, 12, 10, 18);
    TimeScenario outing(String timeframe, {Map<String, dynamic> extra = const {}}) =>
        scenario(
          'outing',
          created.add(const Duration(days: 2)),
          created: created,
          metadata: {'timeframe': timeframe, ...extra},
        );

    test('an undecided outing covers the proposed period', () {
      final weekend = outing('Questo Weekend');
      expect(weekend.isDateTentative, isTrue);
      expect(scenarioDays(weekend).first, DateTime(2026, 12, 12));
      expect(scenarioDays(weekend).last, DateTime(2026, 12, 13));
      expect(describeScenarioDate(weekend, now: now), '12 – 13 dic · da decidere');
      expect(scenarioDays(outing('Prossima Settimana')).first, DateTime(2026, 12, 14));
      expect(scenarioDays(outing('Stasera')).last, DateTime(2026, 12, 10));
    });

    test('decided by flag, or before the flag existed', () {
      expect(outing('Domani', extra: {'date_decided': true}).isDateTentative, isFalse);
      final legacy = scenario(
        'outing',
        DateTime(2026, 12, 19, 20, 30),
        created: created,
        metadata: {'timeframe': 'Domani'},
      );
      expect(legacy.isDateTentative, isFalse);
      expect(describeScenarioDate(legacy, now: now), 'sab 19 dic · 20:30');
      // Placeholder saved one hour late by older versions.
      final shifted = scenario(
        'outing',
        created.add(const Duration(days: 2, hours: 1)),
        created: created,
        metadata: {'timeframe': 'Domani'},
      );
      expect(shifted.isDateTentative, isTrue);
    });

    test('local times are sent to the database as UTC', () {
      final local = DateTime(2026, 12, 19, 20, 30);
      final map = scenario('event', local).toMap();
      expect(map['start_date'], endsWith('Z'));
      expect(DateTime.parse(map['start_date'] as String).isAtSameMomentAs(local), isTrue);
    });

    test('moving keeps hour and duration', () {
      final moved = TimeManagementService.movedDates(
        DateTime(2026, 3, 27, 20),
        DateTime(2026, 3, 29, 10),
        DateTime(2026, 4, 3),
      );
      expect(moved.start, DateTime(2026, 4, 3, 20));
      expect(moved.end, DateTime(2026, 4, 5, 10));
    });
  });

  group('exports', () {
    test('timed event, all-day trip; radar and undecided outings stay out', () {
      final exports = CalendarSyncService.exportScenarios([
        scenario('event', DateTime(2026, 12, 19, 20)),
        scenario('trip', DateTime(2026, 12, 20, 9), end: DateTime(2026, 12, 23, 9)),
        scenario('availability', now),
        scenario(
          'outing',
          now.add(const Duration(days: 2)),
          metadata: {'timeframe': 'Stasera'},
        ),
      ]);
      expect(exports.map((e) => e.title), ['event', 'trip']);
      expect(exports.first.end, DateTime(2026, 12, 19, 21));
      expect(exports.last.allDay, isTrue);
      final native = exports.last.toNative('[m:');
      expect(native['begin'], DateTime.utc(2026, 12, 20).millisecondsSinceEpoch);
      expect(native['end'], DateTime.utc(2026, 12, 24).millisecondsSinceEpoch);
      expect(native['description'], endsWith('[m:scenario:s-trip:${exports.last.hash}]'));
    });

    test('a routine becomes one weekly event per time of the day', () {
      RoutineSchedule slot(int day, int hour) => RoutineSchedule(
            id: '$day-$hour',
            routineTemplateId: 'r1',
            targetTime: TimeOfDay(hour: hour, minute: 30),
            dayOfWeek: day,
            createdAt: now,
            updatedAt: now,
          );
      final exports = CalendarSyncService.exportRoutines(
        [
          // Created on a Saturday.
          RoutineTemplate(
            id: 'r1',
            userId: 'u',
            name: 'Yoga',
            durationMinutes: 45,
            createdAt: now,
            updatedAt: now,
          ),
        ],
        [slot(3, 8), slot(1, 8), slot(5, 20)],
      );
      expect(exports, hasLength(2));
      expect(exports.first.start, DateTime(2026, 12, 14, 8, 30));
      expect(exports.first.end, DateTime(2026, 12, 14, 9, 15));
      expect(exports.first.toNative('')['rrule'], 'FREQ=WEEKLY;WKST=MO;BYDAY=MO,WE');
    });
  });

  group('sync', () {
    late FakePlatform platform;
    late List<CalendarExport> wanted;
    Object? failure;

    CalendarExport event(String id, {String? title, int day = 20, ExportKind? kind}) =>
        CalendarExport(
          kind: kind ?? ExportKind.scenario,
          id: id,
          title: title ?? id,
          start: DateTime(2027, 12, day, 20),
          end: DateTime(2027, 12, day, 21),
        );

    Future<CalendarSyncService> start() async {
      final service = CalendarSyncService(
        platform: platform,
        userId: () => 'abcd1234-0000',
        collect: (kinds) async {
          if (failure != null) throw failure!;
          return wanted.where((w) => kinds.contains(w.kind)).toList();
        },
      );
      await service.enable();
      return service;
    }

    setUp(() {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      SharedPreferences.setMockInitialValues({});
      platform = FakePlatform();
      wanted = [event('a'), event('b')];
      failure = null;
    });
    tearDown(() => debugDefaultTargetPlatformOverride = null);

    test('creates, updates, deletes, and leaves the rest alone', () async {
      platform.store[1]![99] = {'title': 'Dentista', 'description': 'portare la tessera'};
      platform.store[1]![98] = {
        'title': 'Di un altro utente',
        'description': '[solducci:ffff:scenario:a:0]',
      };
      final service = await start();
      await service.setTarget(1);
      expect(platform.titles(1), ['Dentista', 'Di un altro utente', 'a', 'b']);

      final writes = platform.applied;
      await service.sync();
      expect(platform.applied, writes, reason: 'nothing changed, nothing written');

      wanted = [event('a', title: 'a2')];
      await service.sync();
      expect(platform.titles(1), ['Dentista', 'Di un altro utente', 'a2']);
    });

    test('a failed read never deletes', () async {
      final service = await start();
      await service.setTarget(1);
      failure = Exception('offline');
      await service.sync();
      expect(platform.titles(1), ['a', 'b']);
      expect(service.lastError, contains('offline'));
    });

    test('reinstalling or a second phone creates no duplicates', () async {
      await (await start()).setTarget(1);
      SharedPreferences.setMockInitialValues({});
      await (await start()).setTarget(1);
      expect(platform.titles(1), ['a', 'b']);
    });

    test('changing calendar or turning off removes what was written', () async {
      final service = await start();
      await service.setTarget(1);
      await service.setTarget(2);
      expect(platform.titles(1), isEmpty);
      expect(platform.titles(2), ['a', 'b']);
      await service.disable();
      expect(platform.titles(2), isEmpty);
      expect(service.isEnabled, isFalse);
    });

    test('kinds are added and removed independently', () async {
      wanted = [event('a'), event('t', kind: ExportKind.task)];
      final service = await start();
      await service.setTarget(1);
      expect(platform.titles(1), ['a']);
      await service.setKind(ExportKind.task, true);
      expect(platform.titles(1), ['a', 't']);
      await service.setKind(ExportKind.scenario, false);
      expect(platform.titles(1), ['t']);
    });

    test('concurrent calls do not write twice', () async {
      final service = await start();
      await Future.wait([service.setTarget(1), service.sync(), service.sync()]);
      await service.sync();
      expect(platform.titles(1), ['a', 'b']);
    });

    test('without permission nothing is enabled', () async {
      platform.granted = false;
      final service = await start();
      expect(service.isEnabled, isFalse);
      expect(await service.eventsBetween(now, now), isEmpty);
    });
  });

  test('phone events enter the agenda on the days they cover', () {
    DeviceEvent event(Map<String, Object> times, {bool allDay = false}) =>
        DeviceEvent.fromMap({
          'id': 7,
          'title': 'Ferie',
          'calendarName': 'Lavoro',
          'color': 0x00FF00,
          'allDay': allDay,
          ...times,
        });
    final holiday = event(
      {
        'begin': DateTime.utc(2026, 12, 24).millisecondsSinceEpoch,
        'end': DateTime.utc(2026, 12, 26).millisecondsSinceEpoch,
      },
      allDay: true,
    );
    final call = event({
      'begin': DateTime(2026, 12, 24, 23).millisecondsSinceEpoch,
      'end': DateTime(2026, 12, 25).millisecondsSinceEpoch,
    });
    final sources = AgendaSources(deviceEvents: [holiday, call]);
    List<DateTime?> startsOn(int day) =>
        buildDayAgenda(DateTime(2026, 12, day), sources).map((i) => i.start).toList();
    expect(startsOn(23), isEmpty);
    expect(startsOn(24), [null, DateTime(2026, 12, 24, 23)]);
    expect(startsOn(25), [null]);
    expect(startsOn(26), isEmpty);
    expect(
      buildDayAgenda(DateTime(2026, 12, 24), sources).first.color,
      const Color(0xFF00FF00),
    );
  });

  test('a board preview picks only the rows of its scenario', () {
    final trip = scenario('trip', now, metadata: {'ghost_pantry_document_id': 'p1'});
    final stamp = now.toIso8601String();
    Map<String, dynamic> person(String user, String status, [String id = 's-trip']) => {
          'time_scenario_id': id,
          'user_id': user,
          'rsvp_status': status,
          'created_at': stamp,
          'updated_at': stamp,
        };
    Map<String, dynamic> vote(String user) =>
        {'option_id': 'o1', 'user_id': user, 'created_at': stamp};
    final preview = ScenarioPreview.fromRows(
      trip,
      userId: 'me',
      participants: [
        person('me', 'pending'),
        person('x', 'attending'),
        person('y', 'attending', 'other'),
      ],
      polls: [
        {
          'id': 'poll',
          'document_id': 'd-trip',
          'title': 'Quando?',
          'is_closed': false,
          'created_at': stamp,
          'updated_at': stamp,
          'time_poll_options': [
            {
              'id': 'o1',
              'poll_id': 'poll',
              'proposed_start_time': stamp,
              'created_at': stamp,
              'time_poll_votes': [vote('x'), vote('me')],
            },
          ],
        },
      ],
      expenses: [
        {'time_scenario_id': 's-trip', 'amount': -12.5},
        {'time_scenario_id': 'other', 'amount': 99},
      ],
      pantryItems: [
        {'document_id': 'p1'},
        {'document_id': 'p2'},
      ],
    );
    expect(preview.attending, 1);
    expect(preview.myRsvp, isNull);
    expect(preview.hasVoted, isTrue);
    expect(preview.voters, 2);
    expect(preview.expensesTotal, 12.5);
    expect(preview.pantryItems, 1);
  });
}
