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
}
