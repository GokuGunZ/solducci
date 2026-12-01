import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:solducci/models/asset_price_snapshot.dart';
import 'package:solducci/models/investment_asset.dart';
import 'package:solducci/widgets/charts/solducci_chart_scaffold.dart';

enum AssetTimeframe {
  oneMonth('1M'),
  threeMonths('3M'),
  oneYear('1A'),
  max('MAX');

  final String label;
  const AssetTimeframe(this.label);
}

class AssetPriceTimelineChart extends StatefulWidget {
  final InvestmentAsset asset;
  final List<AssetPriceSnapshot> history;

  const AssetPriceTimelineChart({
    super.key,
    required this.asset,
    required this.history,
  });

  @override
  State<AssetPriceTimelineChart> createState() =>
      _AssetPriceTimelineChartState();
}

class _AssetPriceTimelineChartState extends State<AssetPriceTimelineChart> {
  AssetTimeframe _timeframe = AssetTimeframe.max;
  final Map<AssetTimeframe, List<AssetPriceSnapshot>> _pointsByTf = {};
  List<AssetPriceSnapshot> _currentPoints = [];
  int? _selectedIndex;
  int? _rangeStartIndex;
  int? _rangeEndIndex;

  @override
  void initState() {
    super.initState();
    _computeSeries();
  }

