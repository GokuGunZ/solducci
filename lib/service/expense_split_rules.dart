import 'package:solducci/models/expense.dart';
import 'package:solducci/models/expense_split.dart';
import 'package:solducci/models/split_type.dart';

/// Rules that turn a group expense into the shares each member owes, shared by
/// [ExpenseService] and [ExpenseServiceCached]. Pure: no database access.
class ExpenseSplitRules {
  ExpenseSplitRules._();

  /// Shares of [amount] for each user, by split type.
  static Map<String, double> shares({
    required double amount,
    required SplitType? splitType,
    required Map<String, double>? splitData,
    required String? paidBy,
    required List<String> memberIds,
  }) {
    switch (splitType ?? SplitType.equal) {
      case SplitType.equal:
        // Split data says who takes part; the amounts are worked out again so
        // that they add up (the forms may send 3,33 × 3 for 10 €).
        final chosen = _positiveEntries(splitData).keys.toList();
        return equalShares(amount, chosen.isNotEmpty ? chosen : memberIds);
      case SplitType.custom:
        return _positiveEntries(splitData);
      case SplitType.lend:
        return equalShares(amount, memberIds.where((id) => id != paidBy).toList());
      case SplitType.offer:
        return {};
    }
  }

  /// [amount] split in whole cents among [userIds], adding up exactly. The cents
  /// left over go one each to the first users by id, so the result does not
  /// depend on the order of [userIds].
  static Map<String, double> equalShares(double amount, List<String> userIds) {
    final ids = userIds.toSet().toList()..sort();
    if (ids.isEmpty) return {};
    final cents = (amount * 100).round();
    final sign = cents < 0 ? -1 : 1;
    final base = cents.abs() ~/ ids.length;
    final extra = cents.abs() % ids.length;
    return {
      for (var i = 0; i < ids.length; i++) ids[i]: sign * (base + (i < extra ? 1 : 0)) / 100,
    };
  }

  /// Rows for `expense_splits`: one per share, the payer's own share paid.
  static List<Map<String, dynamic>> splitRows({
    required int expenseId,
    required Expense expense,
    required List<String> memberIds,
  }) {
    final type = expense.splitType ?? SplitType.equal;
    return shares(
      amount: expense.amount,
      splitType: type,
      splitData: expense.splitData,
      paidBy: expense.paidBy,
      memberIds: memberIds,
    ).entries.map((share) => {
          'expense_id': expenseId,
          'user_id': share.key,
          'amount': share.value,
          'is_paid': type != SplitType.lend && share.key == expense.paidBy,
        }).toList();
  }

  /// Whether an edit changes who owes what, so `expense_splits` must be rewritten.
  static bool needsSplitRecalculation(Expense original, Expense updated) {
    if ((original.amount - updated.amount).abs() > 0.001) return true;
    if (original.splitType != updated.splitType) return true;
    if (original.paidBy != updated.paidBy) return true;

    // For every type: an equal split keeps who takes part here, with 0 for
    // the excluded, so excluding someone changes only this map.
    final before = _positiveEntries(original.splitData);
    final after = _positiveEntries(updated.splitData);
    if (before.length != after.length) return true;
    for (final entry in before.entries) {
      final other = after[entry.key];
      if (other == null || (other - entry.value).abs() > 0.001) return true;
    }
    return false;
  }

  static Map<String, double> _positiveEntries(Map<String, double>? data) => {
        for (final entry in (data ?? const <String, double>{}).entries)
          if (entry.value > 0) entry.key: entry.value,
      };

  /// Writes an edit needs, in the order to run them. Shares come first: other
  /// phones recompute balances when the expense row changes, and by then the
  /// new shares must already be in place.
  static List<ExpenseUpdateStep> updateSteps(Expense original, Expense updated) {
    final steps = <ExpenseUpdateStep>[];
    if (updated.groupId != null) {
      if (updated.splitType == SplitType.offer) {
        steps.add(ExpenseUpdateStep.deleteSplits);
      } else if (updated.splitType != null && needsSplitRecalculation(original, updated)) {
        steps.addAll([ExpenseUpdateStep.deleteSplits, ExpenseUpdateStep.insertSplits]);
      }
    } else if (original.groupId != null) {
      steps.add(ExpenseUpdateStep.deleteSplits);
    }
    return steps..add(ExpenseUpdateStep.updateExpense);
  }

  /// Ids of [incoming] expenses whose shares may differ from the [cached] copy:
  /// new ones, and those edited in a way that rewrites their split rows.
  static Set<int> expensesWithChangedShares(List<Expense> cached, List<Expense> incoming) {
    final known = {for (final expense in cached) expense.id: expense};
    return {
      for (final expense in incoming)
        if (known[expense.id] == null ||
            known[expense.id]!.groupId != expense.groupId ||
            needsSplitRecalculation(known[expense.id]!, expense))
          expense.id,
    };
  }

  /// Net balance of [currentUserId] with each other member: positive, they owe
  /// you; negative, you owe them.
  ///
  /// [splitRows] are `expense_splits` rows joined with their expense under
  /// `expenses` (paid_by, user_id). [expenseRows] are the group's expenses
  /// (id, paid_by, user_id, amount, split_type, split_data): those with no
  /// split row are worked out here.
  static Map<String, double> pairwiseBalances({
    required String currentUserId,
    required List<dynamic> splitRows,
    required List<dynamic> expenseRows,
    required List<String> memberIds,
  }) {
    final balances = <String, double>{};

    void owe(String payer, String debtor, double amount) {
      if (payer == currentUserId && debtor != currentUserId) {
        balances[debtor] = (balances[debtor] ?? 0.0) + amount;
      } else if (debtor == currentUserId && payer != currentUserId) {
        balances[payer] = (balances[payer] ?? 0.0) - amount;
      }
    }

    final handled = <String>{};
    for (final row in splitRows) {
      final map = row as Map<String, dynamic>;
      handled.add(map['expense_id'].toString());
      final split = ExpenseSplit.fromMap(map);
      if (split.isPaid) continue;
      final expense = map['expenses'] as Map<String, dynamic>;
      final paidBy = (expense['paid_by'] as String?) ?? (expense['user_id'] as String?);
      if (paidBy == null) continue;
      owe(paidBy, split.userId, split.amount);
    }

    // Expenses with no split row: the same shares their rows would have had.
    for (final row in expenseRows) {
      final map = row as Map<String, dynamic>;
      if (handled.contains(map['id'].toString())) continue;
      final paidBy = (map['paid_by'] as String?) ?? (map['user_id'] as String?);
      if (paidBy == null) continue;
      final amount = (map['amount'] as num?)?.toDouble() ?? 0.0;
      if (amount <= 0) continue;
      final type = map['split_type'] as String?;
      final rawData = map['split_data'];

      shares(
        amount: amount,
        splitType: type == null ? null : SplitType.fromValue(type),
        splitData: rawData is Map
            ? {
                for (final entry in rawData.entries)
                  entry.key.toString(): entry.value is num
                      ? (entry.value as num).toDouble()
                      : double.tryParse('${entry.value}') ?? 0.0,
              }
            : null,
        paidBy: paidBy,
        memberIds: memberIds,
      ).forEach((userId, share) => owe(paidBy, userId, share));
    }
    return balances;
  }
}

/// One database write of [ExpenseSplitRules.updateSteps].
enum ExpenseUpdateStep { updateExpense, deleteSplits, insertSplits }
