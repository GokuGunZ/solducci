import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:solducci/models/expense.dart';
import 'package:solducci/models/expense_form.dart';
import 'package:solducci/models/income.dart';
import 'package:solducci/utils/category_helpers.dart';
import 'package:solducci/widgets/charts/solducci_chart_scaffold.dart';

enum WaterfallZoomLevel {
  all('Tutto'),
  twelveMonths('12 Mesi'),
  sixMonths('6 Mesi');

  final String label;
  const WaterfallZoomLevel(this.label);
}

class _MonthlyWaterfallPoint {
  final DateTime month;
  final String label;
  final String shortLabel;
  final double income;
  final double expense;
  final Map<Tipologia, double> categoryTotals;

  const _MonthlyWaterfallPoint({
    required this.month,
    required this.label,
    required this.shortLabel,
    required this.income,
    required this.expense,
    required this.categoryTotals,
  });

  double get net => income - expense;
  double get savingsRate => income > 0 ? (net / income) * 100 : 0.0;
  bool get isPositive => net >= -0.01;
}

class CashflowWaterfallChart extends StatefulWidget {
  final List<Expense> expenses;
  final List<Income> incomes;

  const CashflowWaterfallChart({
    super.key,
    required this.expenses,
    required this.incomes,
  });

  @override
  State<CashflowWaterfallChart> createState() => _CashflowWaterfallChartState();
}

class _CashflowWaterfallChartState extends State<CashflowWaterfallChart> {
  WaterfallZoomLevel _zoomLevel = WaterfallZoomLevel.sixMonths;
  final Map<WaterfallZoomLevel, List<_MonthlyWaterfallPoint>> _seriesByZoom =
      {};
  List<_MonthlyWaterfallPoint> _currentPoints = [];
  int? _selectedIndex;
  int? _rangeStartIndex;
  int? _rangeEndIndex;

  @override
  void initState() {
    super.initState();
    _computeSeries();
  }

