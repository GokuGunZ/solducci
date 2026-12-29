import 'package:flutter/material.dart';

enum CaptureChipState {
  /// Nothing there yet.
  empty,

  /// The usual value, not chosen this time.
  preset,

  /// Read in the text or chosen by hand.
  filled,

  /// Needed before sending.
  needed,
}

/// One more piece of information about what is being captured, above the text.
class CaptureChip extends StatelessWidget {
  final IconData icon;
  final String label;

  /// For the screen reader, which cannot see [state].
  final String description;
  final CaptureChipState state;
  final Color color;
  final VoidCallback? onTap;
  final VoidCallback? onRemove;
  final String? removeTooltip;

  const CaptureChip({
    super.key,
    required this.icon,
    required this.label,
    required this.description,
    required this.state,
    required this.color,
    this.onTap,
    this.onRemove,
    this.removeTooltip,
  });

  @override
  Widget build(BuildContext context) {
    final needed = state == CaptureChipState.needed;
    final accent = needed ? const Color(0xFFF59E0B) : color;
    final faint = state == CaptureChipState.empty;
    return CustomPaint(
      foregroundPainter: _Outline(
        color: faint ? Colors.white30 : accent.withOpacity(0.7),
        dashed: faint || needed,
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Color.alphaBlend(
            accent.withOpacity(state == CaptureChipState.filled || needed ? 0.25 : 0),
            const Color(0xFF18181B),
          ),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              button: onTap != null,
              label: description,
              excludeSemantics: true,
              onTap: onTap,
              child: InkWell(
                onTap: onTap,
                borderRadius: BorderRadius.circular(20),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 40),
                  child: Padding(
                    padding: EdgeInsets.only(left: 12, right: onRemove == null ? 12 : 4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(icon, size: 15, color: faint ? Colors.white54 : accent),
                        const SizedBox(width: 6),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 200),
                          child: Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: faint ? Colors.white60 : Colors.white,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (onRemove != null)
              IconButton(
                onPressed: onRemove,
                tooltip: removeTooltip,
                icon: const Icon(Icons.close_rounded, size: 16, color: Colors.white70),
                constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                padding: EdgeInsets.zero,
              ),
          ],
        ),
      ),
    );
  }
}

class _Outline extends CustomPainter {
  final Color color;
  final bool dashed;
  const _Outline({required this.color, required this.dashed});

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..addRRect(RRect.fromRectAndRadius(
        (Offset.zero & size).deflate(0.5),
        const Radius.circular(20),
      ));
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..color = color;
    if (!dashed) return canvas.drawPath(path, paint);
    for (final metric in path.computeMetrics()) {
      for (var at = 0.0; at < metric.length; at += 7) {
        canvas.drawPath(metric.extractPath(at, at + 4), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_Outline old) => old.color != color || old.dashed != dashed;
}
