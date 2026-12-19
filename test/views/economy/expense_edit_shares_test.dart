import 'package:flutter_test/flutter_test.dart';
import 'package:solducci/models/expense.dart';
import 'package:solducci/models/expense_form.dart';
import 'package:solducci/models/expense_split.dart';
import 'package:solducci/models/group.dart';
import 'package:solducci/models/split_type.dart';
import 'package:solducci/service/expense_split_rules.dart';
import 'package:solducci/views/economy/expense_detail_view.dart';

void main() {
  final now = DateTime(2026, 12, 19);
  const a = 'user-a', b = 'user-b', c = 'user-c';

  GroupMember member(String id) => GroupMember(
        id: 'gm-$id',
        groupId: 'g1',
        userId: id,
        role: GroupRole.member,
        joinedAt: now,
      );
  // c è entrato nel gruppo dopo la spesa.
  final members = [member(a), member(b), member(c)];
  final memberIds = [a, b, c];

  Expense expense({
    double amount = 10.0,
    SplitType type = SplitType.equal,
    Map<String, double>? splitData,
  }) =>
      Expense(
        id: 1,
        description: 'Cena',
        amount: amount,
        date: now,
        type: Tipologia.ristorante,
        userId: a,
        groupId: 'g1',
        paidBy: a,
        splitType: type,
        splitData: splitData,
      );

  ExpenseSplit stored(String userId, double amount) => ExpenseSplit(
        id: 's-$userId',
        expenseId: '1',
        userId: userId,
        amount: amount,
        isPaid: userId == a,
        createdAt: now,
      );

  group('spesa senza splitData, quote solo nelle righe', () {
    final old = expense();
    final rows = [stored(a, 5.0), stored(b, 5.0)];

    test('il foglio parte dalle quote registrate, non da tutti i membri', () {
      final start = editSplitStart(expense: old, members: members, storedSplits: rows);
      expect(start.type, SplitType.equal);
      expect(start.shares, {a: 5.0, b: 5.0});
    });

    test('aprire e salvare senza toccare le quote non le riscrive', () {
      final start = editSplitStart(expense: old, members: members, storedSplits: rows);
      final data = editedSplitData(
        original: old,
        start: start,
        type: SplitType.equal,
        amount: 10.0,
        paidBy: a,
        memberIds: memberIds,
        included: start.shares.keys.toSet(),
        customShares: const {},
      );
      final saved = old.copyWith(amount: 10.0, paidBy: a, splitType: SplitType.equal, splitData: data);
      expect(ExpenseSplitRules.needsSplitRecalculation(old, saved), isFalse);
    });

    test('includere un membro riscrive le quote solo per gli inclusi', () {
      final start = editSplitStart(expense: old, members: members, storedSplits: rows);
      final data = editedSplitData(
        original: old,
        start: start,
        type: SplitType.equal,
        amount: 10.0,
        paidBy: a,
        memberIds: memberIds,
        included: {a, b, c},
        customShares: const {},
      );
      expect(data!.values.where((v) => v > 0).length, 3);
    });

    test('cambiare il pagatore manda gli inclusi, non tutti i membri', () {
      final start = editSplitStart(expense: old, members: members, storedSplits: rows);
      final data = editedSplitData(
        original: old,
        start: start,
        type: SplitType.equal,
        amount: 10.0,
        paidBy: b,
        memberIds: memberIds,
        included: start.shares.keys.toSet(),
        customShares: const {},
      );
      expect(data, {a: 5.0, b: 5.0, c: 0.0});
    });
  });

  group('quote personalizzate', () {
    test('somma uguale al totale al centesimo', () {
      expect(customSharesMatchTotal([3.34, 3.33, 3.33], 10.0), isTrue);
      expect(customSharesMatchTotal([0.1, 0.2], 0.3), isTrue);
    });

    test('scarto di qualche centesimo: non si salva', () {
      expect(customSharesMatchTotal([3.33, 3.33, 3.33], 10.0), isFalse);
      expect(customSharesMatchTotal([5.0, 5.04], 10.0), isFalse);
    });

    test('quote invariate non vengono riscritte', () {
      final original = expense(type: SplitType.custom, splitData: {a: 7.0, b: 3.0});
      final start = editSplitStart(
        expense: original,
        members: members,
        storedSplits: [stored(a, 7.0), stored(b, 3.0)],
      );
      expect(start.shares, {a: 7.0, b: 3.0});
      final data = editedSplitData(
        original: original,
        start: start,
        type: SplitType.custom,
        amount: 10.0,
        paidBy: a,
        memberIds: memberIds,
        included: const {},
        customShares: {a: 7.0, b: 3.0, c: 0.0},
      );
      expect(data, same(original.splitData));
    });
  });

  group('rilievi della revisione', () {
    test('quota di un ex membro: invariata, si salva senza riscrivere né controllare', () {
      // c ha lasciato il gruppo: i membri attuali sono a e b.
      final original = expense(amount: 30.0, type: SplitType.custom, splitData: {a: 10.0, b: 10.0, c: 10.0});
      final current = [member(a), member(b)];
      final start = editSplitStart(
        expense: original,
        members: current,
        storedSplits: [stored(a, 10.0), stored(b, 10.0), stored(c, 10.0)],
      );
      final data = editedSplitData(
        original: original,
        start: start,
        type: SplitType.custom,
        amount: 30.0,
        paidBy: a,
        memberIds: [a, b],
        included: start.included,
        customShares: {a: 10.0, b: 10.0},
      );
      expect(data, same(original.splitData));
    });

    test('Presta: passando a «Equamente» il pagatore parte incluso', () {
      final original = expense(amount: 30.0, type: SplitType.lend);
      final start = editSplitStart(
        expense: original,
        members: members,
        storedSplits: [stored(b, 15.0), stored(c, 15.0)],
      );
      expect(start.included, {a, b, c});
    });
  });

  group('Presta e Offri', () {
    test('il foglio parte dal tipo della spesa e salvando lo tiene', () {
      for (final type in [SplitType.lend, SplitType.offer]) {
        final original = expense(type: type);
        final start = editSplitStart(expense: original, members: members, storedSplits: const []);
        expect(start.type, type);
        final data = editedSplitData(
          original: original,
          start: start,
          type: start.type,
          amount: 10.0,
          paidBy: a,
          memberIds: memberIds,
          included: {a, b, c},
          customShares: const {},
        );
        final saved = original.copyWith(splitType: start.type, splitData: data);
        expect(saved.splitType, type);
        expect(ExpenseSplitRules.needsSplitRecalculation(original, saved), isFalse);
      }
    });

    test('nel dettaglio una spesa Presta non è «Divisione Equa»', () {
      expect(splitMethodLabel(SplitType.lend), isNot('Divisione Equa'));
      expect(splitMethodLabel(SplitType.equal), 'Divisione Equa');
      expect(splitMethodLabel(null), 'Divisione Equa');
    });

    test('per Offri il pagatore non «Ha anticipato»', () {
      expect(payerSummary(expense(type: SplitType.offer)), isNot(contains('anticipato')));
      expect(payerSummary(expense(type: SplitType.offer)), contains('offerto'));
      expect(payerSummary(expense()), contains('anticipato'));
    });
  });
}
