import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:solducci/models/investment_asset.dart';
import 'package:solducci/widgets/charts/solducci_chart_scaffold.dart';

enum PortfolioTimeframe {
  oneMonth('1M'),
  threeMonths('3M'),
  sixMonths('6M'),
  ytd('YTD'),
  oneYear('1A'),
  max('MAX');

  final String label;
  const PortfolioTimeframe(this.label);
}

class _PortfolioPoint {
  final DateTime date;
  final String label;
  final double marketValue;
  final double investedCapital;

  const _PortfolioPoint({
    required this.date,
    required this.label,
    required this.marketValue,
    required this.investedCapital,
  });

  double get pnl => marketValue - investedCapital;
  double get roiPercent =>
      investedCapital > 0 ? (pnl / investedCapital) * 100 : 0.0;
  bool get isProfitable => pnl >= -0.01;
}

class PortfolioPerformanceBannerChart extends StatefulWidget {
  final List<InvestmentAsset> assets;
  final double totalValue;
  final double investedCapital;
  final double totalDividends;

  const PortfolioPerformanceBannerChart({
    super.key,
    required this.assets,
    required this.totalValue,
    required this.investedCapital,
    this.totalDividends = 0.0,
  });

  @override
  State<PortfolioPerformanceBannerChart> createState() =>
      _PortfolioPerformanceBannerChartState();
}

