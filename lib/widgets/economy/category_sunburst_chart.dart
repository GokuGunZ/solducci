import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:solducci/models/expense.dart';
import 'package:solducci/models/expense_form.dart';
import 'package:solducci/utils/category_helpers.dart';
import 'package:solducci/views/economy/expense_detail_view.dart';

class _CategorySlice {
  final Tipologia type;
  final double total;
  final double percentage;
  final List<Expense> expenses;

  const _CategorySlice({
    required this.type,
    required this.total,
    required this.percentage,
    required this.expenses,
  });

  double get average => expenses.isNotEmpty ? total / expenses.length : 0.0;
}

class CategorySunburstChart extends StatefulWidget {
  final List<Expense> expenses;
  final DateTime? periodStart;
  final DateTime? periodEnd;
  final String? periodLabel;
  final VoidCallback? onClearPeriod;

  const CategorySunburstChart({
    super.key,
    required this.expenses,
    this.periodStart,
    this.periodEnd,
    this.periodLabel,
    this.onClearPeriod,
  });

  @override
  State<CategorySunburstChart> createState() => _CategorySunburstChartState();
}

class _CategorySunburstChartState extends State<CategorySunburstChart> {
  bool _allTime = true;
  Tipologia? _selectedType;

  List<_CategorySlice> _buildSlices() {
    final now = DateTime.now();
    final List<Expense> filtered;
    if (widget.periodStart != null && widget.periodEnd != null) {
      filtered = widget.expenses
          .where((e) =>
              !e.date.isBefore(widget.periodStart!) &&
              !e.date.isAfter(widget.periodEnd!))
          .toList();
    } else if (_allTime) {
      filtered = widget.expenses;
    } else {
      filtered = widget.expenses
          .where((e) => e.date.year == now.year && e.date.month == now.month)
          .toList();
    }

    if (filtered.isEmpty) return [];

    final totalAll = filtered.fold(0.0, (s, e) => s + e.amount);
    if (totalAll <= 0) return [];

    final grouped = <Tipologia, List<Expense>>{};
    for (final exp in filtered) {
      grouped.putIfAbsent(exp.type, () => []).add(exp);
    }

    final slices = grouped.entries.map((entry) {
      final sum = entry.value.fold(0.0, (s, e) => s + e.amount);
      final sortedExps = List<Expense>.from(entry.value)
        ..sort((a, b) => b.date.compareTo(a.date));
      return _CategorySlice(
        type: entry.key,
        total: sum,
        percentage: (sum / totalAll) * 100,
        expenses: sortedExps,
      );
    }).toList();

    slices.sort((a, b) => b.total.compareTo(a.total));
    return slices;
  }

  void _handleRingTap(
    TapDownDetails details,
    double size,
    List<_CategorySlice> slices,
  ) {
    if (slices.isEmpty) return;
    final center = Offset(size / 2, size / 2);
    final dx = details.localPosition.dx - center.dx;
    final dy = details.localPosition.dy - center.dy;
    final dist = math.sqrt(dx * dx + dy * dy);
    if (dist < size * 0.22 || dist > size * 0.5) return;

    // Angolo a partire da -pi/2 (ore 12) in senso orario [0, 2*pi)
    var angle = math.atan2(dy, dx) + math.pi / 2;
    if (angle < 0) angle += 2 * math.pi;

    double current = 0.0;
    for (final slice in slices) {
      final sweep = (slice.percentage / 100) * 2 * math.pi;
      if (angle >= current && angle <= current + sweep) {
        HapticFeedback.selectionClick();
        setState(() => _selectedType = slice.type);
        return;
      }
      current += sweep;
    }
  }

