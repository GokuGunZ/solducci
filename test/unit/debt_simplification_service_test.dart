import 'package:flutter_test/flutter_test.dart';
import 'package:solducci/models/expense.dart';
import 'package:solducci/models/expense_form.dart';
import 'package:solducci/models/group.dart';
import 'package:solducci/models/split_type.dart';
import 'package:solducci/service/debt_simplification_service.dart';

void main() {
  group('DebtSimplificationService Tests', () {
    test('Simplifies A->B and B->C circular/chain debt into direct A->C', () {
      final members = [
        GroupMember(
          id: '1',
          userId: 'user_A',
          groupId: 'grp_1',
          role: GroupRole.member,
          joinedAt: DateTime.now(),
          nickname: 'Alice',
        ),
        GroupMember(
          id: '2',
          userId: 'user_B',
          groupId: 'grp_1',
          role: GroupRole.member,
          joinedAt: DateTime.now(),
          nickname: 'Bob',
        ),
        GroupMember(
          id: '3',
          userId: 'user_C',
          groupId: 'grp_1',
          role: GroupRole.member,
          joinedAt: DateTime.now(),
          nickname: 'Charlie',
        ),
      ];

      // Spesa 1: Bob ha pagato 60€ per Alice -> Alice deve 60€ a Bob
      // Spesa 2: Charlie ha pagato 60€ per Bob -> Bob deve 60€ a Charlie
      // Saldo netto: Alice -60€, Bob 0€, Charlie +60€
      // Semplificato: Alice paga direttamente 60€ a Charlie! (1 sola transazione invece di 2)
      final exp1 = Expense(
        id: 1,
        description: 'Pranzo Bob per Alice',
        amount: 60.0,
        date: DateTime.now(),
        type: Tipologia.cibo,
        groupId: 'grp_1',
        paidBy: 'user_B',
        userId: 'user_B',
        splitType: SplitType.custom,
        splitData: {'user_A': 60.0},
      );

      final exp2 = Expense(
        id: 2,
        description: 'Cena Charlie per Bob',
        amount: 60.0,
        date: DateTime.now(),
        type: Tipologia.ristorante,
        groupId: 'grp_1',
        paidBy: 'user_C',
        userId: 'user_C',
        splitType: SplitType.custom,
        splitData: {'user_B': 60.0},
      );

      final transactions = DebtSimplificationService.simplifyDebts(
        members: members,
        expenses: [exp1, exp2],
      );

      // Verify algorithm behavior directly: exactly 1 transaction from user_A to user_C for 60.0€
      expect(transactions.length, 1);
      expect(transactions.first.fromUserId, 'user_A');
      expect(transactions.first.toUserId, 'user_C');
      expect(transactions.first.amount, 60.0);
    });
  });
}
