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

/// Rappresenta un singolo movimento di debito/credito tra due membri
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

/// Risultato completo del piano di semplificazione: situazione precedente,
/// situazione semplificata e movimenti virtuali correttivi da applicare.
class DebtSimplificationPlan {
  final List<SimplifiedDebtTransaction> previousPairwise;
  final List<SimplifiedDebtTransaction> simplifiedPairwise;
  final List<SimplifiedDebtTransaction> virtualAdjustments;
  final double totalMovedBefore;
  final double totalMovedAfter;

  const DebtSimplificationPlan({
    required this.previousPairwise,
    required this.simplifiedPairwise,
    required this.virtualAdjustments,
    required this.totalMovedBefore,
    required this.totalMovedAfter,
  });

  bool get hasSimplification => virtualAdjustments.isNotEmpty;
}

class DebtSimplificationService {
  static String _memberDisplayName(GroupMember? member) {
    if (member == null) return 'Membro';
    final nick = member.nickname?.trim();
    if (nick != null && nick.isNotEmpty && nick != 'Unknown') return nick;
    final emailPrefix = member.email?.split('@').first.trim();
    if (emailPrefix != null && emailPrefix.isNotEmpty) return emailPrefix;
    return 'Membro';
  }

  /// Chiave canonica ordinata (a < b) per memorizzare il saldo bilaterale tra due utenti.
  /// Convenzione: valore > 0 significa che `a` deve soldi a `b`;
  /// valore < 0 significa che `b` deve soldi ad `a`.
  static String _pairKey(String a, String b) =>
      a.compareTo(b) < 0 ? '$a|$b' : '$b|$a';

  static void _addPairwiseDebt(
    Map<String, double> pairwise,
    String debtorId,
    String creditorId,
    double amount,
  ) {
    if (debtorId == creditorId || amount.abs() < 0.0001) return;
    final key = _pairKey(debtorId, creditorId);
    final sign = debtorId.compareTo(creditorId) < 0 ? 1.0 : -1.0;
    pairwise[key] = (pairwise[key] ?? 0.0) + sign * amount;
  }

  static List<SimplifiedDebtTransaction> _pairwiseMapToList(
    Map<String, double> pairwise,
    Map<String, GroupMember> memberMap,
  ) {
    final list = <SimplifiedDebtTransaction>[];
    for (final entry in pairwise.entries) {
      final val = entry.value;
      if (val.abs() < 0.01) continue;
      final parts = entry.key.split('|');
      final a = parts[0];
      final b = parts[1];
      final fromId = val > 0 ? a : b;
      final toId = val > 0 ? b : a;
      final fromM = memberMap[fromId];
      final toM = memberMap[toId];
      list.add(SimplifiedDebtTransaction(
        fromUserId: fromId,
        fromUserName: _memberDisplayName(fromM),
        fromAvatarUrl: fromM?.avatarUrl,
        toUserId: toId,
        toUserName: _memberDisplayName(toM),
        toAvatarUrl: toM?.avatarUrl,
        amount: double.parse(val.abs().toStringAsFixed(2)),
      ));
    }
    list.sort((x, y) => y.amount.compareTo(x.amount));
    return list;
  }

  /// Calcola il piano completo di semplificazione a partire da membri e spese
  static DebtSimplificationPlan buildSimplificationPlan({
    required List<GroupMember> members,
    required List<Expense> expenses,
    Map<int, List<Map<String, dynamic>>> splitsByExpense = const {},
  }) {
    if (members.length < 2) {
      return const DebtSimplificationPlan(
        previousPairwise: [],
        simplifiedPairwise: [],
        virtualAdjustments: [],
        totalMovedBefore: 0,
        totalMovedAfter: 0,
      );
    }

    final memberMap = <String, GroupMember>{for (final m in members) m.userId: m};
    final netBalances = <String, double>{for (final m in members) m.userId: 0.0};
    final beforePairwise = <String, double>{};

    for (final exp in expenses) {
      final paidBy = exp.paidBy ?? exp.userId;
      if (paidBy == null || paidBy.isEmpty || !memberMap.containsKey(paidBy)) {
        continue;
      }

      final dbSplits = splitsByExpense[exp.id];
      final splits = (dbSplits != null && dbSplits.isNotEmpty)
          ? dbSplits
          : ExpenseService.calculateSplits(
              expenseId: exp.id,
              expense: exp,
              members: members,
            );

      for (final split in splits) {
        final splitUserId = split['user_id'] as String;
        final splitAmount = (split['amount'] as num).toDouble();
        final isPaid = split['is_paid'] as bool? ?? false;

        if (isPaid) continue;
        if (splitUserId == paidBy || !memberMap.containsKey(splitUserId)) {
          continue;
        }

        netBalances[paidBy] = (netBalances[paidBy] ?? 0.0) + splitAmount;
        netBalances[splitUserId] =
            (netBalances[splitUserId] ?? 0.0) - splitAmount;
        _addPairwiseDebt(beforePairwise, splitUserId, paidBy, splitAmount);
      }
    }

    final previousList = _pairwiseMapToList(beforePairwise, memberMap);
    final totalMovedBefore =
        previousList.fold(0.0, (sum, tx) => sum + tx.amount);

    // Separazione creditori e debitori netti
    final debtors = <String, double>{};
    final creditors = <String, double>{};

    for (final entry in netBalances.entries) {
      if (entry.value < -0.01) {
        debtors[entry.key] = entry.value.abs();
      } else if (entry.value > 0.01) {
        creditors[entry.key] = entry.value;
      }
    }

    final afterPairwise = <String, double>{};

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
        _addPairwiseDebt(
          afterPairwise,
          maxDebtorId,
          maxCreditorId,
          transferAmount,
        );
      }

