import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:solducci/features/space/models/space_connection.dart';

/// Custom-painted circular ring (corona circolare) of colored dots,
/// one for each Space in [SolducciSpaceType.values].
class SpaceRingIcon extends StatelessWidget {
  final double size;

  const SpaceRingIcon({super.key, this.size = 24});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _SpaceRingPainter(
          colors: SolducciSpaceType.values.map((s) => s.color).toList(),
        ),
      ),
    );
  }
}

class _SpaceRingPainter extends CustomPainter {
  final List<Color> colors;

  const _SpaceRingPainter({required this.colors});

  @override
  void paint(Canvas canvas, Size size) {
    if (colors.isEmpty) return;
    final center = Offset(size.width / 2, size.height / 2);
    final ringRadius = size.shortestSide * 0.34;
    final dotRadius = size.shortestSide * 0.13;

    // Subtle connecting ring halo
    final ringPaint = Paint()
      ..color = Colors.white.withOpacity(0.14)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;
    canvas.drawCircle(center, ringRadius, ringPaint);

    final step = (2 * math.pi) / colors.length;
    for (int i = 0; i < colors.length; i++) {
      final angle = -math.pi / 2 + i * step;
      final offset = Offset(
        center.dx + ringRadius * math.cos(angle),
        center.dy + ringRadius * math.sin(angle),
      );
      final dotPaint = Paint()..color = colors[i];
      canvas.drawCircle(offset, dotRadius, dotPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _SpaceRingPainter oldDelegate) => false;
}

/// Interactive AppBar button displaying [SpaceRingIcon].
class SpaceRingIconButton extends StatelessWidget {
  final VoidCallback onPressed;
  final String tooltip;
  final Key? buttonKey;

  const SpaceRingIconButton({
    super.key,
    required this.onPressed,
    this.tooltip = 'Connessioni tra Spazi',
    this.buttonKey,
  });

  @override
  Widget build(BuildContext context) {
    return IconButton(
      key: buttonKey,
      tooltip: tooltip,
      icon: const SpaceRingIcon(size: 24),
      onPressed: () {
        HapticFeedback.lightImpact();
        onPressed();
      },
    );
  }
}
