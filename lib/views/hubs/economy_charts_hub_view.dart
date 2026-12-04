import 'package:flutter/material.dart';
import 'package:solducci/models/expense.dart';
import 'package:solducci/models/income.dart';
import 'package:solducci/service/expense_service_cached.dart';
import 'package:solducci/service/income_service.dart';
import 'package:solducci/widgets/economy/cashflow_waterfall_chart.dart';
import 'package:solducci/widgets/economy/category_sunburst_chart.dart';
import 'package:solducci/widgets/solducci_app_bar.dart';

class EconomyChartsHubView extends StatefulWidget {
  final String? heroTag;
  const EconomyChartsHubView({super.key, this.heroTag});

  @override
  State<EconomyChartsHubView> createState() => _EconomyChartsHubViewState();
}

class _EconomyChartsHubViewState extends State<EconomyChartsHubView> {
  final _incomeService = IncomeService();

  @override
  void initState() {
    super.initState();
    _incomeService.fetchIncomes();
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Expense>>(
      stream: ExpenseServiceCached().stream,
      builder: (context, expenseSnap) {
        return StreamBuilder<List<Income>>(
          stream: _incomeService.stream,
          initialData: _incomeService.cachedIncomes,
          builder: (context, incomeSnap) {
            Widget bodyContent;

            if (expenseSnap.connectionState == ConnectionState.waiting &&
                !expenseSnap.hasData) {
              bodyContent = const Center(
                child: CircularProgressIndicator(color: Color(0xFF10B981)),
              );
            } else {
              final expenses = expenseSnap.data ?? [];
              final incomes = incomeSnap.data ?? _incomeService.cachedIncomes;

              if (expenses.isEmpty && incomes.isEmpty) {
                bodyContent = const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'Nessuna spesa o entrata registrata per generare i grafici.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white54, fontSize: 15),
                    ),
                  ),
                );
              } else {
                bodyContent = _AnalyticsStudioBody(
                  expenses: expenses,
                  incomes: incomes,
                );
              }
            }

            Widget content = Scaffold(
              backgroundColor: const Color(0xFF09090B),
              appBar: const SolducciAppBar(
                titleText: 'Analytics Studio',
                showContextSwitcher: true,
              ),
              body: bodyContent,
            );

            if (widget.heroTag != null) {
              content = Hero(
                tag: widget.heroTag!,
                child: Material(
                  type: MaterialType.transparency,
                  child: content,
                ),
              );
            }

            return content;
          },
        );
      },
    );
  }
}

/// Corpo isolato di Analytics Studio: mantiene [_selectedPeriod] senza
/// ricostruire gli `StreamBuilder` esterni (evitando re-subscribe allo stream
/// delle spese che azzererebbe finestra e selezione del grafico Cashflow).
class _AnalyticsStudioBody extends StatefulWidget {
  final List<Expense> expenses;
  final List<Income> incomes;

  const _AnalyticsStudioBody({
    required this.expenses,
    required this.incomes,
  });

  @override
  State<_AnalyticsStudioBody> createState() => _AnalyticsStudioBodyState();
}

class _AnalyticsStudioBodyState extends State<_AnalyticsStudioBody> {
  WaterfallPeriodSelection? _selectedPeriod;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.only(top: 8, bottom: 40),
      children: [
        CashflowWaterfallChart(
          expenses: widget.expenses,
          incomes: widget.incomes,
          onPeriodChanged: (period) {
            if (!mounted) return;
            setState(() => _selectedPeriod = period);
          },
        ),
        const SizedBox(height: 24),
        CategorySunburstChart(
          expenses: widget.expenses,
          periodStart: _selectedPeriod?.start,
          periodEnd: _selectedPeriod?.end,
          periodLabel: _selectedPeriod?.label,
          onClearPeriod: () {
            setState(() => _selectedPeriod = null);
          },
        ),
      ],
    );
  }
}
