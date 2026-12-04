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
  months('Mesi'),
  weeks('Settimane');

  final String label;
  const WaterfallZoomLevel(this.label);
}

class WaterfallPeriodSelection {
  final DateTime start;
  final DateTime end;
  final String label;

  const WaterfallPeriodSelection({
    required this.start,
    required this.end,
    required this.label,
  });
}

class _WaterfallBucketPoint {
  final DateTime start;
  final DateTime end;
  final String label;
  final String shortLabel;
  final double income;
  final double expense;
  final Map<Tipologia, double> categoryTotals;

  const _WaterfallBucketPoint({
    required this.start,
    required this.end,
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
  final ValueChanged<WaterfallPeriodSelection?>? onPeriodChanged;

  const CashflowWaterfallChart({
    super.key,
    required this.expenses,
    required this.incomes,
    this.onPeriodChanged,
  });

  @override
  State<CashflowWaterfallChart> createState() => _CashflowWaterfallChartState();
}

class _CashflowWaterfallChartState extends State<CashflowWaterfallChart> {
  static const int _maxVisibleMonths = 6;
  static const int _maxVisibleWeeks = 8;

  WaterfallZoomLevel _zoomLevel = WaterfallZoomLevel.months;
  final Map<WaterfallZoomLevel, List<_WaterfallBucketPoint>> _seriesByZoom = {};
  List<_WaterfallBucketPoint> _allPoints = [];
  int _windowStart = 0;
  int? _selectedIndex;
  int? _rangeStartIndex;
  int? _rangeEndIndex;

  int get _maxVisibleForZoom {
    switch (_zoomLevel) {
      case WaterfallZoomLevel.weeks:
        return _maxVisibleWeeks;
      case WaterfallZoomLevel.months:
        return _maxVisibleMonths;
      case WaterfallZoomLevel.all:
        return math.max(1, _allPoints.length);
    }
  }

  List<_WaterfallBucketPoint> get _visiblePoints {
    final maxVis = _maxVisibleForZoom;
    if (_allPoints.length <= maxVis) return _allPoints;
    final maxStart = _allPoints.length - maxVis;
    final start = _windowStart.clamp(0, maxStart);
    return _allPoints.sublist(start, start + maxVis);
  }

  @override
  void initState() {
    super.initState();
    _computeSeries(notifyParent: true, resetSelection: true);
  }

  @override
  void didUpdateWidget(covariant CashflowWaterfallChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_listChanged(oldWidget.expenses, widget.expenses) ||
        _listChanged(oldWidget.incomes, widget.incomes)) {
      _computeSeries(notifyParent: true, resetSelection: false);
    }
  }

  bool _listChanged<T>(List<T> a, List<T> b) {
    if (identical(a, b)) return false;
    if (a.length != b.length) return true;
    for (int i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return true;
    }
    return false;
  }

  void _computeSeries({
    bool notifyParent = false,
    bool resetSelection = false,
  }) {
    final prevVis = _visiblePoints;
    final DateTime? prevSelectedStart =
        (_selectedIndex != null &&
                _selectedIndex! >= 0 &&
                _selectedIndex! < prevVis.length)
            ? prevVis[_selectedIndex!].start
            : null;

    _seriesByZoom.clear();

    // 1. Aggregazione Mensile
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
      _allPoints = [];
      _selectedIndex = null;
      if (notifyParent) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) widget.onPeriodChanged?.call(null);
        });
      }
      return;
    }

    final sortedMonthKeys = monthKeys.toList()..sort();
    final monthPoints = <_WaterfallBucketPoint>[];

    for (final key in sortedMonthKeys) {
      final parts = key.split('-');
      final y = int.parse(parts[0]);
      final m = int.parse(parts[1]);
      final mStart = DateTime(y, m, 1);
      final mEnd = DateTime(y, m + 1, 0, 23, 59, 59);
      final exps = expByMonth[key] ?? [];
      final incs = incByMonth[key] ?? [];

      final catTotals = <Tipologia, double>{};
      for (final e in exps) {
        catTotals[e.type] = (catTotals[e.type] ?? 0.0) + e.amount;
      }

      monthPoints.add(_WaterfallBucketPoint(
        start: mStart,
        end: mEnd,
        label: DateFormat('MMMM yyyy', 'it_IT').format(mStart),
        shortLabel: DateFormat('MMM', 'it_IT').format(mStart).toUpperCase(),
        income: incs.fold(0.0, (s, i) => s + i.amount),
        expense: exps.fold(0.0, (s, e) => s + e.amount),
        categoryTotals: catTotals,
      ));
    }

    // 2. Aggregazione Settimanale (Lunedì - Domenica)
    DateTime weekStartOf(DateTime d) {
      final day = DateTime(d.year, d.month, d.day);
      return day.subtract(Duration(days: day.weekday - 1));
    }

    final weekStarts = <DateTime>{};
    final expByWeek = <DateTime, List<Expense>>{};
    final incByWeek = <DateTime, List<Income>>{};

    for (final e in widget.expenses) {
      final ws = weekStartOf(e.date);
      weekStarts.add(ws);
      expByWeek.putIfAbsent(ws, () => []).add(e);
    }
    for (final i in widget.incomes) {
      final ws = weekStartOf(i.date);
      weekStarts.add(ws);
      incByWeek.putIfAbsent(ws, () => []).add(i);
    }

    final sortedWeeks = weekStarts.toList()..sort();
    final weekPoints = <_WaterfallBucketPoint>[];
    for (final ws in sortedWeeks) {
      final we = DateTime(ws.year, ws.month, ws.day + 6, 23, 59, 59);
      final exps = expByWeek[ws] ?? [];
      final incs = incByWeek[ws] ?? [];

      final catTotals = <Tipologia, double>{};
      for (final e in exps) {
        catTotals[e.type] = (catTotals[e.type] ?? 0.0) + e.amount;
      }

      final startStr = DateFormat('dd MMM', 'it_IT').format(ws);
      final endStr = DateFormat('dd MMM', 'it_IT').format(we);

      weekPoints.add(_WaterfallBucketPoint(
        start: ws,
        end: we,
        label: '$startStr - $endStr',
        shortLabel: DateFormat('dd/MM').format(ws),
        income: incs.fold(0.0, (s, i) => s + i.amount),
        expense: exps.fold(0.0, (s, e) => s + e.amount),
        categoryTotals: catTotals,
      ));
    }

    _seriesByZoom[WaterfallZoomLevel.all] = monthPoints;
    _seriesByZoom[WaterfallZoomLevel.months] = monthPoints;
    _seriesByZoom[WaterfallZoomLevel.weeks] = weekPoints;

    _applyZoomPoints(
      _zoomLevel,
      notifyInPostFrame: notifyParent,
      preserveStart: resetSelection ? null : prevSelectedStart,
    );
  }

  void _applyZoomPoints(
    WaterfallZoomLevel level, {
    bool notifyInPostFrame = false,
    DateTime? preserveStart,
  }) {
    _zoomLevel = level;
    _allPoints = _seriesByZoom[level] ?? [];
    final maxVis = _maxVisibleForZoom;
    final maxStart = (_allPoints.length - maxVis).clamp(0, 100000);

    if (preserveStart != null && _allPoints.isNotEmpty) {
      _windowStart = _windowStart.clamp(0, maxStart);
      final vis = _visiblePoints;
      final matchInVis = vis.indexWhere((p) => p.start == preserveStart);
      if (matchInVis >= 0) {
        _selectedIndex = matchInVis;
      } else {
        final matchAll = _allPoints.indexWhere((p) => p.start == preserveStart);
        if (matchAll >= 0) {
          _windowStart = matchAll.clamp(0, maxStart);
          final updatedVis = _visiblePoints;
          final reMatch =
              updatedVis.indexWhere((p) => p.start == preserveStart);
          _selectedIndex =
              reMatch >= 0 ? reMatch : (updatedVis.length - 1).clamp(0, 100000);
        } else {
          _windowStart = maxStart;
          _selectedIndex = vis.isNotEmpty ? vis.length - 1 : null;
        }
      }
    } else {
      _windowStart = maxStart;
      final vis = _visiblePoints;
      _selectedIndex = vis.isNotEmpty ? vis.length - 1 : null;
    }

    _rangeStartIndex = null;
    _rangeEndIndex = null;

    if (notifyInPostFrame) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _emitPeriodSelection();
      });
    } else {
      _emitPeriodSelection();
    }
  }

  void _emitPeriodSelection() {
    if (widget.onPeriodChanged == null) return;
    final vis = _visiblePoints;
    if (vis.isEmpty) {
      widget.onPeriodChanged!(null);
      return;
    }

    if (_rangeStartIndex != null &&
        _rangeEndIndex != null &&
        _rangeEndIndex! < vis.length) {
      final first = vis[_rangeStartIndex!];
      final last = vis[_rangeEndIndex!];
      widget.onPeriodChanged!(
        WaterfallPeriodSelection(
          start: first.start,
          end: last.end,
          label: '${first.shortLabel} → ${last.shortLabel}',
        ),
      );
      return;
    }

    final idx = (_selectedIndex ?? vis.length - 1).clamp(0, vis.length - 1);
    final pt = vis[idx];
    widget.onPeriodChanged!(
      WaterfallPeriodSelection(
        start: pt.start,
        end: pt.end,
        label: pt.label,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final visiblePoints = _visiblePoints;
    if (visiblePoints.isEmpty) {
      return const SizedBox.shrink();
    }

    final selected =
        (_selectedIndex != null && _selectedIndex! < visiblePoints.length)
            ? visiblePoints[_selectedIndex!]
            : visiblePoints.last;

    final netColor = selected.isPositive
        ? const Color(0xFF10B981)
        : const Color(0xFFEF4444);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 10),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Row(
                children: [
                  Icon(Icons.waterfall_chart_rounded,
                      size: 18, color: Color(0xFF8B5CF6)),
                  SizedBox(width: 8),
                  Text(
                    'Cashflow & Risparmio Netto',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
              if (_allPoints.length > visiblePoints.length)
                Text(
                  'Scorri asse in basso',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.35),
                    fontSize: 10.5,
                  ),
                ),
            ],
          ),
        ),

        SolducciChartScaffold(
          height: 295,
          pointCount: visiblePoints.length,
          totalPointCount: _allPoints.length,
          windowStart: _windowStart,
          selectedIndex: _selectedIndex,
          accentColor: const Color(0xFF8B5CF6),
          panZoneBottomHeight: 44.0,
          slotHitTesting: true,
          zoomLabels: WaterfallZoomLevel.values.map((e) => e.label).toList(),
          zoomIndex: _zoomLevel.index,
          onWindowStartChanged: (next) {
            setState(() {
              _windowStart = next;
              _rangeStartIndex = null;
              _rangeEndIndex = null;
              final visLen = _visiblePoints.length;
              if (visLen > 0) {
                _selectedIndex =
                    (_selectedIndex ?? visLen - 1).clamp(0, visLen - 1);
              }
            });
            _emitPeriodSelection();
          },
          onSelectedIndexChanged: (idx) {
            setState(() => _selectedIndex = idx);
            _emitPeriodSelection();
          },
          onRangeChanged: (start, end) {
            setState(() {
              _rangeStartIndex = start;
              _rangeEndIndex = end;
            });
            _emitPeriodSelection();
          },
          onZoomIndexChanged: (idx) {
            setState(() {
              _applyZoomPoints(WaterfallZoomLevel.values[idx]);
            });
          },
          canvasBuilder: (context, width, morphValue) {
            return CustomPaint(
              size: Size(width, 295),
              painter: _WaterfallPainter(
                points: visiblePoints,
                selectedIndex: _selectedIndex,
                rangeStartIndex: _rangeStartIndex,
                rangeEndIndex: _rangeEndIndex,
                morphProgress: morphValue,
              ),
            );
          },
          overlayBuilder: (context, width) {
            final hasRange = _rangeStartIndex != null &&
                _rangeEndIndex != null &&
                _rangeEndIndex! < visiblePoints.length;
            double rangeNet = 0.0;
            if (hasRange) {
              for (int i = _rangeStartIndex!; i <= _rangeEndIndex!; i++) {
                rangeNet += visiblePoints[i].net;
              }
            }

            return [
              // Top-Left: Fascia selezionata + Netto + Savings Rate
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

              // Top-Right: Entrate & Uscite della fascia selezionata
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
                        '${visiblePoints[_rangeStartIndex!].shortLabel} → ${visiblePoints[_rangeEndIndex!].shortLabel}: Netto ${rangeNet >= 0 ? '+' : ''}${rangeNet.toStringAsFixed(2)} €',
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

        // Top 3 categorie impattanti della fascia selezionata
        _buildTopCategoriesStrip(selected),
      ],
    );
  }

  Widget _buildTopCategoriesStrip(_WaterfallBucketPoint point) {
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
  final List<_WaterfallBucketPoint> points;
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
    const double bottomPad = 44.0;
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

    // 2. Highlight vertical slot of selected bar
    if (selectedIndex != null && selectedIndex! < points.length) {
      final sx = selectedIndex! * slotWidth;
      canvas.drawRect(
        Rect.fromLTRB(sx + 2, topPad - 4, sx + slotWidth - 2, baselineY),
        Paint()..color = Colors.white.withValues(alpha: 0.04),
      );
    }

    // 3. Baseline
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

    canvas.drawPath(
      netPath,
      Paint()
        ..color = const Color(0xFFA78BFA)
        ..strokeWidth = 2.2
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round,
    );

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
