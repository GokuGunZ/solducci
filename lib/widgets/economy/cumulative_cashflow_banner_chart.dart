import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:solducci/models/expense.dart';
import 'package:solducci/views/economy/expense_detail_view.dart';
import 'package:solducci/widgets/charts/solducci_chart_scaffold.dart';

enum CashflowZoomLevel {
  year('Anno'),
  threeMonths('3 Mesi'),
  month('Mese'),
  fourteenDays('14 Giorni');

  final String label;
  const CashflowZoomLevel(this.label);
}

class _CumulativePoint {
  final DateTime date;
  final String label;
  final double periodSpend;
  final double cumulativeSpend;
  final double referenceCumulative;
  final List<Expense> expenses;

  const _CumulativePoint({
    required this.date,
    required this.label,
    required this.periodSpend,
    required this.cumulativeSpend,
    required this.referenceCumulative,
    required this.expenses,
  });

  double get deltaVsReference => cumulativeSpend - referenceCumulative;
  bool get isUnderPace => cumulativeSpend <= referenceCumulative + 0.01;
}

class CumulativeCashflowBannerChart extends StatefulWidget {
  final List<Expense> expenses;
  final Color accentColor;
  final String title;

  const CumulativeCashflowBannerChart({
    super.key,
    required this.expenses,
    this.accentColor = const Color(0xFF10B981),
    this.title = 'Ritmo di Spesa & Cashflow',
  });

  @override
  State<CumulativeCashflowBannerChart> createState() =>
      _CumulativeCashflowBannerChartState();
}

