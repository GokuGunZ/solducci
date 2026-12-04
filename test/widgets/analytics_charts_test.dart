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
      Expense(
        id: 3,
        description: 'Spesa mese scorso',
        amount: 200.0,
        date: DateTime(now.year, now.month - 1, 15),
        type: Tipologia.ristorante,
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

    testWidgets(
        'CashflowWaterfallChart renders net savings, emits period, and opens Mesi/Settimane carousel',
        (tester) async {
      WaterfallPeriodSelection? emittedPeriod;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            backgroundColor: const Color(0xFF09090B),
            body: SingleChildScrollView(
              child: CashflowWaterfallChart(
                expenses: sampleExpenses,
                incomes: sampleIncomes,
                onPeriodChanged: (p) => emittedPeriod = p,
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
      expect(find.text('Mesi'), findsOneWidget);
      expect(emittedPeriod, isNotNull);

      // Tap zoom carousel -> Settimane & Tutto visible
      await tester.tap(find.text('Mesi'));
      await tester.pumpAndSettle();
      expect(find.text('Settimane'), findsOneWidget);
      expect(find.text('Tutto'), findsOneWidget);
    });

    testWidgets(
        'CategorySunburstChart filters by active period from top chart and allows category switch',
        (tester) async {
      final currMonthStart = DateTime(now.year, now.month, 1);
      final currMonthEnd = DateTime(now.year, now.month + 1, 0, 23, 59, 59);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            backgroundColor: const Color(0xFF09090B),
            body: SingleChildScrollView(
              child: CategorySunburstChart(
                expenses: sampleExpenses,
                periodStart: currMonthStart,
                periodEnd: currMonthEnd,
                periodLabel: 'Mese Corrente',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Period label visible and Ristorante (from last month) excluded
      expect(find.text('Mese Corrente'), findsOneWidget);
      expect(find.text('Ristorante'), findsNothing);

      // Affitto (700 / 1000) = 70.0%
      expect(find.text('700 €'), findsOneWidget);
      expect(find.text('70.0%'), findsOneWidget);

      // Tap on Cibo in legend -> switches active center to 300 € / 30.0%
      await tester.tap(find.text('Cibo'));
      await tester.pumpAndSettle();
      expect(find.text('300 €'), findsOneWidget);
      expect(find.text('30.0%'), findsOneWidget);
    });

    testWidgets(
        'Selecting past bucket persists across parent rebuilds and updates CategorySunburstChart',
        (tester) async {
      WaterfallPeriodSelection? selectedPeriod;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            backgroundColor: const Color(0xFF09090B),
            body: StatefulBuilder(
              builder: (context, setState) {
                return ListView(
                  children: [
                    CashflowWaterfallChart(
                      expenses: List.from(sampleExpenses),
                      incomes: List.from(sampleIncomes),
                      onPeriodChanged: (p) {
                        setState(() => selectedPeriod = p);
                      },
                    ),
                    CategorySunburstChart(
                      expenses: List.from(sampleExpenses),
                      periodStart: selectedPeriod?.start,
                      periodEnd: selectedPeriod?.end,
                      periodLabel: selectedPeriod?.label,
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Initially current month is selected (+1000.00 €)
      expect(find.text('+1000.00 €'), findsOneWidget);

      // Tap left slot (previous month) above baseline inside SolducciChartScaffold
      final scaffoldBox =
          tester.getRect(find.byType(CashflowWaterfallChart));
      await tester.tapAt(Offset(scaffoldBox.left + 60, scaffoldBox.top + 160));
      await tester.pumpAndSettle();

      // Previous month had 0 income and 200 expense -> -200.00 € and Ristorante
      expect(find.text('-200.00 €'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(CategorySunburstChart),
          matching: find.text('Ristorante'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(CategorySunburstChart),
          matching: find.text('200 €'),
        ),
        findsOneWidget,
      );
    });
  });
}