class _PortfolioPerformanceBannerChartState
    extends State<PortfolioPerformanceBannerChart> {
  PortfolioTimeframe _timeframe = PortfolioTimeframe.max;
  final Map<PortfolioTimeframe, List<_PortfolioPoint>> _seriesByTimeframe = {};
  List<_PortfolioPoint> _currentPoints = [];
  int? _selectedIndex;
  int? _rangeStartIndex;
  int? _rangeEndIndex;

  @override
  void initState() {
    super.initState();
    _computeSeries();
  }

  @override
  void didUpdateWidget(covariant PortfolioPerformanceBannerChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.assets != widget.assets ||
        oldWidget.totalValue != widget.totalValue ||
        oldWidget.investedCapital != widget.investedCapital) {
      _computeSeries();
    }
  }

  void _computeSeries() {
    _seriesByTimeframe.clear();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    // Costruisci la serie storica grezza ordinata per createdAt degli asset
    final sortedAssets = List<InvestmentAsset>.from(widget.assets)
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));

    final rawPoints = <_PortfolioPoint>[];
    if (sortedAssets.isEmpty) {
      rawPoints.add(_PortfolioPoint(
        date: today.subtract(const Duration(days: 30)),
        label: DateFormat('dd MMM', 'it_IT')
            .format(today.subtract(const Duration(days: 30))),
        marketValue: 0,
        investedCapital: 0,
      ));
      rawPoints.add(_PortfolioPoint(
        date: today,
        label: 'Oggi',
        marketValue: widget.totalValue,
        investedCapital: widget.investedCapital,
      ));
    } else {
      double cumInvested = 0.0;
      double cumMarket = 0.0;

      // Punto iniziale a 0 il giorno prima del primo asset
      final firstDay = DateTime(
        sortedAssets.first.createdAt.year,
        sortedAssets.first.createdAt.month,
        sortedAssets.first.createdAt.day,
      ).subtract(const Duration(days: 1));
      rawPoints.add(_PortfolioPoint(
        date: firstDay,
        label: DateFormat('dd MMM yy', 'it_IT').format(firstDay),
        marketValue: 0.0,
        investedCapital: 0.0,
      ));

      for (final asset in sortedAssets) {
        cumInvested += asset.investedCapital;
        cumMarket += asset.currentValue;
        final d = DateTime(
          asset.createdAt.year,
          asset.createdAt.month,
          asset.createdAt.day,
        );
        rawPoints.add(_PortfolioPoint(
          date: d,
          label: d == today
              ? 'Oggi'
              : DateFormat('dd MMM yy', 'it_IT').format(d),
          marketValue: cumMarket,
          investedCapital: cumInvested,
        ));
      }

      // Garantisci sempre il punto finale "Oggi" con i valori reali correnti
      if (rawPoints.last.date.isBefore(today)) {
        rawPoints.add(_PortfolioPoint(
          date: today,
          label: 'Oggi',
          marketValue: widget.totalValue,
          investedCapital: widget.investedCapital,
        ));
      }
    }

    for (final tf in PortfolioTimeframe.values) {
      DateTime cutoff;
      switch (tf) {
        case PortfolioTimeframe.oneMonth:
          cutoff = today.subtract(const Duration(days: 30));
          break;
        case PortfolioTimeframe.threeMonths:
          cutoff = today.subtract(const Duration(days: 90));
          break;
        case PortfolioTimeframe.sixMonths:
          cutoff = today.subtract(const Duration(days: 180));
          break;
        case PortfolioTimeframe.ytd:
          cutoff = DateTime(now.year, 1, 1);
          break;
        case PortfolioTimeframe.oneYear:
          cutoff = today.subtract(const Duration(days: 365));
          break;
        case PortfolioTimeframe.max:
          cutoff = DateTime(2000);
          break;
      }

      final filtered = rawPoints.where((p) => !p.date.isBefore(cutoff)).toList();
      if (filtered.length < 2) {
        // Se nella finestra scelta ci sono meno di 2 punti, prendiamo l'ultimo punto precedente come anchor
        final prior = rawPoints.lastWhere(
          (p) => p.date.isBefore(cutoff),
          orElse: () => rawPoints.first,
        );
        final list = <_PortfolioPoint>[
          _PortfolioPoint(
            date: cutoff,
            label: DateFormat('dd MMM', 'it_IT').format(cutoff),
            marketValue: prior.marketValue,
            investedCapital: prior.investedCapital,
          ),
          ...filtered,
        ];
        if (list.length < 2) {
          list.add(_PortfolioPoint(
            date: today,
            label: 'Oggi',
            marketValue: widget.totalValue,
            investedCapital: widget.investedCapital,
          ));
        }
        _seriesByTimeframe[tf] = list;
      } else {
        _seriesByTimeframe[tf] = filtered;
      }
    }

    _currentPoints = _seriesByTimeframe[_timeframe] ?? [];
    _selectedIndex =
        _currentPoints.isNotEmpty ? _currentPoints.length - 1 : null;
  }

  @override
  Widget build(BuildContext context) {
    final selected =
        (_selectedIndex != null && _selectedIndex! < _currentPoints.length)
            ? _currentPoints[_selectedIndex!]
            : _currentPoints.last;

    final isProfitable = selected.isProfitable;
    final pnlColor =
        isProfitable ? const Color(0xFF10B981) : const Color(0xFFEF4444);

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: const Color(0xFF09090B),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.white12),
      ),
      child: SolducciChartScaffold(
        height: 295,
        pointCount: _currentPoints.length,
        selectedIndex: _selectedIndex,
        accentColor: pnlColor,
        zoomLabels: PortfolioTimeframe.values.map((e) => e.label).toList(),
        zoomIndex: _timeframe.index,
        onSelectedIndexChanged: (idx) {
          setState(() => _selectedIndex = idx);
        },
        isZeroCrossing: (prev, curr) {
          if (prev >= _currentPoints.length || curr >= _currentPoints.length) {
            return false;
          }
          return _currentPoints[prev].pnl * _currentPoints[curr].pnl < 0;
        },
        onRangeChanged: (start, end) {
          setState(() {
            _rangeStartIndex = start;
            _rangeEndIndex = end;
          });
        },
        onZoomIndexChanged: (idx) {
          setState(() {
            _timeframe = PortfolioTimeframe.values[idx];
            _currentPoints = _seriesByTimeframe[_timeframe] ?? [];
            _selectedIndex =
                _currentPoints.isNotEmpty ? _currentPoints.length - 1 : null;
            _rangeStartIndex = null;
            _rangeEndIndex = null;
          });
        },
        canvasBuilder: (context, width, morphValue) {
          return CustomPaint(
            size: Size(width, 295),
            painter: _PortfolioBannerPainter(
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
          final rangeDelta = hasRange
              ? (_currentPoints[_rangeEndIndex!].marketValue -
                  _currentPoints[_rangeStartIndex!].marketValue)
              : 0.0;
          final rangeBase = hasRange
              ? _currentPoints[_rangeStartIndex!].marketValue
              : 0.0;
          final rangePct = rangeBase > 0 ? (rangeDelta / rangeBase) * 100 : 0.0;

          return [
            // Top-Left: Valore di Mercato + P&L + ROI
            Positioned(
              top: 16,
              left: 18,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'CONTROVALORE • ${selected.label.toUpperCase()}',
                    style: const TextStyle(
                      color: Colors.white38,
                      fontSize: 10,
                      letterSpacing: 1.3,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Text(
                        '€ ${selected.marketValue.toStringAsFixed(2)}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 26,
                          fontWeight: FontWeight.w900,
                          letterSpacing: -0.5,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: pnlColor.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                              color: pnlColor.withValues(alpha: 0.45)),
                        ),
                        child: Text(
                          '${isProfitable ? '+' : ''}${selected.roiPercent.toStringAsFixed(1)}%',
                          style: TextStyle(
                            color: pnlColor,
                            fontSize: 11.5,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'P&L: ${isProfitable ? '+' : ''}€ ${selected.pnl.toStringAsFixed(2)}',
                    style: TextStyle(
                      color: pnlColor,
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),

            // Top-Right: Capitale Versato (Cost Basis) & Dividendi
            Positioned(
              top: 16,
              right: 16,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.white12),
                    ),
                    child: Text(
                      'Versato € ${selected.investedCapital.toStringAsFixed(0)}',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (widget.totalDividends > 0) ...[
                    const SizedBox(height: 5),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: const Color(0xFF10B981).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color:
                              const Color(0xFF10B981).withValues(alpha: 0.3),
                        ),
                      ),
                      child: Text(
                        'Cedole +€ ${widget.totalDividends.toStringAsFixed(2)}',
                        style: const TextStyle(
                          color: Color(0xFF10B981),
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),

            // Range Compare Pill (2-finger compare)
            if (hasRange)
              Positioned(
                top: 86,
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
                        color: const Color(0xFF818CF8).withValues(alpha: 0.65),
                      ),
                    ),
                    child: Text(
                      '${_currentPoints[_rangeStartIndex!].label} → ${_currentPoints[_rangeEndIndex!].label}: ${rangeDelta >= 0 ? '+' : ''}${rangeDelta.toStringAsFixed(2)} € (${rangePct >= 0 ? '+' : ''}${rangePct.toStringAsFixed(1)}%)',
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
    );
  }
}

class _PortfolioBannerPainter extends CustomPainter {
  final List<_PortfolioPoint> points;
  final int? selectedIndex;
  final int? rangeStartIndex;
  final int? rangeEndIndex;
  final double morphProgress;

  _PortfolioBannerPainter({
    required this.points,
    required this.selectedIndex,
    this.rangeStartIndex,
    this.rangeEndIndex,
    required this.morphProgress,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) return;

    const double topPad = 92.0;
    const double bottomPad = 40.0;
    final double usableHeight =
        math.max(40.0, size.height - topPad - bottomPad);

    double maxVal = 1.0;
    for (final p in points) {
      if (p.marketValue > maxVal) maxVal = p.marketValue;
      if (p.investedCapital > maxVal) maxVal = p.investedCapital;
    }
    maxVal *= 1.12;

    final stepX =
        points.length > 1 ? size.width / (points.length - 1) : size.width;

    double getY(double val) {
      final ratio =
          (val / maxVal).clamp(0.0, 1.0) * (0.25 + 0.75 * morphProgress);
      return size.height - bottomPad - ratio * usableHeight;
    }

    // 1. Highlight 2-finger range
    if (rangeStartIndex != null && rangeEndIndex != null) {
      final x1 = rangeStartIndex! * stepX;
      final x2 = rangeEndIndex! * stepX;
      canvas.drawRect(
        Rect.fromLTRB(x1, topPad - 8, x2, size.height - bottomPad),
        Paint()..color = const Color(0xFF6366F1).withValues(alpha: 0.14),
      );
    }

    // 2. Build Market Value (smooth) & Invested Capital (stepped) paths
    final marketPath = Path();
    final costPath = Path();
    final areaPath = Path();
    final marketOffsets = <Offset>[];
    final costOffsets = <Offset>[];

    for (int i = 0; i < points.length; i++) {
      final x = i * stepX;
      final my = getY(points[i].marketValue);
      final cy = getY(points[i].investedCapital);
      marketOffsets.add(Offset(x, my));
      costOffsets.add(Offset(x, cy));

      if (i == 0) {
        marketPath.moveTo(x, my);
        costPath.moveTo(x, cy);
        areaPath.moveTo(x, size.height - bottomPad);
        areaPath.lineTo(x, my);
      } else {
        final prevM = marketOffsets[i - 1];
        final midX = (prevM.dx + x) / 2;
        marketPath.cubicTo(midX, prevM.dy, midX, my, x, my);
        areaPath.cubicTo(midX, prevM.dy, midX, my, x, my);

        // Stepped cost basis
        final prevCY = costOffsets[i - 1].dy;
        costPath.lineTo(x, prevCY);
        costPath.lineTo(x, cy);
      }
    }

    areaPath.lineTo(marketOffsets.last.dx, size.height - bottomPad);
    areaPath.close();

    final lastPt = points.last;
    final mainColor = lastPt.isProfitable
        ? const Color(0xFF10B981)
        : const Color(0xFFEF4444);

    // 3. Gradient Fill
    final grad = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [
        mainColor.withValues(alpha: 0.28),
        mainColor.withValues(alpha: 0.0),
      ],
    );
    canvas.drawPath(
      areaPath,
      Paint()
        ..shader = grad.createShader(
            Rect.fromLTRB(0, topPad, size.width, size.height - bottomPad))
        ..style = PaintingStyle.fill,
    );

    // 4. Dashed Cost Basis Line
    final costPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.35)
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;

    for (final metric in costPath.computeMetrics()) {
      double dist = 0.0;
      const dash = 5.0;
      const gap = 4.0;
      while (dist < metric.length) {
        canvas.drawPath(
          metric.extractPath(dist, math.min(dist + dash, metric.length)),
          costPaint,
        );
        dist += dash + gap;
      }
    }

    // 5. Market Value Curve
    canvas.drawPath(
      marketPath,
      Paint()
        ..color = mainColor
        ..strokeWidth = 2.6
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round,
    );

    // 6. Selected Point Crosshair & Glow
    if (selectedIndex != null && selectedIndex! < marketOffsets.length) {
      final sel = marketOffsets[selectedIndex!];
      final selPt = points[selectedIndex!];
      final dotColor = selPt.isProfitable
          ? const Color(0xFF10B981)
          : const Color(0xFFEF4444);

      canvas.drawLine(
        Offset(sel.dx, topPad - 6),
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
  bool shouldRepaint(covariant _PortfolioBannerPainter oldDelegate) {
    return oldDelegate.points != points ||
        oldDelegate.selectedIndex != selectedIndex ||
        oldDelegate.rangeStartIndex != rangeStartIndex ||
        oldDelegate.rangeEndIndex != rangeEndIndex ||
        oldDelegate.morphProgress != morphProgress;
  }
}
