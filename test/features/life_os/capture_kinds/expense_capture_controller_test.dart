import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solducci/features/life_os/data/capture_kinds/entity_capture_gateway.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/capture_kind.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/expense_choices.dart';
import 'package:solducci/features/life_os/external_capture/capture_controller.dart';
import 'package:solducci/features/life_os/external_capture/capture_destinations.dart';
import 'package:solducci/features/life_os/external_capture/capture_session.dart';
import 'package:solducci/features/life_os/external_capture/capture_store.dart';
import 'package:solducci/models/expense_form.dart';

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

  Future<CaptureController> open({String? group}) async {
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
    if (c.kind != CaptureKind.expense) await c.changeKind(CaptureKind.expense);
    if (group != null) await c.moveTo(group);
    await settle();
    return c;
  }

  void write(CaptureController c, String text) =>
      c.entityChanged(text: text, links: const [], ignored: const []);

  num total() => rest.splits.fold<int>(0, (s, r) => s + ((r['amount'] as num) * 100).round()) / 100;

  test('personal: stored once with its key, told to the app, and undone', () async {
    final c = await open();
    write(c, '12,50 pizza');
    expect(await c.storeEntity(), isTrue);
    final row = rest.expenses.single;
    expect((row['description'], row['amount'], row['wallet_id'], row['group_id']),
        ('pizza', 12.5, 'w1', null));
    expect(row['capture_id'], isNotNull);
    expect(rest.splits, isEmpty);
    expect(c.receipt!.message, 'pizza 12,50 € in Personale');
    expect(c.draft.isEmpty, isTrue);
    expect(native.calls, contains('seedsChanged'));

    await c.undoStored();
    expect(rest.expenses, isEmpty);
  });

  test('in a group: paid by me, shares that add up, the wallet of the group', () async {
    final c = await open(group: 'g1');
    write(c, '10 cena');
    expect(await c.storeEntity(), isTrue);
    final row = rest.expenses.single;
    expect((row['group_id'], row['paid_by'], row['wallet_id']), ('g1', 'user-1', 'wg'));
    expect(rest.splits.map((s) => s['user_id']), {'user-1', 'u2', 'u3'});
    expect(total(), 10);

    await c.undoStored();
    expect(rest.splits, isEmpty);
  });

  for (final table in ['expenses', 'expense_splits']) {
    test('answer lost while writing $table: trying again adds nothing twice', () async {
      final c = await open(group: 'g1');
      rest.loseAnswers[table] = 1;
      write(c, '10 cena');
      expect(await c.storeEntity(), isFalse);
      expect(c.draft.text, '10 cena');

      // Even after the window was closed
      await settle();
      final again = await open();
      expect(again.draft.text, '10 cena');
      expect(await again.storeEntity(), isTrue);
      expect(rest.expenses, hasLength(1));
      expect(rest.splits, hasLength(3));
      expect(total(), 10);
    });
  }

  test('no connection between the expense and its shares: completed on trying again', () async {
    final c = await open(group: 'g1');
    rest.unreachable.add('expense_splits');
    write(c, '10 cena');
    expect(await c.storeEntity(), isFalse);
    expect(rest.expenses, hasLength(1));
    expect(rest.splits, isEmpty);

    rest.unreachable.clear();
    expect(await c.storeEntity(), isTrue);
    expect(rest.expenses, hasLength(1));
    expect(total(), 10);
  });

  test('changed after losing the shares: the old amount is not kept with the new shares', () async {
    final c = await open(group: 'g1');
    rest.unreachable.add('expense_splits');
    write(c, '10 cena');
    await c.storeEntity();
    rest.unreachable.clear();
    write(c, '20 cena');
    // The first had arrived and is completed; the new one waits for another send
    expect(await c.storeEntity(), isFalse);
    expect(c.receipt!.message, 'La versione precedente è già salvata');
    expect((rest.expenses.single['amount'], total()), (10, 10));
    expect(await c.storeEntity(), isTrue);
    expect(rest.expenses.map((e) => e['amount']), [10, 20]);
    expect(total(), 30);
  });

  test('an old attempt arriving late gives way to what is written now', () async {
    final c = await open(group: 'g1');
    rest.offline = true;
    write(c, '10 cena');
    await c.storeEntity();
    rest.offline = false;
    write(c, '20 cena');
    var late = false;
    rest.before = (r) async {
      if (late || r.method != 'POST' || !r.url.path.endsWith('expenses')) return;
      late = true;
      rest.expenses.add({
        'id': 77,
        'capture_id': c.entity.plan!.ids.single,
        'description': 'cena',
        'amount': 10,
      });
    };
    expect(await c.storeEntity(), isTrue);
    expect(rest.expenses.single['amount'], 20);
    expect(total(), 20);
  });

  test('shares refused: nothing is left, and it is said', () async {
    final c = await open(group: 'g1');
    rest.refuseSplits = true;
    write(c, '10 cena');
    expect(await c.storeEntity(), isFalse);
    expect(rest.expenses, isEmpty);
    expect(c.entityFailure, contains('quote'));
    expect(c.draft.text, '10 cena');
  });

  test('before the database is updated nothing is stored, and it is said', () async {
    final c = await open();
    rest.knowsCaptureId = false;
    write(c, '10 cena');
    for (var i = 0; i < 2; i++) {
      expect(await c.storeEntity(), isFalse);
      expect(c.entityFailure, contains('non è ancora attiva'));
    }
    expect(rest.expenses, isEmpty);
    expect(c.draft.text, '10 cena');
  });

  test('without the members a group expense does not leave; a personal one needs none', () async {
    rest.unreachable.add('group_members');
    final c = await open(group: 'g1');
    write(c, '10 cena');
    expect(await c.storeEntity(), isFalse);
    expect(c.entityFailure, contains('Membri non disponibili'));
    expect(rest.expenses, isEmpty);
  });

  test('without the wallets it is stored with none', () async {
    rest.unreachable.add('wallets');
    final c = await open();
    expect(c.surroundings!.wallets, isNull);
    write(c, '10 cena');
    expect(await c.storeEntity(), isTrue);
    expect(rest.expenses.single.containsKey('wallet_id'), isFalse);
  });

  test('an amount not clear is not guessed', () async {
    final c = await open();
    write(c, '2 pizze 15');
    expect(await c.storeEntity(), isFalse);
    expect(rest.expenses, isEmpty);
  });

  test('the category is the one last given to the same description', () async {
    rest.expenses.addAll([
      {
        'id': 1,
        'user_id': 'user-1',
        'group_id': null,
        'description': 'Pizza',
        'type': 'ristorante'
      },
      {'id': 2, 'user_id': 'user-1', 'group_id': null, 'description': 'pizza', 'type': 'cibo'},
      {
        'id': 3,
        'user_id': 'user-1',
        'group_id': null,
        'description': 'etf',
        'type': 'investimento'
      },
    ]);
    final c = await open();
    expect(c.surroundings!.usualCategory('PIZZA '), Tipologia.ristorante);
    expect(c.surroundings!.usualCategory('etf'), isNull);
  });

  test('another destination: its wallets, and no choices of the one before', () async {
    final c = await open();
    await c.chooseForExpense(const ExpenseChoices(category: Tipologia.cibo, walletId: 'w1'));
    await c.moveTo('g1');
    await settle();
    expect(c.entity.expense, const ExpenseChoices(category: Tipologia.cibo));
    expect(c.notice, contains('Portafoglio'));
    expect(c.surroundings!.wallet(null)!.id, 'wg');
  });
}