class _CumulativeCashflowBannerChartState
    extends State<CumulativeCashflowBannerChart> {
  CashflowZoomLevel _zoomLevel = CashflowZoomLevel.month;
  final Map<CashflowZoomLevel, List<_CumulativePoint>> _zoomData = {};
  List<_CumulativePoint> _currentPoints = [];
  int? _selectedIndex;
  int? _rangeStartIndex;
  int? _rangeEndIndex;

  @override
  void initState() {
    super.initState();
    _computeSeries();
  }

  @override
  void didUpdateWidget(covariant CumulativeCashflowBannerChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.expenses != widget.expenses) {
      _computeSeries();
    }
  }

  void _computeSeries() {
    _zoomData.clear();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    // 1. MESE (dal giorno 1 ad oggi vs mese precedente)
    final monthPoints = <_CumulativePoint>[];
    final prevMonthDate = DateTime(now.year, now.month - 1, 1);
    final prevMonthDays = DateUtils.getDaysInMonth(prevMonthDate.year, prevMonthDate.month);

    double cumCurrMonth = 0.0;
    double cumPrevMonth = 0.0;
    for (int day = 1; day <= now.day; day++) {
      final d = DateTime(now.year, now.month, day);
      final dayExps = widget.expenses.where((e) =>
          e.date.year == d.year && e.date.month == d.month && e.date.day == d.day).toList();
      final daySum = dayExps.fold(0.0, (s, e) => s + e.amount);
      cumCurrMonth += daySum;

      if (day <= prevMonthDays) {
        final pd = DateTime(prevMonthDate.year, prevMonthDate.month, day);
        final prevSum = widget.expenses
            .where((e) => e.date.year == pd.year && e.date.month == pd.month && e.date.day == pd.day)
            .fold(0.0, (s, e) => s + e.amount);
        cumPrevMonth += prevSum;
      }

      monthPoints.add(_CumulativePoint(
        date: d,
        label: day == now.day ? 'Oggi' : DateFormat('dd MMM', 'it_IT').format(d),
        periodSpend: daySum,
        cumulativeSpend: cumCurrMonth,
        referenceCumulative: cumPrevMonth,
        expenses: dayExps,
      ));
    }
    _zoomData[CashflowZoomLevel.month] = monthPoints;

    // 2. 14 GIORNI (ultimi 14 giorni vs 14 giorni precedenti)
    final days14Points = <_CumulativePoint>[];
    double cum14 = 0.0;
    double cumPrev14 = 0.0;
    for (int i = 13; i >= 0; i--) {
      final d = today.subtract(Duration(days: i));
      final pd = d.subtract(const Duration(days: 14));
      final dayExps = widget.expenses.where((e) =>
          e.date.year == d.year && e.date.month == d.month && e.date.day == d.day).toList();
      final daySum = dayExps.fold(0.0, (s, e) => s + e.amount);
      final prevSum = widget.expenses
          .where((e) => e.date.year == pd.year && e.date.month == pd.month && e.date.day == pd.day)
          .fold(0.0, (s, e) => s + e.amount);
      cum14 += daySum;
      cumPrev14 += prevSum;

      days14Points.add(_CumulativePoint(
        date: d,
        label: i == 0 ? 'Oggi' : DateFormat('dd MMM', 'it_IT').format(d),
        periodSpend: daySum,
        cumulativeSpend: cum14,
        referenceCumulative: cumPrev14,
        expenses: dayExps,
      ));
    }
    _zoomData[CashflowZoomLevel.fourteenDays] = days14Points;

    // 3. 3 MESI (ultime 12 settimane vs 12 settimane precedenti)
    final threeMonthPoints = <_CumulativePoint>[];
    double cum3M = 0.0;
    double cumPrev3M = 0.0;
    for (int w = 11; w >= 0; w--) {
      final end = today.subtract(Duration(days: w * 7));
      final start = end.subtract(const Duration(days: 6));
      final pEnd = end.subtract(const Duration(days: 84));
      final pStart = start.subtract(const Duration(days: 84));

      final wExps = widget.expenses.where((e) {
        final ed = DateTime(e.date.year, e.date.month, e.date.day);
        return !ed.isBefore(start) && !ed.isAfter(end);
      }).toList();
      final wSum = wExps.fold(0.0, (s, e) => s + e.amount);
      final pwSum = widget.expenses.where((e) {
        final ed = DateTime(e.date.year, e.date.month, e.date.day);
        return !ed.isBefore(pStart) && !ed.isAfter(pEnd);
      }).fold(0.0, (s, e) => s + e.amount);

      cum3M += wSum;
      cumPrev3M += pwSum;

      threeMonthPoints.add(_CumulativePoint(
        date: end,
        label: w == 0
            ? 'Questa sett.'
            : '${DateFormat('dd/MM').format(start)}-${DateFormat('dd/MM').format(end)}',
        periodSpend: wSum,
        cumulativeSpend: cum3M,
        referenceCumulative: cumPrev3M,
        expenses: wExps,
      ));
    }
    _zoomData[CashflowZoomLevel.threeMonths] = threeMonthPoints;

    // 4. ANNO (mesi dell'anno corrente vs anno precedente)
    final yearPoints = <_CumulativePoint>[];
    double cumYear = 0.0;
    double cumPrevYear = 0.0;
    for (int m = 1; m <= now.month; m++) {
      final mDate = DateTime(now.year, m, 1);
      final mExps = widget.expenses
          .where((e) => e.date.year == now.year && e.date.month == m)
          .toList();
      final mSum = mExps.fold(0.0, (s, e) => s + e.amount);
      final pmSum = widget.expenses
          .where((e) => e.date.year == now.year - 1 && e.date.month == m)
          .fold(0.0, (s, e) => s + e.amount);

      cumYear += mSum;
      cumPrevYear += pmSum;

      yearPoints.add(_CumulativePoint(
        date: mDate,
        label: DateFormat('MMM yyyy', 'it_IT').format(mDate),
        periodSpend: mSum,
        cumulativeSpend: cumYear,
        referenceCumulative: cumPrevYear,
        expenses: mExps,
      ));
    }
    _zoomData[CashflowZoomLevel.year] = yearPoints;

    _currentPoints = _zoomData[_zoomLevel] ?? [];
    _selectedIndex =
        _currentPoints.isNotEmpty ? _currentPoints.length - 1 : null;
  }

  @override
  Widget build(BuildContext context) {
    if (widget.expenses.isEmpty || _currentPoints.isEmpty) {
      return Container(
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: const Color(0xFF141418),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Colors.white10),
        ),
        child: Row(
          children: [
            Icon(Icons.show_chart_rounded,
                color: widget.accentColor.withValues(alpha: 0.5), size: 24),
            const SizedBox(width: 12),
            const Text(
              'Nessuna spesa registrata per generare il grafico',
              style: TextStyle(color: Colors.white54, fontSize: 12),
            ),
          ],
        ),
      );
    }

    final selectedPoint =
        (_selectedIndex != null && _selectedIndex! < _currentPoints.length)
            ? _currentPoints[_selectedIndex!]
            : _currentPoints.last;

    final isUnderPace = selectedPoint.isUnderPace;
    final paceColor =
        isUnderPace ? const Color(0xFF10B981) : const Color(0xFFF59E0B);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
          child: Row(
            children: [
              Icon(Icons.insights_rounded, size: 17, color: widget.accentColor),
              const SizedBox(width: 8),
              Text(
                widget.title,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              ),
            ],
          ),
        ),

        // Banner Full-Width con SolducciChartScaffold
        SolducciChartScaffold(
          height: 290,
          pointCount: _currentPoints.length,
          selectedIndex: _selectedIndex,
          accentColor: paceColor,
          zoomLabels: CashflowZoomLevel.values.map((e) => e.label).toList(),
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
              _zoomLevel = CashflowZoomLevel.values[idx];
              _currentPoints = _zoomData[_zoomLevel] ?? [];
              _selectedIndex =
                  _currentPoints.isNotEmpty ? _currentPoints.length - 1 : null;
              _rangeStartIndex = null;
              _rangeEndIndex = null;
            });
          },
          canvasBuilder: (context, width, morphValue) {
            return CustomPaint(
              size: Size(width, 290),
              painter: _CumulativeCashflowPainter(
                points: _currentPoints,
                selectedIndex: _selectedIndex,
                rangeStartIndex: _rangeStartIndex,
                rangeEndIndex: _rangeEndIndex,
                morphProgress: morphValue,
              ),
            );
          },
          overlayBuilder: (context, width) {
            final delta = selectedPoint.deltaVsReference;
            final deltaPrefix = delta > 0 ? '+' : '';
            final hasRange =
                _rangeStartIndex != null && _rangeEndIndex != null;
            final rangeDelta = hasRange
                ? (_currentPoints[_rangeEndIndex!].cumulativeSpend -
                    _currentPoints[_rangeStartIndex!].cumulativeSpend)
                : 0.0;

            return [
              // Top-Left: Cumulativo + Confronto Ritmo vs Periodo Precedente
              Positioned(
                top: 12,
                left: 16,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${selectedPoint.cumulativeSpend.toStringAsFixed(2)} €',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                        letterSpacing: -0.5,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: paceColor.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                                color: paceColor.withValues(alpha: 0.45)),
                          ),
                          child: Text(
                            '$deltaPrefix${delta.toStringAsFixed(2)} € vs prec.',
                            style: TextStyle(
                              color: paceColor,
                              fontSize: 10.5,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '• ${selectedPoint.label}',
                          style: const TextStyle(
                            color: Colors.white54,
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              // Top-Right: Spesa del singolo periodo selezionato
              Positioned(
                top: 14,
                right: 14,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.white12),
                  ),
                  child: Text(
                    '+${selectedPoint.periodSpend.toStringAsFixed(2)} €',
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),

              // Range Compare Floating Pill (quando 2 dita confrontano due date)
              if (hasRange)
                Positioned(
                  top: 72,
                  left: 16,
                  right: 16,
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1E1E24).withValues(alpha: 0.94),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                            color: const Color(0xFF8B5CF6)
                                .withValues(alpha: 0.65)),
                        boxShadow: [
                          BoxShadow(
                            color:
                                const Color(0xFF8B5CF6).withValues(alpha: 0.25),
                            blurRadius: 12,
                          ),
                        ],
                      ),
                      child: Text(
                        '${_currentPoints[_rangeStartIndex!].label} → ${_currentPoints[_rangeEndIndex!].label}: +${rangeDelta.toStringAsFixed(2)} €',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ),
            ];
          },
        ),

        // Bottom context panel con le spese del punto selezionato
        _buildBottomExpensesStrip(selectedPoint),
      ],
    );
  }

  Widget _buildBottomExpensesStrip(_CumulativePoint point) {
    if (point.expenses.isEmpty) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
        child: Text(
          'Nessuna spesa registrata il ${point.label} • Trascina sul grafico per esplorare',
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.42),
            fontSize: 11,
          ),
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF141418),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${point.label.toUpperCase()} • ${point.expenses.length} ${point.expenses.length == 1 ? 'SPESA' : 'SPESE'}',
            style: const TextStyle(
              color: Colors.white38,
              fontSize: 10,
              fontWeight: FontWeight.bold,
              letterSpacing: 1.0,
            ),
          ),
          const SizedBox(height: 6),
          ...point.expenses.take(3).map(
                (exp) => InkWell(
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => ExpenseDetailView(expenseId: exp.id),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            exp.description,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w500,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        Text(
                          '-${exp.amount.toStringAsFixed(2)} €',
                          style: const TextStyle(
                            color: Color(0xFFF59E0B),
                            fontSize: 12.5,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
        ],
      ),
    );
  }
}

