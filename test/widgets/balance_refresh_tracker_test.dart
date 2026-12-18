import 'package:flutter_test/flutter_test.dart';
import 'package:solducci/models/expense.dart';
import 'package:solducci/models/expense_form.dart';
import 'package:solducci/views/expense_list.dart';

void main() {
  Expense expense(double amount, {String paidBy = 'u1'}) => Expense(
        id: 1,
        userId: 'u1',
        groupId: 'g1',
        paidBy: paidBy,
        amount: amount,
        description: 'Cena',
        type: Tipologia.ristorante,
        date: DateTime(2026, 12, 1),
      );

  group('BalanceRefreshTracker', () {
    test('recomputes when the stream delivers an edited expense with the same id and count', () {
      final tracker = BalanceRefreshTracker();
      final before = [expense(20)];
      expect(tracker.startIfChanged(before), isNotNull);

      // Same length, same first id: the old key did not change here.
      final edited = [expense(35, paidBy: 'u2')];
      expect(tracker.startIfChanged(edited), isNotNull);
    });

    test('does not recompute on a plain rebuild with the same list', () {
      final tracker = BalanceRefreshTracker();
      final list = [expense(20)];
      expect(tracker.startIfChanged(list), isNotNull);
      expect(tracker.startIfChanged(list), isNull);
      expect(tracker.startIfChanged(list), isNull);
    });

    test('recomputes when the scope changes on the same list', () {
      final tracker = BalanceRefreshTracker();
      final list = [expense(20)];
      expect(tracker.startIfChanged(list, 'wallet-a'), isNotNull);
      expect(tracker.startIfChanged(list, 'wallet-a'), isNull);
      expect(tracker.startIfChanged(list, 'wallet-b'), isNotNull);
    });

    test('only the newest computation may apply its result', () {
      final tracker = BalanceRefreshTracker();
      final first = tracker.startIfChanged([expense(20)])!;
      final second = tracker.startIfChanged([expense(30)])!;
      expect(tracker.isLatest(first), isFalse);
      expect(tracker.isLatest(second), isTrue);
    });

    test('reset forgets the last list and voids running computations', () {
      final tracker = BalanceRefreshTracker();
      final list = [expense(20)];
      final ticket = tracker.startIfChanged(list)!;
      tracker.reset();
      expect(tracker.isLatest(ticket), isFalse);
      expect(tracker.startIfChanged(list), isNotNull);
    });
  });
}