  @override
  void didUpdateWidget(covariant CashflowWaterfallChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.expenses != widget.expenses ||
        oldWidget.incomes != widget.incomes) {
      _computeSeries();
    }
  }

  void _computeSeries() {
    _seriesByZoom.clear();
    final monthKeys = <String>{};
    final expByMonth = <String, List<Expense>>{};
    final incByMonth = <String, List<Income>>{};

    for (final e in widget.expenses) {
      final key = DateFormat('yyyy-MM').format(e.date);
      monthKeys.add(key);
      expByMonth.putIfAbsent(key, () => []).add(e);
    }
    for (final i in widget.incomes) {
      final key = DateFormat('yyyy-MM').format(i.date);
      monthKeys.add(key);
      incByMonth.putIfAbsent(key, () => []).add(i);
    }

    if (monthKeys.isEmpty) {
      _currentPoints = [];
      _selectedIndex = null;
      return;
    }

    final sortedKeys = monthKeys.toList()..sort();
    final allPoints = <_MonthlyWaterfallPoint>[];

    for (final key in sortedKeys) {
      final parts = key.split('-');
      final mDate = DateTime(int.parse(parts[0]), int.parse(parts[1]), 1);
      final exps = expByMonth[key] ?? [];
      final incs = incByMonth[key] ?? [];

      final totalExp = exps.fold(0.0, (s, e) => s + e.amount);
      final totalInc = incs.fold(0.0, (s, i) => s + i.amount);

      final catTotals = <Tipologia, double>{};
      for (final e in exps) {
        catTotals[e.type] = (catTotals[e.type] ?? 0.0) + e.amount;
      }

      allPoints.add(_MonthlyWaterfallPoint(
        month: mDate,
        label: DateFormat('MMMM yyyy', 'it_IT').format(mDate),
        shortLabel: DateFormat('MMM', 'it_IT').format(mDate).toUpperCase(),
        income: totalInc,
        expense: totalExp,
        categoryTotals: catTotals,
      ));
    }

    _seriesByZoom[WaterfallZoomLevel.all] = allPoints;
    _seriesByZoom[WaterfallZoomLevel.twelveMonths] = allPoints.length > 12
        ? allPoints.sublist(allPoints.length - 12)
        : allPoints;
    _seriesByZoom[WaterfallZoomLevel.sixMonths] = allPoints.length > 6
        ? allPoints.sublist(allPoints.length - 6)
        : allPoints;

    _currentPoints = _seriesByZoom[_zoomLevel] ?? allPoints;
    _selectedIndex =
        _currentPoints.isNotEmpty ? _currentPoints.length - 1 : null;
  }

  @override
  Widget build(BuildContext context) {
    if (_currentPoints.isEmpty) {
      return const SizedBox.shrink();
    }

    final selected =
        (_selectedIndex != null && _selectedIndex! < _currentPoints.length)
            ? _currentPoints[_selectedIndex!]
            : _currentPoints.last;

    final netColor = selected.isPositive
        ? const Color(0xFF10B981)
        : const Color(0xFFEF4444);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(20, 8, 20, 10),
          child: Row(
            children: [
              Icon(Icons.waterfall_chart_rounded,
                  size: 18, color: Color(0xFF8B5CF6)),
              SizedBox(width: 8),
              Text(
                'Cashflow Mensile & Risparmio Netto',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              ),
            ],
          ),
        ),

        SolducciChartScaffold(
          height: 295,
          pointCount: _currentPoints.length,
          selectedIndex: _selectedIndex,
          accentColor: const Color(0xFF8B5CF6),
          zoomLabels: WaterfallZoomLevel.values.map((e) => e.label).toList(),
          zoomIndex: _zoomLevel.index,
          onSelectedIndexChanged: (idx) {
            setState(() => _selectedIndex = idx);
          },
          onRangeChanged: (start, end) {
            setState(() {
              _rangeStartIndex = start;
              _rangeEndIndex = end;
            });
          },
          onZoomIndexChanged: (idx) {
            setState(() {
              _zoomLevel = WaterfallZoomLevel.values[idx];
              _currentPoints = _seriesByZoom[_zoomLevel] ?? [];
              _selectedIndex =
                  _currentPoints.isNotEmpty ? _currentPoints.length - 1 : null;
              _rangeStartIndex = null;
              _rangeEndIndex = null;
            });
          },
          canvasBuilder: (context, width, morphValue) {
            return CustomPaint(
              size: Size(width, 295),
              painter: _WaterfallPainter(
                points: _currentPoints,
                selectedIndex: _selectedIndex,
                rangeStartIndex: _rangeStartIndex,
                rangeEndIndex: _rangeEndIndex,
                morphProgress: morphValue,
              ),
            );
          },
          overlayBuilder: (context, width) {
            final hasRange = _rangeStartIndex != null && _rangeEndIndex != null;
            double rangeNet = 0.0;
            if (hasRange) {
              for (int i = _rangeStartIndex!; i <= _rangeEndIndex!; i++) {
                rangeNet += _currentPoints[i].net;
              }
            }

            return [
              // Top-Left: Mese + Netto + Savings Rate
              Positioned(
                top: 14,
                left: 16,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      selected.label.toUpperCase(),
                      style: const TextStyle(
                        color: Colors.white38,
                        fontSize: 10,
                        letterSpacing: 1.2,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        Text(
                          '${selected.net >= 0 ? '+' : ''}${selected.net.toStringAsFixed(2)} €',
                          style: TextStyle(
                            color: netColor,
                            fontSize: 22,
                            fontWeight: FontWeight.w900,
                            letterSpacing: -0.4,
                          ),
                        ),
                        if (selected.income > 0) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: netColor.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                  color: netColor.withValues(alpha: 0.4)),
                            ),
                            child: Text(
                              'Risparmio ${selected.savingsRate.toStringAsFixed(0)}%',
                              style: TextStyle(
                                color: netColor,
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),

              // Top-Right: Entrate & Uscite del mese selezionato
              Positioned(
                top: 14,
                right: 14,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      'Entrate +${selected.income.toStringAsFixed(0)} €',
                      style: const TextStyle(
                        color: Color(0xFF10B981),
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Uscite -${selected.expense.toStringAsFixed(0)} €',
                      style: const TextStyle(
                        color: Color(0xFFEF4444),
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),

              // Range Compare Pill
              if (hasRange)
                Positioned(
                  top: 66,
                  left: 16,
                  right: 16,
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 5),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1E1E24).withValues(alpha: 0.94),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: const Color(0xFF8B5CF6).withValues(alpha: 0.6),
                        ),
                      ),
                      child: Text(
                        '${_currentPoints[_rangeStartIndex!].shortLabel} → ${_currentPoints[_rangeEndIndex!].shortLabel}: Netto ${rangeNet >= 0 ? '+' : ''}${rangeNet.toStringAsFixed(2)} €',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ),
            ];
          },
        ),

        // Top 3 categorie impattanti del mese selezionato
        _buildTopCategoriesStrip(selected),
      ],
    );
  }

  Widget _buildTopCategoriesStrip(_MonthlyWaterfallPoint point) {
    if (point.categoryTotals.isEmpty) {
      return const SizedBox.shrink();
    }

    final sorted = point.categoryTotals.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final top3 = sorted.take(3).toList();

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF141418),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'TOP CATEGORIE • ${point.label.toUpperCase()}',
            style: const TextStyle(
              color: Colors.white38,
              fontSize: 10,
              fontWeight: FontWeight.bold,
              letterSpacing: 1.0,
            ),
          ),
          const SizedBox(height: 10),
          ...top3.map((entry) {
            final color = CategoryHelpers.getColorForCategory(entry.key.label);
            final icon = CategoryHelpers.getIconForCategory(entry.key.label);
            final pct =
                point.expense > 0 ? (entry.value / point.expense) : 0.0;

            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Icon(icon, size: 15, color: color),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 92,
                    child: Text(
                      entry.key.label,
                      style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 12,
                          fontWeight: FontWeight.w500),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: pct.clamp(0.0, 1.0),
                        minHeight: 6,
                        backgroundColor: Colors.white10,
                        valueColor: AlwaysStoppedAnimation<Color>(color),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    '${entry.value.toStringAsFixed(0)} €',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }
}

