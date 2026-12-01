import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:solducci/models/asset_class.dart';

class AllocationDriftDualRing extends StatefulWidget {
  final Map<AssetClass, double> allocationMap;
  final Map<AssetClass, double> targetAllocation;
  final double totalValue;
  final VoidCallback onEditTargets;

  const AllocationDriftDualRing({
    super.key,
    required this.allocationMap,
    required this.targetAllocation,
    required this.totalValue,
    required this.onEditTargets,
  });

  @override
  State<AllocationDriftDualRing> createState() =>
      _AllocationDriftDualRingState();
}

class _AllocationDriftDualRingState extends State<AllocationDriftDualRing> {
  AssetClass? _selectedClass;

  @override
  Widget build(BuildContext context) {
    if (widget.allocationMap.isEmpty || widget.totalValue <= 0) {
      return const SizedBox.shrink();
    }

    final entries = widget.allocationMap.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    final activeClass = _selectedClass != null &&
            widget.allocationMap.containsKey(_selectedClass)
        ? _selectedClass!
        : entries.first.key;

    final activeVal = widget.allocationMap[activeClass] ?? 0.0;
    final activePct = (activeVal / widget.totalValue) * 100;
    final targetPct = widget.targetAllocation[activeClass] ?? 0.0;
    final hasTargets =
        widget.targetAllocation.values.any((v) => v > 0);
    final drift = activePct - targetPct;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF18181B),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'ASSET ALLOCATION & TARGET DRIFT',
                style: TextStyle(
                  color: Colors.white38,
                  fontSize: 11,
                  letterSpacing: 1.2,
                  fontWeight: FontWeight.bold,
                ),
              ),
              InkWell(
                onTap: widget.onEditTargets,
                borderRadius: BorderRadius.circular(8),
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  child: Row(
                    children: [
                      Icon(Icons.tune_rounded,
                          size: 13, color: Color(0xFF818CF8)),
                      SizedBox(width: 4),
                      Text(
                        'Obiettivi Target',
                        style: TextStyle(
                          color: Color(0xFF818CF8),
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          Row(
            children: [
              // Doppio Anello Concentrico
              SizedBox(
                width: 126,
                height: 126,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    CustomPaint(
                      size: const Size(126, 126),
                      painter: _DualRingPainter(
                        allocationMap: widget.allocationMap,
                        targetAllocation: widget.targetAllocation,
                        totalValue: widget.totalValue,
                        selectedClass: activeClass,
                        hasTargets: hasTargets,
                      ),
                    ),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(activeClass.icon,
                            size: 16, color: activeClass.color),
                        const SizedBox(height: 2),
                        Text(
                          '${activePct.toStringAsFixed(0)}%',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        if (hasTargets && targetPct > 0)
                          Text(
                            '${drift >= 0 ? '+' : ''}${drift.toStringAsFixed(0)}% tgt',
                            style: TextStyle(
                              color: drift.abs() <= 3
                                  ? const Color(0xFF10B981)
                                  : const Color(0xFFF59E0B),
                              fontSize: 9.5,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 16),

              // Legenda interattiva
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: entries.map((entry) {
                    final isSel = entry.key == activeClass;
                    final pct = (entry.value / widget.totalValue) * 100;
                    final tgt = widget.targetAllocation[entry.key];
                    final tgtStr = (tgt != null && tgt > 0)
                        ? ' / ${tgt.toStringAsFixed(0)}%'
                        : '';

                    return GestureDetector(
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setState(() => _selectedClass = entry.key);
                      },
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 6),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 5),
                        decoration: BoxDecoration(
                          color: isSel
                              ? entry.key.color.withValues(alpha: 0.16)
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: isSel
                                ? entry.key.color.withValues(alpha: 0.45)
                                : Colors.transparent,
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                color: entry.key.color,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                entry.key.label,
                                style: TextStyle(
                                  color: isSel ? Colors.white : Colors.white70,
                                  fontSize: 11.5,
                                  fontWeight: isSel
                                      ? FontWeight.bold
                                      : FontWeight.w500,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            Text(
                              '${pct.toStringAsFixed(0)}%$tgtStr',
                              style: TextStyle(
                                color: isSel ? Colors.white : Colors.white54,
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
        ],
      ),
    );
  }
}

class _DualRingPainter extends CustomPainter {
  final Map<AssetClass, double> allocationMap;
  final Map<AssetClass, double> targetAllocation;
  final double totalValue;
  final AssetClass selectedClass;
  final bool hasTargets;

  _DualRingPainter({
    required this.allocationMap,
    required this.targetAllocation,
    required this.totalValue,
    required this.selectedClass,
    required this.hasTargets,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final outerRadius = (size.width / 2) - 8;
    final innerRadius = outerRadius - 14;

    // 1. Anello Esterno (Allocazione Reale)
    double startAngle = -math.pi / 2;
    const double gap = 0.04;
    for (final entry in allocationMap.entries) {
      final fraction = entry.value / totalValue;
      final sweep = (fraction * 2 * math.pi) - gap;
      if (sweep <= 0) continue;

      final isSel = entry.key == selectedClass;
      final paint = Paint()
        ..color = entry.key.color
        ..style = PaintingStyle.stroke
        ..strokeWidth = isSel ? 12.0 : 9.0
        ..strokeCap = StrokeCap.round;

      canvas.drawArc(
        Rect.fromCircle(center: center, radius: outerRadius),
        startAngle,
        sweep,
        false,
        paint,
      );
      startAngle += fraction * 2 * math.pi;
    }

    // 2. Anello Interno (Target Impostato)
    if (hasTargets) {
      final totalTarget =
          targetAllocation.values.fold(0.0, (s, v) => s + v);
      if (totalTarget > 0) {
        double tgtAngle = -math.pi / 2;
        for (final entry in targetAllocation.entries) {
          if (entry.value <= 0) continue;
          final fraction = entry.value / totalTarget;
          final sweep = (fraction * 2 * math.pi) - gap;
          if (sweep <= 0) continue;

          final paint = Paint()
            ..color = entry.key.color.withValues(alpha: 0.45)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 4.5
            ..strokeCap = StrokeCap.round;

          canvas.drawArc(
            Rect.fromCircle(center: center, radius: innerRadius),
            tgtAngle,
            sweep,
            false,
            paint,
          );
          tgtAngle += fraction * 2 * math.pi;
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DualRingPainter oldDelegate) {
    return oldDelegate.allocationMap != allocationMap ||
        oldDelegate.targetAllocation != targetAllocation ||
        oldDelegate.selectedClass != selectedClass;
  }
}
