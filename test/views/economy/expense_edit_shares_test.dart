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

}
