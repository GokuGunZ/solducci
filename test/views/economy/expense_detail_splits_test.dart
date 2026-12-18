import 'package:flutter_test/flutter_test.dart';
import 'package:solducci/models/expense.dart';
import 'package:solducci/models/expense_form.dart';
import 'package:solducci/models/expense_split.dart';
import 'package:solducci/models/group.dart';
import 'package:solducci/models/split_type.dart';
import 'package:solducci/views/economy/expense_detail_view.dart';

double _sum(Map<String, double> m) =>
    double.parse(m.values.fold(0.0, (a, b) => a + b).toStringAsFixed(2));

void main() {
  final now = DateTime(2026, 12, 18);
  const a = 'user-a', b = 'user-b', c = 'user-c';

  GroupMember member(String id) => GroupMember(
        id: 'gm-$id',
        groupId: 'g1',
        userId: id,
        role: GroupRole.member,
        joinedAt: now,
      );
  final members = [member(a), member(b), member(c)];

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

  group('equalSplitInCents', () {
    test('10 € in tre fa 10 €, non 9,99 €', () {
      final s = equalSplitInCents(10.0, [a, b, c]);
      expect(_sum(s), 10.0);
      expect(s.values.toSet(), {3.34, 3.33});
    });

    test('20 € in tre fa 20 €', () {
      expect(_sum(equalSplitInCents(20.0, [a, b, c])), 20.0);
    });

    test('importo negativo: la somma resta il totale', () {
      expect(_sum(equalSplitInCents(-10.0, [a, b, c])), -10.0);
    });

    test('importo divisibile: quote uguali', () {
      expect(equalSplitInCents(9.0, [a, b, c]), {a: 3.0, b: 3.0, c: 3.0});
    });
  });

  group('resolveDisplaySplits', () {
    test('mostra le quote registrate (le stesse dei saldi)', () {
      final s = resolveDisplaySplits(
        expense: expense(),
        members: members,
        storedSplits: [stored(a, 5.0), stored(b, 5.0)],
      );
      expect(s, {a: 5.0, b: 5.0});
    });

    test('senza quote registrate rispetta gli esclusi in splitData', () {
      final s = resolveDisplaySplits(
        expense: expense(splitData: {a: 5.0, b: 5.0, c: 0.0}),
        members: members,
        storedSplits: const [],
      );
      expect(s, {a: 5.0, b: 5.0});
    });

    test('senza quote né splitData divide fra tutti al centesimo', () {
      final s = resolveDisplaySplits(
        expense: expense(),
        members: members,
        storedSplits: const [],
      );
      expect(s.keys.toSet(), {a, b, c});
      expect(_sum(s), 10.0);
    });

    test('offerta: nessuna quota', () {
      final s = resolveDisplaySplits(
        expense: expense(type: SplitType.offer),
        members: members,
        storedSplits: const [],
      );
      expect(s, isEmpty);
    });
  });
}
