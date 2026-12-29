import 'package:flutter/material.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/capture_kind.dart';

/// Everything the bar can create, always in the same order so that the hand
/// learns where each one is.
class CaptureKindGrid extends StatelessWidget {
  final CaptureKind selected;
  final ValueChanged<CaptureKind> onSelected;

  const CaptureKindGrid({super.key, required this.selected, required this.onSelected});

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final kind in CaptureKind.values)
          Semantics(
            button: true,
            selected: kind == selected,
            label: 'Cattura: ${kind.label}',
            excludeSemantics: true,
            onTap: () => onSelected(kind),
            child: InkWell(
              key: ValueKey('capture_kind_${kind.name}'),
              onTap: () => onSelected(kind),
              borderRadius: BorderRadius.circular(24),
              child: Container(
                constraints: const BoxConstraints(minHeight: 48),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  color: kind.color.withOpacity(kind == selected ? 0.35 : 0.1),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: kind.color.withOpacity(kind == selected ? 0.9 : 0.4)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(kind.icon, color: kind.color, size: 18),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        kind.label,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
