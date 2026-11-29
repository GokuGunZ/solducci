import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:solducci/models/expense.dart';
import 'package:solducci/models/expense_form.dart';
import 'package:solducci/widgets/economy/category_breakdown_deck.dart';

void main() {
  group('CategoryBreakdownDeck', () {
    final oldExpense1 = Expense(
      id: 101,
      userId: 'u1',
      amount: 45.0,
      description: 'Cena vecchia',
      type: Tipologia.ristorante,
      date: DateTime(2025, 5, 10),
    );

    final oldExpense2 = Expense(
      id: 102,
      userId: 'u1',
      amount: 30.0,
      description: 'Bolletta vecchia',
      type: Tipologia.utenze,
      date: DateTime(2025, 5, 12),
    );

    testWidgets('shows historical categories when allTime is true even if no expenses this month',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CategoryBreakdownDeck(
              expenses: [oldExpense1, oldExpense2],
              showTitle: false,
              allTime: true,
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Verifica che le categorie siano visualizzate e non SizedBox.shrink()
      expect(find.byType(CategoryBreakdownDeck), findsOneWidget);
      expect(find.text('Ristorante'), findsOneWidget);
      expect(find.text('Utenze'), findsOneWidget);
    });

    testWidgets('falls back to all expenses when current month has no expenses',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CategoryBreakdownDeck(
              expenses: [oldExpense1, oldExpense2],
              showTitle: true,
              allTime: false,
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Verifica che il fallback mantenga la riga visibile
      expect(find.text('Spese per Categoria'), findsOneWidget);
      expect(find.text('Ristorante'), findsOneWidget);
      expect(find.text('Utenze'), findsOneWidget);
    });

    testWidgets('renders SizedBox.shrink when expenses list is empty', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: CategoryBreakdownDeck(
              expenses: [],
              showTitle: true,
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Spese per Categoria'), findsNothing);
    });
  });
}