  @override
  void didUpdateWidget(covariant AssetPriceTimelineChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.history != widget.history ||
        oldWidget.asset.currentPrice != widget.asset.currentPrice) {
      _computeSeries();
    }
  }

  void _computeSeries() {
    _pointsByTf.clear();
    final now = DateTime.now();

    final sorted = List<AssetPriceSnapshot>.from(widget.history)
      ..sort((a, b) => a.timestamp.compareTo(b.timestamp));

    if (sorted.isEmpty) {
      sorted.add(AssetPriceSnapshot(
        id: 'init',
        assetId: widget.asset.id,
        price: widget.asset.currentPrice,
        timestamp: widget.asset.createdAt,
      ));
    }
    if (sorted.length == 1) {
      sorted.add(AssetPriceSnapshot(
        id: 'now',
        assetId: widget.asset.id,
        price: widget.asset.currentPrice,
        timestamp: now,
      ));
    }

    for (final tf in AssetTimeframe.values) {
      DateTime cutoff;
      switch (tf) {
        case AssetTimeframe.oneMonth:
          cutoff = now.subtract(const Duration(days: 30));
          break;
        case AssetTimeframe.threeMonths:
          cutoff = now.subtract(const Duration(days: 90));
          break;
        case AssetTimeframe.oneYear:
          cutoff = now.subtract(const Duration(days: 365));
          break;
        case AssetTimeframe.max:
          cutoff = DateTime(2000);
          break;
      }

      final filtered =
          sorted.where((s) => !s.timestamp.isBefore(cutoff)).toList();
      if (filtered.length < 2) {
        _pointsByTf[tf] = sorted.length >= 2 ? sorted.sublist(math.max(0, sorted.length - 2)) : sorted;
      } else {
        _pointsByTf[tf] = filtered;
      }
    }

    _currentPoints = _pointsByTf[_timeframe] ?? sorted;
    _selectedIndex =
        _currentPoints.isNotEmpty ? _currentPoints.length - 1 : null;
  }

  @override
  Widget build(BuildContext context) {
    if (_currentPoints.isEmpty) return const SizedBox.shrink();

    final selected =
        (_selectedIndex != null && _selectedIndex! < _currentPoints.length)
            ? _currentPoints[_selectedIndex!]
            : _currentPoints.last;

    final pmc = widget.asset.averageBuyPrice;
    final isAbovePmc = pmc <= 0 || selected.price >= pmc;
    final mainColor =
        isAbovePmc ? const Color(0xFF10B981) : const Color(0xFFEF4444);
    final pctVsPmc =
        pmc > 0 ? ((selected.price - pmc) / pmc) * 100 : 0.0;

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: const Color(0xFF09090B),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: Colors.white12),
      ),
      child: SolducciChartScaffold(
        height: 250,
        pointCount: _currentPoints.length,
        selectedIndex: _selectedIndex,
        accentColor: mainColor,
        zoomLabels: AssetTimeframe.values.map((e) => e.label).toList(),
        zoomIndex: _timeframe.index,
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
            _timeframe = AssetTimeframe.values[idx];
            _currentPoints = _pointsByTf[_timeframe] ?? [];
            _selectedIndex =
                _currentPoints.isNotEmpty ? _currentPoints.length - 1 : null;
            _rangeStartIndex = null;
            _rangeEndIndex = null;
          });
        },
        canvasBuilder: (context, width, morphValue) {
          return CustomPaint(
            size: Size(width, 250),
            painter: _AssetPricePainter(
              points: _currentPoints,
              pmc: pmc,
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
              ? (_currentPoints[_rangeEndIndex!].price -
                  _currentPoints[_rangeStartIndex!].price)
              : 0.0;
          final rangeBase =
              hasRange ? _currentPoints[_rangeStartIndex!].price : 0.0;
          final rangePct = rangeBase > 0 ? (rangeDelta / rangeBase) * 100 : 0.0;

          String eventTag = 'Rilevazione';
          if (selected.isPurchase) eventTag = 'Acquisto';
          if (selected.isSale) eventTag = 'Vendita';
          if (selected.isAdjustment) eventTag = 'Rettifica';

          return [
            // Top-Left: Prezzo selezionato + % vs PMC + data
            Positioned(
              top: 14,
              left: 16,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '€ ${selected.price.toStringAsFixed(2)}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -0.4,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      if (pmc > 0) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: mainColor.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                                color: mainColor.withValues(alpha: 0.45)),
                          ),
                          child: Text(
                            '${pctVsPmc >= 0 ? '+' : ''}${pctVsPmc.toStringAsFixed(1)}% vs PMC',
                            style: TextStyle(
                              color: mainColor,
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                      ],
                      Text(
                        '${DateFormat('dd MMM yy', 'it_IT').format(selected.timestamp)} • $eventTag',
                        style: const TextStyle(
                          color: Colors.white54,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            // Top-Right: Pill PMC
            if (pmc > 0)
              Positioned(
                top: 14,
                right: 14,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFF818CF8).withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(
                      color: const Color(0xFF818CF8).withValues(alpha: 0.45),
                    ),
                  ),
                  child: Text(
                    'PMC € ${pmc.toStringAsFixed(2)}',
                    style: const TextStyle(
                      color: Color(0xFF818CF8),
                      fontSize: 10.5,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),

            // Range Compare Pill
            if (hasRange)
              Positioned(
                top: 68,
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
                        color: const Color(0xFF818CF8).withValues(alpha: 0.6),
                      ),
                    ),
                    child: Text(
                      '${rangeDelta >= 0 ? '+' : ''}${rangeDelta.toStringAsFixed(2)} € (${rangePct >= 0 ? '+' : ''}${rangePct.toStringAsFixed(1)}%)',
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

class _AssetPricePainter extends CustomPainter {
  final List<AssetPriceSnapshot> points;
  final double pmc;
  final int? selectedIndex;
  final int? rangeStartIndex;
  final int? rangeEndIndex;
  final double morphProgress;

  _AssetPricePainter({
    required this.points,
    required this.pmc,
    required this.selectedIndex,
    this.rangeStartIndex,
    this.rangeEndIndex,
    required this.morphProgress,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) return;

    const double topPad = 72.0;
    const double bottomPad = 36.0;
    final double usableHeight =
        math.max(40.0, size.height - topPad - bottomPad);

    double minP = points.first.price;
    double maxP = points.first.price;
    for (final p in points) {
      if (p.price < minP) minP = p.price;
      if (p.price > maxP) maxP = p.price;
    }
    if (pmc > 0) {
      if (pmc < minP) minP = pmc;
      if (pmc > maxP) maxP = pmc;
    }
    final range = (maxP - minP).abs();
    final pad = range > 0.01 ? range * 0.15 : math.max(1.0, maxP * 0.1);
    minP = math.max(0.0, minP - pad);
    maxP = maxP + pad;

    final stepX =
        points.length > 1 ? size.width / (points.length - 1) : size.width;

    double getY(double price) {
      final norm = ((price - minP) / (maxP - minP)).clamp(0.0, 1.0);
      final animated = 0.5 + (norm - 0.5) * (0.3 + 0.7 * morphProgress);
      return size.height - bottomPad - animated * usableHeight;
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

    // 2. Horizontal Dashed PMC Line
    if (pmc > 0) {
      final pmcY = getY(pmc);
      final pmcPaint = Paint()
        ..color = const Color(0xFF818CF8).withValues(alpha: 0.55)
        ..strokeWidth = 1.2;
      double sx = 0.0;
      while (sx < size.width) {
        canvas.drawLine(
          Offset(sx, pmcY),
          Offset(math.min(sx + 5.0, size.width), pmcY),
          pmcPaint,
        );
        sx += 9.0;
      }
    }

    // 3. Price Curve
    final linePath = Path();
    final areaPath = Path();
    final offsets = <Offset>[];

    for (int i = 0; i < points.length; i++) {
      final x = i * stepX;
      final y = getY(points[i].price);
      offsets.add(Offset(x, y));

      if (i == 0) {
        linePath.moveTo(x, y);
        areaPath.moveTo(x, size.height - bottomPad);
        areaPath.lineTo(x, y);
      } else {
        final prev = offsets[i - 1];
        final midX = (prev.dx + x) / 2;
        linePath.cubicTo(midX, prev.dy, midX, y, x, y);
        areaPath.cubicTo(midX, prev.dy, midX, y, x, y);
      }
    }
    areaPath.lineTo(offsets.last.dx, size.height - bottomPad);
    areaPath.close();

    final lastAbovePmc = pmc <= 0 || points.last.price >= pmc;
    final curveColor =
        lastAbovePmc ? const Color(0xFF10B981) : const Color(0xFFEF4444);

    final grad = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [
        curveColor.withValues(alpha: 0.26),
        curveColor.withValues(alpha: 0.0),
      ],
    );
    canvas.drawPath(
      areaPath,
      Paint()
        ..shader = grad.createShader(
            Rect.fromLTRB(0, topPad, size.width, size.height - bottomPad))
        ..style = PaintingStyle.fill,
    );

    canvas.drawPath(
      linePath,
      Paint()
        ..color = curveColor
        ..strokeWidth = 2.4
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round,
    );

    // 4. Trade Markers (Buy / Sell) sulla curva
    for (int i = 0; i < points.length; i++) {
      final snap = points[i];
      if (!snap.isPurchase && !snap.isSale) continue;
      final pt = offsets[i];
      final markerColor =
          snap.isPurchase ? const Color(0xFF10B981) : const Color(0xFFEF4444);
      canvas.drawCircle(
          pt, 5.5, Paint()..color = const Color(0xFF09090B));
      canvas.drawCircle(pt, 4.0, Paint()..color = markerColor);
    }

    // 5. Selected Crosshair
    if (selectedIndex != null && selectedIndex! < offsets.length) {
      final sel = offsets[selectedIndex!];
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
          ..color = curveColor.withValues(alpha: 0.45)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9),
      );
      canvas.drawCircle(sel, 4.5, Paint()..color = curveColor);
      canvas.drawCircle(sel, 2.0, Paint()..color = Colors.white);
    }
  }

  @override
  bool shouldRepaint(covariant _AssetPricePainter oldDelegate) {
    return oldDelegate.points != points ||
        oldDelegate.pmc != pmc ||
        oldDelegate.selectedIndex != selectedIndex ||
        oldDelegate.rangeStartIndex != rangeStartIndex ||
        oldDelegate.rangeEndIndex != rangeEndIndex ||
        oldDelegate.morphProgress != morphProgress;
  }
}
