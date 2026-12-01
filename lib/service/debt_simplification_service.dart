import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:solducci/models/expense.dart';
import 'package:solducci/models/expense_form.dart';
import 'package:solducci/models/group.dart';
import 'package:solducci/models/split_type.dart';
import 'package:solducci/service/expense_service.dart';
import 'package:solducci/service/expense_service_cached.dart';
import 'package:solducci/service/group_service_cached.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Rappresenta un singolo movimento di saldo debito semplificato
class SimplifiedDebtTransaction {
  final String fromUserId;
  final String fromUserName;
  final String? fromAvatarUrl;
  final String toUserId;
  final String toUserName;
  final String? toAvatarUrl;
  final double amount;

  const SimplifiedDebtTransaction({
    required this.fromUserId,
    required this.fromUserName,
    this.fromAvatarUrl,
    required this.toUserId,
    required this.toUserName,
    this.toAvatarUrl,
    required this.amount,
  });
}

class DebtSimplificationService {
  /// Calcola i movimenti ottimali minimizzando le transazioni a partire da membri e spese
  static List<SimplifiedDebtTransaction> simplifyDebts({
    required List<GroupMember> members,
    required List<Expense> expenses,
    Map<int, List<Map<String, dynamic>>> splitsByExpense = const {},
  }) {
    if (members.length < 2) return [];

    final memberMap = <String, GroupMember>{for (final m in members) m.userId: m};
    final netBalances = <String, double>{for (final m in members) m.userId: 0.0};

    for (final exp in expenses) {
      final paidBy = exp.paidBy ?? exp.userId;
      if (paidBy == null || paidBy.isEmpty) continue;

      final splits = splitsByExpense[exp.id] ??
          ExpenseService.calculateSplits(
            expenseId: exp.id,
            expense: exp,
            members: members,
          );

      for (final split in splits) {
        final splitUserId = split['user_id'] as String;
        final splitAmount = (split['amount'] as num).toDouble();
        final isPaid = split['is_paid'] as bool? ?? (splitUserId == paidBy);

        if (splitUserId == paidBy || (isPaid && splitUserId == paidBy)) continue;

        netBalances[paidBy] = (netBalances[paidBy] ?? 0.0) + splitAmount;
        netBalances[splitUserId] = (netBalances[splitUserId] ?? 0.0) - splitAmount;
      }
    }

    // Separazione creditori e debitori
    final debtors = <String, double>{};
    final creditors = <String, double>{};

    for (final entry in netBalances.entries) {
      if (entry.value < -0.01) {
        debtors[entry.key] = entry.value.abs();
      } else if (entry.value > 0.01) {
        creditors[entry.key] = entry.value;
      }
    }

    final results = <SimplifiedDebtTransaction>[];

    // Matching Greedy Min-Cash-Flow
    while (debtors.isNotEmpty && creditors.isNotEmpty) {
      var maxDebtorId = debtors.keys.first;
      var maxDebt = debtors[maxDebtorId]!;
      for (final entry in debtors.entries) {
        if (entry.value > maxDebt) {
          maxDebt = entry.value;
          maxDebtorId = entry.key;
        }
      }

      var maxCreditorId = creditors.keys.first;
      var maxCredit = creditors[maxCreditorId]!;
      for (final entry in creditors.entries) {
        if (entry.value > maxCredit) {
          maxCredit = entry.value;
          maxCreditorId = entry.key;
        }
      }

      final transferAmount = math.min(maxDebt, maxCredit);
      if (transferAmount > 0.01) {
        final fromM = memberMap[maxDebtorId];
        final toM = memberMap[maxCreditorId];
        results.add(SimplifiedDebtTransaction(
          fromUserId: maxDebtorId,
          fromUserName: fromM?.nickname ?? fromM?.email?.split('@').first ?? 'Debitore',
          fromAvatarUrl: fromM?.avatarUrl,
          toUserId: maxCreditorId,
          toUserName: toM?.nickname ?? toM?.email?.split('@').first ?? 'Creditore',
          toAvatarUrl: toM?.avatarUrl,
          amount: double.parse(transferAmount.toStringAsFixed(2)),
        ));
      }

      debtors[maxDebtorId] = maxDebt - transferAmount;
      if (debtors[maxDebtorId]! <= 0.01) debtors.remove(maxDebtorId);

      creditors[maxCreditorId] = maxCredit - transferAmount;
      if (creditors[maxCreditorId]! <= 0.01) creditors.remove(maxCreditorId);
    }

    return results;
  }

  /// Calcola i movimenti ottimali caricando asincronamente membri e split da DB
  static Future<List<SimplifiedDebtTransaction>> computeSimplification({
    required String groupId,
    required List<Expense> expenses,
  }) async {
    try {
      final members = await GroupServiceCached().getGroupMembers(groupId);
      if (members.length < 2) return [];

      final splitsByExpense = <int, List<Map<String, dynamic>>>{};
      try {
        final expenseIds = expenses.map((e) => e.id).toList();
        if (expenseIds.isNotEmpty) {
          final res = await Supabase.instance.client
              .from('expense_splits')
              .select('expense_id, user_id, amount, is_paid')
              .inFilter('expense_id', expenseIds);
          for (final row in res as List) {
            final expId = (row['expense_id'] as num).toInt();
            splitsByExpense.putIfAbsent(expId, () => []).add(Map<String, dynamic>.from(row));
          }
        }
      } catch (e) {
        debugPrint('[DebtSimplificationService] Info: DB splits fallback: $e');
      }

      return simplifyDebts(
        members: members,
        expenses: expenses,
        splitsByExpense: splitsByExpense,
      );
    } catch (e) {
      debugPrint('[DebtSimplificationService] Errore semplificazione: $e');
      return [];
    }
  }

  /// Crea le transazioni "Saldo Debito Virtuale" nel gruppo
  static Future<bool> applySimplification({
    required String groupId,
    required List<SimplifiedDebtTransaction> transactions,
  }) async {
    try {
      final expenseService = ExpenseServiceCached();
      for (final tx in transactions) {
        final expense = Expense(
          id: 0,
          description: 'Saldo Debito Virtuale: ${tx.fromUserName} -> ${tx.toUserName}',
          amount: tx.amount,
          date: DateTime.now(),
          type: Tipologia.altro,
          groupId: groupId,
          paidBy: tx.fromUserId,
          userId: tx.fromUserId,
          splitType: SplitType.custom,
          splitData: {tx.toUserId: tx.amount},
        );
        await expenseService.createExpense(expense);
      }
      expenseService.refresh();
      return true;
    } catch (e) {
      debugPrint('[DebtSimplificationService] Errore applicazione saldo: $e');
      return false;
    }
  }
}