class _CumulativeCashflowPainter extends CustomPainter {
  final List<_CumulativePoint> points;
  final int? selectedIndex;
  final int? rangeStartIndex;
  final int? rangeEndIndex;
  final double morphProgress;

  _CumulativeCashflowPainter({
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
    final double usableHeight = math.max(40.0, size.height - topPad - bottomPad);

    double maxVal = 1.0;
    for (final p in points) {
      if (p.cumulativeSpend > maxVal) maxVal = p.cumulativeSpend;
      if (p.referenceCumulative > maxVal) maxVal = p.referenceCumulative;
    }
    maxVal *= 1.12;

    final stepX =
        points.length > 1 ? size.width / (points.length - 1) : size.width;

    double getY(double val) {
      final ratio = (val / maxVal).clamp(0.0, 1.0) * (0.25 + 0.75 * morphProgress);
      return size.height - bottomPad - ratio * usableHeight;
    }

    // 1. Highlight Range Compare band (2-finger compare)
    if (rangeStartIndex != null && rangeEndIndex != null) {
      final x1 = rangeStartIndex! * stepX;
      final x2 = rangeEndIndex! * stepX;
      final rangeRect = Rect.fromLTRB(x1, topPad - 10, x2, size.height - bottomPad);
      canvas.drawRect(
        rangeRect,
        Paint()..color = const Color(0xFF8B5CF6).withValues(alpha: 0.14),
      );
    }

    // 2. Build Primary & Reference Ghost paths
    final primaryPath = Path();
    final refPath = Path();
    final areaFillPath = Path();
    final offsets = <Offset>[];
    final refOffsets = <Offset>[];

    for (int i = 0; i < points.length; i++) {
      final x = i * stepX;
      final y = getY(points[i].cumulativeSpend);
      final ry = getY(points[i].referenceCumulative);
      offsets.add(Offset(x, y));
      refOffsets.add(Offset(x, ry));

      if (i == 0) {
        primaryPath.moveTo(x, y);
        refPath.moveTo(x, ry);
        areaFillPath.moveTo(x, size.height - bottomPad);
        areaFillPath.lineTo(x, y);
      } else {
        final prev = offsets[i - 1];
        final prevRef = refOffsets[i - 1];
        final midX = (prev.dx + x) / 2;
        primaryPath.cubicTo(midX, prev.dy, midX, y, x, y);
        refPath.cubicTo(midX, prevRef.dy, midX, ry, x, ry);
        areaFillPath.cubicTo(midX, prev.dy, midX, y, x, y);
      }
    }

    areaFillPath.lineTo(offsets.last.dx, size.height - bottomPad);
    areaFillPath.close();

    final lastPoint = points.last;
    final isUnderPace = lastPoint.isUnderPace;
    final mainColor =
        isUnderPace ? const Color(0xFF10B981) : const Color(0xFFF59E0B);

    // 3. Soft Neon Gradient Fill under Primary Curve
    final gradient = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [
        mainColor.withValues(alpha: 0.28),
        mainColor.withValues(alpha: 0.0),
      ],
    );
    canvas.drawPath(
      areaFillPath,
      Paint()
        ..shader = gradient.createShader(
            Rect.fromLTRB(0, topPad, size.width, size.height - bottomPad))
        ..style = PaintingStyle.fill,
    );

    // 4. Dashed Ghost Comparison Curve (Previous Month / Period)
    final refPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.30)
      ..strokeWidth = 1.6
      ..style = PaintingStyle.stroke;

