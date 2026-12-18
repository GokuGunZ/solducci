import 'package:flutter_test/flutter_test.dart';
import 'package:solducci/models/expense.dart';
import 'package:solducci/models/expense_form.dart';
import 'package:solducci/models/split_type.dart';
import 'package:solducci/service/expense_split_rules.dart';

void main() {
  const a = 'user-a';
  const b = 'user-b';
  const c = 'user-c';
  const members = [a, b, c];

  Expense expense({
    double amount = 30,
    SplitType? splitType = SplitType.equal,
    Map<String, double>? splitData,
    String paidBy = a,
    String? groupId = 'g1',
  }) =>
      Expense(
        id: 7,
        description: 'Cena',
        amount: amount,
        date: DateTime(2026, 12, 1),
        type: Tipologia.ristorante,
        userId: a,
        groupId: groupId,
        paidBy: paidBy,
        splitType: splitType,
        splitData: splitData,
      );

  double sum(Iterable<double> values) => values.fold(0.0, (x, y) => x + y);

  group('1 · changing only who is excluded rewrites the shares', () {
    test('equal split, same amount and payer, C excluded afterwards', () {
      final before = expense(splitData: {a: 10, b: 10, c: 10});
      final after = expense(splitData: {a: 15, b: 15, c: 0});
      expect(ExpenseSplitRules.needsSplitRecalculation(before, after), isTrue);
      expect(ExpenseSplitRules.updateSteps(before, after),
          containsAll([ExpenseUpdateStep.deleteSplits, ExpenseUpdateStep.insertSplits]));
    });

    test('equal split saved without participants, then with C excluded', () {
      final before = expense();
      final after = expense(splitData: {a: 15, b: 15, c: 0});
      expect(ExpenseSplitRules.needsSplitRecalculation(before, after), isTrue);
    });

    test('nothing that changes the shares: no rewrite', () {
      final before = expense(splitData: {a: 15, b: 15, c: 0});
      final after = expense(splitData: {a: 15, b: 15});
      expect(ExpenseSplitRules.needsSplitRecalculation(before, after), isFalse);
      expect(ExpenseSplitRules.updateSteps(before, after), [ExpenseUpdateStep.updateExpense]);
    });
  });

  group('2 · equal shares add up to the amount', () {
    test('10 € among three: 3,34 + 3,33 + 3,33', () {
      final shares = ExpenseSplitRules.shares(
          amount: 10, splitType: SplitType.equal, splitData: null, paidBy: a, memberIds: members);
      expect(sum(shares.values), closeTo(10, 1e-9));
      expect(shares.values.toList()..sort(), [3.33, 3.33, 3.34]);
    });

    test('the extra cent goes to the same person whatever the member order', () {
      final one = ExpenseSplitRules.shares(
          amount: 10, splitType: SplitType.equal, splitData: null, paidBy: a, memberIds: [a, b, c]);
      final other = ExpenseSplitRules.shares(
          amount: 10, splitType: SplitType.equal, splitData: null, paidBy: a, memberIds: [c, b, a]);
      expect(one, other);
    });

    test('participants chosen with rounded amounts (3,33 × 3) still add up', () {
      final shares = ExpenseSplitRules.shares(
          amount: 10,
          splitType: SplitType.equal,
          splitData: {a: 3.33, b: 3.33, c: 3.33},
          paidBy: a,
          memberIds: members);
      expect(sum(shares.values), closeTo(10, 1e-9));
    });

    test('excluded members get no share', () {
      final shares = ExpenseSplitRules.shares(
          amount: 10,
          splitType: SplitType.equal,
          splitData: {a: 5, b: 5, c: 0},
          paidBy: a,
          memberIds: members);
      expect(shares, {a: 5.0, b: 5.0});
    });

    test('lend: 10 € advanced for two people adds up', () {
      final shares = ExpenseSplitRules.shares(
          amount: 10.01, splitType: SplitType.lend, splitData: null, paidBy: a, memberIds: members);
      expect(shares.keys, unorderedEquals([b, c]));
      expect(sum(shares.values), closeTo(10.01, 1e-9));
    });

    test('rows for expense_splits add up and mark the payer as paid', () {
      final rows = ExpenseSplitRules.splitRows(
          expenseId: 7, expense: expense(amount: 10), memberIds: members);
      expect(sum(rows.map((r) => r['amount'] as double)), closeTo(10, 1e-9));
      expect(rows.firstWhere((r) => r['user_id'] == a)['is_paid'], isTrue);
    });
  });
}
