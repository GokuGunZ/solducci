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

    test('a negative amount still adds up', () {
      final shares = ExpenseSplitRules.equalShares(-0.10, members);
      expect(sum(shares.values), closeTo(-0.10, 1e-9));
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

  group('3 · expenses without split rows follow their own split', () {
    Map<String, dynamic> row(String payer, double amount,
            {String type = 'equal', Map<String, double>? data}) =>
        {
          'id': 1,
          'group_id': 'g1',
          'paid_by': payer,
          'user_id': payer,
          'amount': amount,
          'split_type': type,
          'split_data': data,
        };

    test('I paid 30 € for A and B only: C owes me nothing', () {
      final balances = ExpenseSplitRules.pairwiseBalances(
        currentUserId: a,
        splitRows: const [],
        expenseRows: [row(a, 30, data: {a: 15, b: 15, c: 0})],
        memberIds: members,
      );
      expect(balances, {b: 15.0});
    });

    test('B paid for A and B only: I owe B half', () {
      final balances = ExpenseSplitRules.pairwiseBalances(
        currentUserId: a,
        splitRows: const [],
        expenseRows: [row(b, 30, data: {a: 15, b: 15, c: 0})],
        memberIds: members,
      );
      expect(balances, {b: -15.0});
    });

    test('B paid for B and C only: I owe nothing', () {
      final balances = ExpenseSplitRules.pairwiseBalances(
        currentUserId: a,
        splitRows: const [],
        expenseRows: [row(b, 30, data: {a: 0, b: 15, c: 15})],
        memberIds: members,
      );
      expect(balances, isEmpty);
    });

    test('amounts stored as text in split_data are read like the model does', () {
      final balances = ExpenseSplitRules.pairwiseBalances(
        currentUserId: a,
        splitRows: const [],
        expenseRows: [
          {...row(a, 30, type: 'custom'), 'split_data': {a: '10', b: '20'}},
        ],
        memberIds: members,
      );
      expect(balances, {b: 20.0});
    });

    test('custom amounts are used as they are', () {
      final balances = ExpenseSplitRules.pairwiseBalances(
        currentUserId: a,
        splitRows: const [],
        expenseRows: [row(a, 30, type: 'custom', data: {a: 5, b: 20, c: 5})],
        memberIds: members,
      );
      expect(balances, {b: 20.0, c: 5.0});
    });

    test('no participants chosen: split among all members, adding up', () {
      final balances = ExpenseSplitRules.pairwiseBalances(
        currentUserId: a,
        splitRows: const [],
        expenseRows: [row(a, 10)],
        memberIds: members,
      );
      expect(balances.values.toList()..sort(), [3.33, 3.33]);
    });

    test('an expense with split rows is taken from its rows only', () {
      final balances = ExpenseSplitRules.pairwiseBalances(
        currentUserId: a,
        splitRows: [
          {
            'id': 's1',
            'expense_id': 1,
            'user_id': b,
            'amount': 12.0,
            'is_paid': false,
            'created_at': '2026-12-01T00:00:00Z',
            'expenses': {'paid_by': a, 'user_id': a},
          },
        ],
        expenseRows: [row(a, 30)],
        memberIds: members,
      );
      expect(balances, {b: 12.0});
    });
  });

  group('4 · an edit from another phone', () {
    test('shares are rewritten before the expense, so its change event sees them', () {
      final before = expense(splitData: {a: 10, b: 10, c: 10});
      final after = expense(amount: 45, splitData: {a: 15, b: 15, c: 15});
      final steps = ExpenseSplitRules.updateSteps(before, after);
      expect(steps, [
        ExpenseUpdateStep.deleteSplits,
        ExpenseUpdateStep.insertSplits,
        ExpenseUpdateStep.updateExpense,
      ]);
    });

    test('offer and group-to-personal also clear shares first', () {
      expect(ExpenseSplitRules.updateSteps(expense(), expense(splitType: SplitType.offer)),
          [ExpenseUpdateStep.deleteSplits, ExpenseUpdateStep.updateExpense]);
      expect(ExpenseSplitRules.updateSteps(expense(), expense(groupId: null, splitType: null)),
          [ExpenseUpdateStep.deleteSplits, ExpenseUpdateStep.updateExpense]);
    });

    test('an incoming expense with different shares drops its cached splits', () {
      final cached = [expense(splitData: {a: 10, b: 10, c: 10})];
      final incoming = [expense(splitData: {a: 15, b: 15, c: 0})];
      expect(ExpenseSplitRules.expensesWithChangedShares(cached, incoming), {7});
    });

    test('a new expense, or one now in a group, drops its cached splits too', () {
      expect(ExpenseSplitRules.expensesWithChangedShares(const [], [expense()]), {7});
      expect(
          ExpenseSplitRules.expensesWithChangedShares(
              [expense(groupId: null, splitType: null)], [expense()]),
          {7});
    });

    test('an unchanged expense keeps its cached splits', () {
      final same = [expense(splitData: {a: 10, b: 10, c: 10})];
      final incoming = [expense(splitData: {a: 10, b: 10, c: 10})..description = 'Pizza'];
      expect(ExpenseSplitRules.expensesWithChangedShares(same, incoming), isEmpty);
    });
  });
}