    for (final metric in refPath.computeMetrics()) {
      double dist = 0.0;
      const dash = 5.0;
      const gap = 4.0;
      while (dist < metric.length) {
        final extract = metric.extractPath(dist, math.min(dist + dash, metric.length));
        canvas.drawPath(extract, refPaint);
        dist += dash + gap;
      }
    }

    // 5. Primary Curve
    canvas.drawPath(
      primaryPath,
      Paint()
        ..color = mainColor
        ..strokeWidth = 2.6
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round,
    );

    // 6. Selected Point Crosshair & Neon Dot
    if (selectedIndex != null && selectedIndex! < offsets.length) {
      final sel = offsets[selectedIndex!];
      final selPt = points[selectedIndex!];
      final dotColor = selPt.isUnderPace
          ? const Color(0xFF10B981)
          : const Color(0xFFF59E0B);

      canvas.drawLine(
        Offset(sel.dx, topPad - 8),
        Offset(sel.dx, size.height - bottomPad),
        Paint()
          ..color = Colors.white30
          ..strokeWidth = 1.0,
      );

      canvas.drawCircle(
        sel,
        9,
        Paint()
          ..color = dotColor.withValues(alpha: 0.45)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9),
      );
      canvas.drawCircle(sel, 4.5, Paint()..color = dotColor);
      canvas.drawCircle(sel, 2.0, Paint()..color = Colors.white);
    }
  }

  @override
  bool shouldRepaint(covariant _CumulativeCashflowPainter oldDelegate) {
    return oldDelegate.points != points ||
        oldDelegate.selectedIndex != selectedIndex ||
        oldDelegate.rangeStartIndex != rangeStartIndex ||
        oldDelegate.rangeEndIndex != rangeEndIndex ||
        oldDelegate.morphProgress != morphProgress;
  }
}