      debtors[maxDebtorId] = maxDebt - transferAmount;
      if (debtors[maxDebtorId]! <= 0.01) debtors.remove(maxDebtorId);

      creditors[maxCreditorId] = maxCredit - transferAmount;
      if (creditors[maxCreditorId]! <= 0.01) creditors.remove(maxCreditorId);
    }

    final simplifiedList = _pairwiseMapToList(afterPairwise, memberMap);
    final totalMovedAfter =
        simplifiedList.fold(0.0, (sum, tx) => sum + tx.amount);

    // Calcola le transazioni correttive virtuali (delta = after - before) per ogni coppia
    // Se `a` deve dare `delta` in più a `b`, `b` figura come paidBy verso `a`.
    final allKeys = <String>{...beforePairwise.keys, ...afterPairwise.keys};
    final virtualAdjustments = <SimplifiedDebtTransaction>[];

    for (final key in allKeys) {
      final beforeVal = beforePairwise[key] ?? 0.0;
      final afterVal = afterPairwise[key] ?? 0.0;
      final delta = afterVal - beforeVal;
      if (delta.abs() < 0.01) continue;

      final parts = key.split('|');
      final a = parts[0];
      final b = parts[1];

      // delta > 0 => `a` deve pagare di più a `b` => `b` anticipa per `a`
      // delta < 0 => `b` deve pagare di più ad `a` => `a` anticipa per `b`
      final payerId = delta > 0 ? b : a;
      final receiverId = delta > 0 ? a : b;
      final payerM = memberMap[payerId];
      final receiverM = memberMap[receiverId];

      virtualAdjustments.add(SimplifiedDebtTransaction(
        fromUserId: payerId,
        fromUserName: _memberDisplayName(payerM),
        fromAvatarUrl: payerM?.avatarUrl,
        toUserId: receiverId,
        toUserName: _memberDisplayName(receiverM),
        toAvatarUrl: receiverM?.avatarUrl,
        amount: double.parse(delta.abs().toStringAsFixed(2)),
      ));
    }

    return DebtSimplificationPlan(
      previousPairwise: previousList,
      simplifiedPairwise: simplifiedList,
      virtualAdjustments: virtualAdjustments,
      totalMovedBefore: double.parse(totalMovedBefore.toStringAsFixed(2)),
      totalMovedAfter: double.parse(totalMovedAfter.toStringAsFixed(2)),
    );
  }

  /// Mantiene compatibilità con chiamate dirette che richiedono solo i movimenti semplificati
  static List<SimplifiedDebtTransaction> simplifyDebts({
    required List<GroupMember> members,
    required List<Expense> expenses,
    Map<int, List<Map<String, dynamic>>> splitsByExpense = const {},
  }) {
    return buildSimplificationPlan(
      members: members,
      expenses: expenses,
      splitsByExpense: splitsByExpense,
    ).simplifiedPairwise;
  }

  /// Carica membri, spese e split reali da DB per calcolare il piano di semplificazione
  static Future<DebtSimplificationPlan> computeSimplificationPlan({
    required String groupId,
    List<Expense> fallbackExpenses = const [],
  }) async {
    try {
      final members = await GroupServiceCached().getGroupMembers(groupId);
      if (members.length < 2) {
        return const DebtSimplificationPlan(
          previousPairwise: [],
          simplifiedPairwise: [],
          virtualAdjustments: [],
          totalMovedBefore: 0,
          totalMovedAfter: 0,
        );
      }

      List<Expense> expenses = fallbackExpenses;
      try {
        final res = await Supabase.instance.client
            .from('expenses')
            .select()
            .eq('group_id', groupId);
        expenses = (res as List)
            .map((row) => Expense.fromMap(Map<String, dynamic>.from(row)))
            .toList();
      } catch (e) {
        debugPrint('[DebtSimplificationService] Info: DB expenses fallback: $e');
      }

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
            splitsByExpense
                .putIfAbsent(expId, () => [])
                .add(Map<String, dynamic>.from(row));
          }
        }
      } catch (e) {
        debugPrint('[DebtSimplificationService] Info: DB splits fallback: $e');
      }

      return buildSimplificationPlan(
        members: members,
        expenses: expenses,
        splitsByExpense: splitsByExpense,
      );
    } catch (e) {
      debugPrint('[DebtSimplificationService] Errore semplificazione: $e');
      return const DebtSimplificationPlan(
        previousPairwise: [],
        simplifiedPairwise: [],
        virtualAdjustments: [],
        totalMovedBefore: 0,
        totalMovedAfter: 0,
      );
    }
  }

  /// Crea le transazioni "Saldo Debito Virtuale" nel gruppo.
  /// Restituisce `null` se tutto riesce, altrimenti il messaggio di errore.
  static Future<String?> applySimplification({
    required String groupId,
    required List<SimplifiedDebtTransaction> virtualAdjustments,
  }) async {
    try {
      final currentUserId = Supabase.instance.client.auth.currentUser?.id;
      if (currentUserId == null) {
        return 'Utente non autenticato';
      }

      final expenseService = ExpenseServiceCached();
      for (final adj in virtualAdjustments) {
        final expense = Expense(
          id: 0,
          description:
              'Saldo Debito Virtuale (${adj.fromUserName} → ${adj.toUserName})',
          amount: adj.amount,
          date: DateTime.now(),
          type: Tipologia.altro,
          groupId: groupId,
          paidBy: adj.fromUserId,
          userId: currentUserId,
          splitType: SplitType.custom,
          splitData: {adj.toUserId: adj.amount},
        );
        await expenseService.createExpense(expense);
      }
      expenseService.refresh();
      return null;
    } catch (e) {
      debugPrint('[DebtSimplificationService] Errore applicazione saldo: $e');
      return e.toString();
    }
  }
}
