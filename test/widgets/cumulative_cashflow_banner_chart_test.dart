import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:solducci/models/expense.dart';
import 'package:solducci/models/expense_form.dart';
import 'package:solducci/widgets/economy/cumulative_cashflow_banner_chart.dart';

void main() {
  setUpAll(() async {
    await initializeDateFormatting('it_IT', null);
  });

  group('CumulativeCashflowBannerChart Widget Tests', () {
    testWidgets('Renders empty state when expenses list is empty', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: CumulativeCashflowBannerChart(expenses: []),
          ),
        ),
      );

      expect(
        find.text('Nessuna spesa registrata per generare il grafico'),
        findsOneWidget,
      );
    });

    testWidgets('Renders cumulative total, zoom carousel, and opens vertical wheel on tap',
        (tester) async {
      final now = DateTime.now();
      final expenses = [
        Expense(
          id: 1,
          description: 'Spesa supermercato',
          amount: 45.50,
          date: now,
          type: Tipologia.cibo,
        ),
        Expense(
          id: 2,
          description: 'Bolletta luce',
          amount: 100.00,
          date: DateTime(now.year, now.month, 1),
          type: Tipologia.utenze,
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            backgroundColor: const Color(0xFF09090B),
            body: SingleChildScrollView(
              child: CumulativeCashflowBannerChart(expenses: expenses),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Verifica totale cumulativo visibile
      expect(find.text('145.50 €'), findsOneWidget);

      // Verifica che il livello di zoom di default ("Mese") sia visibile
      expect(find.text('Mese'), findsOneWidget);

      // Tap sul selettore zoom per aprire il carosello verticale
      await tester.tap(find.text('Mese'));
      await tester.pumpAndSettle();

      // Verifica che compaiano gli altri livelli nel carosello
      expect(find.text('Anno'), findsOneWidget);
      expect(find.text('3 Mesi'), findsOneWidget);
      expect(find.text('14 Giorni'), findsOneWidget);
    });
  });
}