  @override
  Widget build(BuildContext context) {
    final slices = _buildSlices();
    final activeSlice = slices.isEmpty
        ? null
        : slices.firstWhere(
            (s) => s.type == _selectedType,
            orElse: () => slices.first,
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Header con toggle Questo Mese / Storico
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 16, 12),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Row(
                children: [
                  Icon(Icons.donut_large_rounded,
                      size: 18, color: Color(0xFF10B981)),
                  SizedBox(width: 8),
                  Text(
                    'Distribuzione Categorie',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
              if (widget.periodStart != null &&
                  widget.periodEnd != null &&
                  widget.periodLabel != null)
                GestureDetector(
                  onTap: widget.onClearPeriod,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: const Color(0xFF8B5CF6).withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: const Color(0xFF8B5CF6).withValues(alpha: 0.45),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          widget.periodLabel!,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10.5,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        if (widget.onClearPeriod != null) ...[
                          const SizedBox(width: 5),
                          const Icon(Icons.close_rounded,
                              size: 13, color: Colors.white70),
                        ],
                      ],
                    ),
                  ),
                )
              else
                Container(
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.white10),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _buildScopePill('Mese', !_allTime, () {
                        setState(() => _allTime = false);
                      }),
                      _buildScopePill('Storico', _allTime, () {
                        setState(() => _allTime = true);
                      }),
                    ],
                  ),
                ),
            ],
          ),
        ),

        if (slices.isEmpty)
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 16),
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: const Color(0xFF141418),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: Colors.white10),
            ),
            alignment: Alignment.center,
            child: const Text(
              'Nessuna spesa nel periodo selezionato.',
              style: TextStyle(color: Colors.white54, fontSize: 13),
            ),
          )
        else
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 16),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFF141418),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: Colors.white10),
            ),
            child: Column(
              children: [
                // Anello Interattivo + Legenda laterale
                Row(
                  children: [
                    GestureDetector(
                      onTapDown: (d) => _handleRingTap(d, 152, slices),
                      child: SizedBox(
                        width: 152,
                        height: 152,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            CustomPaint(
                              size: const Size(152, 152),
                              painter: _SunburstRingPainter(
                                slices: slices,
                                selectedType: activeSlice!.type,
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.all(22),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    CategoryHelpers.getIconForCategory(
                                        activeSlice.type.label),
                                    size: 18,
                                    color: CategoryHelpers.getColorForCategory(
                                        activeSlice.type.label),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    '${activeSlice.total.toStringAsFixed(0)} €',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 16,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                  Text(
                                    '${activeSlice.percentage.toStringAsFixed(1)}%',
                                    style: TextStyle(
                                      color:
                                          CategoryHelpers.getColorForCategory(
                                              activeSlice.type.label),
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: slices.map((slice) {
                          final isSel = slice.type == activeSlice.type;
                          final color = CategoryHelpers.getColorForCategory(
                              slice.type.label);
                          return GestureDetector(
                            onTap: () {
                              HapticFeedback.selectionClick();
                              setState(() => _selectedType = slice.type);
                            },
                            child: Container(
                              margin: const EdgeInsets.only(bottom: 5),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 5),
                              decoration: BoxDecoration(
                                color: isSel
                                    ? color.withValues(alpha: 0.16)
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: isSel
                                      ? color.withValues(alpha: 0.45)
                                      : Colors.transparent,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 8,
                                    height: 8,
                                    decoration: BoxDecoration(
                                      color: color,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 7),
                                  Expanded(
                                    child: Text(
                                      slice.type.label,
                                      style: TextStyle(
                                        color: isSel
                                            ? Colors.white
                                            : Colors.white70,
                                        fontSize: 11.5,
                                        fontWeight: isSel
                                            ? FontWeight.bold
                                            : FontWeight.w500,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  Text(
                                    '${slice.percentage.toStringAsFixed(0)}%',
                                    style: TextStyle(
                                      color:
                                          isSel ? Colors.white : Colors.white54,
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 14),
                const Divider(height: 1, color: Colors.white10),
                const SizedBox(height: 12),

                // Drill-down spese della categoria selezionata
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '${activeSlice.type.label.toUpperCase()} • ${activeSlice.expenses.length} SPESE',
                      style: const TextStyle(
                        color: Colors.white38,
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 1.0,
                      ),
                    ),
                    Text(
                      'Media: ${activeSlice.average.toStringAsFixed(2)} €',
                      style: const TextStyle(
                        color: Colors.white54,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ...activeSlice.expenses.take(4).map(
                      (exp) => InkWell(
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) =>
                                ExpenseDetailView(expenseId: exp.id),
                          ),
                        ),
                        borderRadius: BorderRadius.circular(10),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 5),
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
                              const SizedBox(width: 8),
                              Text(
                                DateFormat('dd MMM', 'it_IT').format(exp.date),
                                style: const TextStyle(
                                  color: Colors.white38,
                                  fontSize: 11,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Text(
                                '${exp.amount.toStringAsFixed(2)} €',
                                style: TextStyle(
                                  color: CategoryHelpers.getColorForCategory(
                                      activeSlice.type.label),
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
          ),
      ],
    );
  }

  Widget _buildScopePill(String label, bool selected, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFF10B981) : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? Colors.black : Colors.white60,
            fontSize: 10.5,
            fontWeight: selected ? FontWeight.bold : FontWeight.w500,
          ),
        ),
      ),
    );
  }
}

class _SunburstRingPainter extends CustomPainter {
  final List<_CategorySlice> slices;
  final Tipologia selectedType;

  _SunburstRingPainter({
    required this.slices,
    required this.selectedType,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (size.width / 2) - 12;

    double startAngle = -math.pi / 2;
    const double gap = 0.04;

    for (final slice in slices) {
      final fraction = slice.percentage / 100.0;
      final sweep = math.max(0.02, (fraction * 2 * math.pi) - gap);
      final isSel = slice.type == selectedType;
      final color = CategoryHelpers.getColorForCategory(slice.type.label);

      if (isSel) {
        canvas.drawArc(
          Rect.fromCircle(center: center, radius: radius),
          startAngle,
          sweep,
          false,
          Paint()
            ..color = color.withValues(alpha: 0.35)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 22.0
            ..strokeCap = StrokeCap.round
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
        );
      }

      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        startAngle,
        sweep,
        false,
        Paint()
          ..color = color.withValues(alpha: isSel ? 1.0 : 0.72)
          ..style = PaintingStyle.stroke
          ..strokeWidth = isSel ? 16.0 : 12.0
          ..strokeCap = StrokeCap.round,
      );

      startAngle += fraction * 2 * math.pi;
    }
  }

  @override
  bool shouldRepaint(covariant _SunburstRingPainter oldDelegate) {
    return oldDelegate.slices != slices ||
        oldDelegate.selectedType != selectedType;
  }
}