class _WaterfallPainter extends CustomPainter {
  final List<_MonthlyWaterfallPoint> points;
  final int? selectedIndex;
  final int? rangeStartIndex;
  final int? rangeEndIndex;
  final double morphProgress;

  _WaterfallPainter({
    required this.points,
    required this.selectedIndex,
    this.rangeStartIndex,
    this.rangeEndIndex,
    required this.morphProgress,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) return;

    const double topPad = 76.0;
    const double bottomPad = 42.0;
    final double usableHeight =
        math.max(40.0, size.height - topPad - bottomPad);
    final double baselineY = size.height - bottomPad;

    double maxVal = 1.0;
    for (final p in points) {
      if (p.income > maxVal) maxVal = p.income;
      if (p.expense > maxVal) maxVal = p.expense;
      if (p.net.abs() > maxVal) maxVal = p.net.abs();
    }
    maxVal *= 1.15;

    final slotWidth = size.width / points.length;
    final barWidth = (slotWidth * 0.24).clamp(6.0, 18.0);

    // 1. Highlight range
    if (rangeStartIndex != null && rangeEndIndex != null) {
      final x1 = rangeStartIndex! * slotWidth;
      final x2 = (rangeEndIndex! + 1) * slotWidth;
      canvas.drawRect(
        Rect.fromLTRB(x1, topPad - 8, x2, baselineY),
        Paint()..color = const Color(0xFF8B5CF6).withValues(alpha: 0.14),
      );
    }

    // 2. Baseline
    canvas.drawLine(
      Offset(0, baselineY),
      Offset(size.width, baselineY),
      Paint()
        ..color = Colors.white12
        ..strokeWidth = 1.0,
    );

    final netOffsets = <Offset>[];
    final netPath = Path();

    for (int i = 0; i < points.length; i++) {
      final p = points[i];
      final centerX = (i + 0.5) * slotWidth;
      final isSel = i == selectedIndex;

      final incH =
          (p.income / maxVal).clamp(0.0, 1.0) * usableHeight * morphProgress;
      final expH =
          (p.expense / maxVal).clamp(0.0, 1.0) * usableHeight * morphProgress;

      // Income bar (left of centerX)
      if (incH > 1) {
        final incRect = RRect.fromRectAndCorners(
          Rect.fromLTWH(
            centerX - barWidth - 1.5,
            baselineY - incH,
            barWidth,
            incH,
          ),
          topLeft: const Radius.circular(4),
          topRight: const Radius.circular(4),
        );
        canvas.drawRRect(
          incRect,
          Paint()
            ..color = const Color(0xFF10B981)
                .withValues(alpha: isSel ? 0.95 : 0.45),
        );
      }

      // Expense bar (right of centerX)
      if (expH > 1) {
        final expRect = RRect.fromRectAndCorners(
          Rect.fromLTWH(
            centerX + 1.5,
            baselineY - expH,
            barWidth,
            expH,
          ),
          topLeft: const Radius.circular(4),
          topRight: const Radius.circular(4),
        );
        canvas.drawRRect(
          expRect,
          Paint()
            ..color = const Color(0xFFEF4444)
                .withValues(alpha: isSel ? 0.95 : 0.45),
        );
      }

      // Net savings line point (clamped above baseline for clarity)
      final netH = (p.net.clamp(0.0, maxVal) / maxVal) *
          usableHeight *
          morphProgress;
      final netPt = Offset(centerX, baselineY - netH);
      netOffsets.add(netPt);

      if (i == 0) {
        netPath.moveTo(netPt.dx, netPt.dy);
      } else {
        final prev = netOffsets[i - 1];
        final midX = (prev.dx + netPt.dx) / 2;
        netPath.cubicTo(midX, prev.dy, midX, netPt.dy, netPt.dx, netPt.dy);
      }

      // Month label below baseline
      final tp = TextPainter(
        text: TextSpan(
          text: p.shortLabel,
          style: TextStyle(
            color: isSel ? Colors.white : Colors.white38,
            fontSize: 9.5,
            fontWeight: isSel ? FontWeight.bold : FontWeight.w500,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(centerX - tp.width / 2, baselineY + 8));
    }

    // 3. Purple Net Savings Curve
    canvas.drawPath(
      netPath,
      Paint()
        ..color = const Color(0xFFA78BFA)
        ..strokeWidth = 2.2
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round,
    );

    // 4. Selected Highlight
    if (selectedIndex != null && selectedIndex! < netOffsets.length) {
      final sel = netOffsets[selectedIndex!];
      canvas.drawCircle(
        sel,
        7.5,
        Paint()
          ..color = const Color(0xFF8B5CF6).withValues(alpha: 0.45)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
      );
      canvas.drawCircle(
          sel, 4.0, Paint()..color = const Color(0xFFA78BFA));
      canvas.drawCircle(sel, 1.8, Paint()..color = Colors.white);
    }
  }

  @override
  bool shouldRepaint(covariant _WaterfallPainter oldDelegate) {
    return oldDelegate.points != points ||
        oldDelegate.selectedIndex != selectedIndex ||
        oldDelegate.rangeStartIndex != rangeStartIndex ||
        oldDelegate.rangeEndIndex != rangeEndIndex ||
        oldDelegate.morphProgress != morphProgress;
  }
}
