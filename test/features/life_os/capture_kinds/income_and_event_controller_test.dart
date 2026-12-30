import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solducci/features/life_os/data/capture_kinds/entity_capture_gateway.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/capture_kind.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/event_choices.dart';
import 'package:solducci/features/life_os/external_capture/capture_controller.dart';
import 'package:solducci/features/life_os/external_capture/capture_destinations.dart';
import 'package:solducci/features/life_os/external_capture/capture_session.dart';
import 'package:solducci/features/life_os/external_capture/capture_store.dart';
import 'package:solducci/models/income_category.dart';

import '../external_capture_fakes.dart';
import '../seed_capture_fakes.dart';
import 'fake_rest.dart';

class _User implements CaptureIdentity {
  @override
  Future<String?> currentUserId() async => 'user-1';
  @override
  CaptureSessionFailure? get lastFailure => null;
  @override
  void reset() {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeRest rest;
  late FakeNative native;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    native = FakeNative()..install();
    rest = FakeRest()
      ..addWallet('w1', 'Conto')
      ..addWallet('wg', 'Cassa', group: 'g1')
      ..addMembers('g1', {'user-1': 'Ale', 'u2': 'Bea', 'u3': 'Carlo'});
  });

  Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 20));

  Future<CaptureController> open(CaptureKind kind, {String? group}) async {
    final server = FakeServer();
    final c = CaptureController(
      session: _User(),
      store: CaptureStore(),
      destinationRepository:
          FakeDestinations([const CaptureDestination(groupId: 'g1', name: 'Casa')]),
      entityRepository: server.entityRepository,
      relationRepository: server.relationRepository,
      gateway: EntityCaptureGateway(rest.client),
    );
    await c.open();
    await settle();
    if (c.kind != kind) await c.changeKind(kind);
    if (group != null) await c.moveTo(group);
    await settle();
    return c;
  }

  void write(CaptureController c, String text) =>
      c.entityChanged(text: text, links: const [], ignored: const []);

  group('income', () {
    test('stored once with an id of its own, told to the app, and undone', () async {
      final c = await open(CaptureKind.income);
      write(c, '1200 stipendio');
      expect(await c.storeEntity(), isTrue);
      final row = rest.incomes.single;
      expect(
          (row['description'], row['amount'], row['category'], row['wallet_id'], row['group_id']),
          ('stipendio', 1200, 'stipendio', 'w1', null));
      expect(row['user_id'], 'user-1');
      expect(c.receipt!.message, 'stipendio 1200 € in Personale');
      expect(native.calls, contains('seedsChanged'));
      await c.undoStored();
      expect(rest.incomes, isEmpty);
    });

    test('in a group: its wallet, no shares', () async {
      final c = await open(CaptureKind.income, group: 'g1');
      write(c, '30 vendita sedia');
      expect(await c.storeEntity(), isTrue);
      final row = rest.incomes.single;
      expect((row['group_id'], row['wallet_id'], row['category']), ('g1', 'wg', 'vendite'));
      expect(rest.splits, isEmpty);
    });

    test('answer lost: trying again adds nothing twice, also from another window', () async {
      final c = await open(CaptureKind.income);
      rest.loseAnswers['incomes'] = 1;
      write(c, '30 regalo');
      expect(await c.storeEntity(), isFalse);
      await settle();
      final again = await open(CaptureKind.income);
      expect(again.draft.text, '30 regalo');
      expect(await again.storeEntity(), isTrue);
      expect(rest.incomes, hasLength(1));
    });

    test('changed after it had arrived: says the first is there', () async {
      final c = await open(CaptureKind.income);
      rest.loseAnswers['incomes'] = 1;
      write(c, '30 regalo');
      expect(await c.storeEntity(), isFalse);
      write(c, '35 regalo nonna');
      expect(await c.storeEntity(), isFalse);
      expect(c.receipt!.message, contains('già salvata'));
      expect(rest.incomes.single['amount'], 30);
    });

    test('the category last given to the same words comes back', () async {
      final c = await open(CaptureKind.income);
      write(c, '10 Luca');
      await c.chooseForExpense(c.entity.expense.copyWith(incomeCategory: IncomeCategory.rimborso));
      expect(await c.storeEntity(), isTrue);
      write(c, '12 luca');
      expect(await c.storeEntity(), isTrue);
      expect(rest.incomes.map((r) => r['category']), ['rimborso', 'rimborso']);
      final later = await open(CaptureKind.income);
      expect(later.surroundings!.incomeCategories['luca'], IncomeCategory.rimborso);
    });

    test('without an amount, or a description, nothing is stored', () async {
      final c = await open(CaptureKind.income);
      write(c, 'stipendio');
      expect(await c.storeEntity(), isFalse);
      write(c, '1200');
      expect(await c.storeEntity(), isFalse);
      expect(c.entityFailure, contains('da dove'));
      expect(rest.incomes, isEmpty);
    });
  });

  group('event', () {
    final now = DateTime.now();
    final tomorrow = DateTime(now.year, now.month, now.day + 1);

    test('a document with the event in it, in UTC; undone, both go', () async {
      final c = await open(CaptureKind.event);
      write(c, 'Cena con Marco domani alle 20:30');
      expect(await c.storeEntity(), isTrue);
      final document = rest.documents.single;
      expect((document['title'], document['document_type'], document['user_id']),
          ('Cena con Marco', 'time_scenario', 'user-1'));
      final event = rest.events.single;
      expect((event['document_id'], event['scenario_type']), (document['id'], 'event'));
      expect(event['start_date'], endsWith('Z'));
      expect(DateTime.parse(event['start_date'] as String).toLocal(),
          DateTime(tomorrow.year, tomorrow.month, tomorrow.day, 20, 30));
      expect(event['metadata'], {'title': 'Cena con Marco'});
      expect(c.receipt!.message, 'Cena con Marco, Domani alle 20:30');
      expect(native.calls, contains('seedsChanged'));
      await c.undoStored();
      expect(rest.documents, isEmpty);
      expect(rest.events, isEmpty);
    });

    test('in a group it is of the group', () async {
      final c = await open(CaptureKind.event, group: 'g1');
      write(c, 'Riunione domani 9:00-10:30');
      expect(await c.storeEntity(), isTrue);
      expect((rest.documents.single['group_id'], rest.documents.single['user_id']), ('g1', null));
      expect(rest.events.single['end_date'], isNotNull);
    });

    for (final table in ['documents', 'time_scenarios']) {
      test('answer lost while writing $table: trying again adds nothing twice', () async {
        final c = await open(CaptureKind.event);
        rest.loseAnswers[table] = 1;
        write(c, 'Cena domani alle 20');
        expect(await c.storeEntity(), isFalse);
        expect(await c.storeEntity(), isTrue);
        expect((rest.documents.length, rest.events.length), (1, 1));
      });
    }

    test('changed when only its document had arrived: one, as it is now', () async {
      final c = await open(CaptureKind.event);
      rest.loseAnswers['documents'] = 1;
      write(c, 'Cena domani alle 20');
      expect(await c.storeEntity(), isFalse);
      write(c, 'Cena da Gino domani alle 21');
      expect(await c.storeEntity(), isTrue);
      expect(rest.documents.single['title'], 'Cena da Gino');
      expect(DateTime.parse(rest.events.single['start_date'] as String).toLocal().hour, 21);
      expect(rest.events.single['metadata'], {'title': 'Cena da Gino'});
    });

    test('chosen by hand, the day, the hour and the place count, and stay in the draft', () async {
      final c = await open(CaptureKind.event);
      write(c, 'Visita');
      expect(await c.storeEntity(), isFalse);
      expect(c.entityFailure, contains('Quando'));
      await c
          .chooseForEvent(EventChoices(day: DateTime(2030, 5, 3), time: 9 * 60, location: 'Roma'));
      await settle();
      final again = await open(CaptureKind.event);
      expect(again.entity.event.location, 'Roma');
      expect(await again.storeEntity(), isTrue);
      expect(DateTime.parse(rest.events.single['start_date'] as String).toLocal(),
          DateTime(2030, 5, 3, 9));
      expect(rest.events.single['location'], 'Roma');
    });
  });
}
