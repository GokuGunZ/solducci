import 'package:flutter_test/flutter_test.dart';
import 'package:solducci/models/expense.dart';
import 'package:solducci/models/expense_form.dart';
import 'package:solducci/models/group.dart';
import 'package:solducci/models/split_type.dart';
import 'package:solducci/service/debt_simplification_service.dart';

void main() {
  group('DebtSimplificationService Tests', () {
    final members = [
      GroupMember(
        id: '1',
        userId: 'user_Me',
        groupId: 'grp_1',
        role: GroupRole.member,
        joinedAt: DateTime.now(),
        nickname: 'Me',
      ),
      GroupMember(
        id: '2',
        userId: 'user_A',
        groupId: 'grp_1',
        role: GroupRole.member,
        joinedAt: DateTime.now(),
        nickname: 'Alice',
      ),
      GroupMember(
        id: '3',
        userId: 'user_B',
        groupId: 'grp_1',
        role: GroupRole.member,
        joinedAt: DateTime.now(),
        nickname: 'Bob',
      ),
    ];

    test('Simplifies A->B and B->C chain debt into direct A->C', () {
      final exp1 = Expense(
        id: 1,
        description: 'Pranzo Bob per Alice',
        amount: 60.0,
        date: DateTime.now(),
        type: Tipologia.cibo,
        groupId: 'grp_1',
        paidBy: 'user_A',
        userId: 'user_A',
        splitType: SplitType.custom,
        splitData: {'user_Me': 60.0},
      );

      final exp2 = Expense(
        id: 2,
        description: 'Cena Charlie per Bob',
        amount: 60.0,
        date: DateTime.now(),
        type: Tipologia.ristorante,
        groupId: 'grp_1',
        paidBy: 'user_B',
        userId: 'user_B',
        splitType: SplitType.custom,
        splitData: {'user_A': 60.0},
      );

      final transactions = DebtSimplificationService.simplifyDebts(
        members: members,
        expenses: [exp1, exp2],
      );

      expect(transactions.length, 1);
      expect(transactions.first.fromUserId, 'user_Me');
      expect(transactions.first.toUserId, 'user_B');
      expect(transactions.first.amount, 60.0);
    });

    test('Simplifies Me->A (10) and B->Me (30) into B->Me (20) and B->A (10) with matching virtual deltas', () {
      // Me owes A 10 (A paid 10 for Me)
      final exp1 = Expense(
        id: 1,
        description: 'A anticipa per Me',
        amount: 10.0,
        date: DateTime.now(),
        type: Tipologia.cibo,
        groupId: 'grp_1',
        paidBy: 'user_A',
        userId: 'user_A',
        splitType: SplitType.custom,
        splitData: {'user_Me': 10.0},
      );

      // B owes Me 30 (Me paid 30 for B)
      final exp2 = Expense(
        id: 2,
        description: 'Me anticipa per B',
        amount: 30.0,
        date: DateTime.now(),
        type: Tipologia.cibo,
        groupId: 'grp_1',
        paidBy: 'user_Me',
        userId: 'user_Me',
        splitType: SplitType.custom,
        splitData: {'user_B': 30.0},
      );

      final plan = DebtSimplificationService.buildSimplificationPlan(
        members: members,
        expenses: [exp1, exp2],
      );

      expect(plan.totalMovedBefore, 40.0);
      expect(plan.totalMovedAfter, 30.0);
      expect(plan.previousPairwise.length, 2);
      expect(plan.simplifiedPairwise.length, 2);

      // Simplified: B->Me 20, B->A 10
      final bToMe = plan.simplifiedPairwise.firstWhere(
        (t) => t.fromUserId == 'user_B' && t.toUserId == 'user_Me',
      );
      final bToA = plan.simplifiedPairwise.firstWhere(
        (t) => t.fromUserId == 'user_B' && t.toUserId == 'user_A',
      );
      expect(bToMe.amount, 20.0);
      expect(bToA.amount, 10.0);
      expect(plan.hasSimplification, isTrue);
      expect(plan.virtualAdjustments.length, 3);

      // Verify applying virtualAdjustments yields simplifiedPairwise with 0 further adjustments
      final virtualExpenses = <Expense>[
        exp1,
        exp2,
        for (int i = 0; i < plan.virtualAdjustments.length; i++)
          Expense(
            id: 100 + i,
            description: 'Saldo Debito Virtuale',
            amount: plan.virtualAdjustments[i].amount,
            date: DateTime.now(),
            type: Tipologia.altro,
            groupId: 'grp_1',
            paidBy: plan.virtualAdjustments[i].fromUserId,
            userId: 'user_Me',
            splitType: SplitType.custom,
            splitData: {plan.virtualAdjustments[i].toUserId: plan.virtualAdjustments[i].amount},
          ),
      ];

      final afterPlan = DebtSimplificationService.buildSimplificationPlan(
        members: members,
        expenses: virtualExpenses,
      );
      expect(afterPlan.hasSimplification, isFalse);
      expect(afterPlan.previousPairwise.length, 2);
      expect(afterPlan.totalMovedBefore, 30.0);
    });

    test('Ignores unknown non-member IDs and paid splits', () {
      final exp1 = Expense(
        id: 1,
        description: 'Unknown payer',
        amount: 50.0,
        date: DateTime.now(),
        type: Tipologia.altro,
        groupId: 'grp_1',
        paidBy: 'ghost_user',
        userId: 'ghost_user',
        splitType: SplitType.custom,
        splitData: {'user_Me': 50.0},
      );

      final plan = DebtSimplificationService.buildSimplificationPlan(
        members: members,
        expenses: [exp1],
      );

      expect(plan.previousPairwise, isEmpty);
      expect(plan.simplifiedPairwise, isEmpty);
    });
  });
}
