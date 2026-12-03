import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:solducci/models/expense.dart';
import 'package:solducci/models/expense_form.dart';
import 'package:solducci/models/income.dart';
import 'package:solducci/models/income_category.dart';
import 'package:solducci/widgets/economy/cashflow_waterfall_chart.dart';
import 'package:solducci/widgets/economy/category_sunburst_chart.dart';

void main() {
  setUpAll(() async {
    await initializeDateFormatting('it_IT', null);
  });

  group('Milestone 3 Analytics Charts Widget Tests', () {
    final now = DateTime.now();
    final sampleExpenses = [
      Expense(
        id: 1,
        description: 'Spesa Cibo',
        amount: 300.0,
        date: now,
        type: Tipologia.cibo,
      ),
      Expense(
        id: 2,
        description: 'Affitto',
        amount: 700.0,
        date: now,
        type: Tipologia.affitto,
      ),
    ];

    final sampleIncomes = [
      Income(
        id: 'inc_1',
        userId: 'u1',
        amount: 2000.0,
        description: 'Stipendio',
        date: now,
        category: IncomeCategory.stipendio,
      ),
    ];

    testWidgets('CashflowWaterfallChart renders net savings and top categories',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            backgroundColor: const Color(0xFF09090B),
            body: SingleChildScrollView(
              child: CashflowWaterfallChart(
                expenses: sampleExpenses,
                incomes: sampleIncomes,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Net = 2000 - 1000 = +1000.00 €, Savings Rate = 50%
      expect(find.text('+1000.00 €'), findsOneWidget);
      expect(find.text('Risparmio 50%'), findsOneWidget);
      expect(find.text('Entrate +2000 €'), findsOneWidget);
      expect(find.text('Uscite -1000 €'), findsOneWidget);
      expect(find.text('6 Mesi'), findsOneWidget);
    });

    testWidgets('CategorySunburstChart renders ring, switches category and scope',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            backgroundColor: const Color(0xFF09090B),
            body: SingleChildScrollView(
              child: CategorySunburstChart(expenses: sampleExpenses),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Affitto (700) is top category by default -> 70.0%
      expect(find.text('700 €'), findsOneWidget);
      expect(find.text('70.0%'), findsOneWidget);

      // Tap on Cibo in legend -> switches active center to 300 € / 30.0%
      await tester.tap(find.text('Cibo'));
      await tester.pumpAndSettle();
      expect(find.text('300 €'), findsOneWidget);
      expect(find.text('30.0%'), findsOneWidget);
    });
  });
}
