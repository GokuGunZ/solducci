import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:solducci/features/life_os/domain/services/meta_entities.dart';
import 'package:solducci/features/life_os/presentation/widgets/life_os_symbol.dart';

/// Each MetaEntità looks like the symbol it is written with.
class MetaEntityStyle {
  static LifeOsSymbol symbol(MetaEntityKind kind) => LifeOsSymbol.of(kind.symbol);

  static Color color(MetaEntityKind kind) => symbol(kind).color;

  /// Singular, for "Aggiungi domanda".
  static String singular(MetaEntityKind kind) => switch (kind) {
        MetaEntityKind.questions => 'domanda',
        MetaEntityKind.decisions => 'decisione',
        MetaEntityKind.tasks => 'task',
        MetaEntityKind.sources => 'fonte',
      };
}

/// Quick access to the MetaEntità of an entity, with counters:
/// `? 3 aperte · = 5 decisioni · [ ] 2 task · 4 fonti`, plus a `+` to add
/// the first item of any of them.
class MetaEntityAccessRow extends StatelessWidget {
  final MetaEntitySummary summary;
  final void Function(MetaEntityKind kind) onOpen;
  final void Function(MetaEntityKind kind) onAdd;

  /// Kinds offered by `+` (tasks only where the task module is available).
  final List<MetaEntityKind> addable;

  const MetaEntityAccessRow({
    super.key,
    required this.summary,
    required this.onOpen,
    required this.onAdd,
    this.addable = MetaEntityKind.values,
  });

  @override
  Widget build(BuildContext context) {
    final visible = summary.visible;
    return Padding(
      key: const Key('meta_entity_access_row'),
      padding: const EdgeInsets.only(bottom: 12),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final kind in visible)
            SymbolChip(
              key: Key('meta_chip_${kind.name}'),
              symbol: MetaEntityStyle.symbol(kind),
              text: '  ${summary.chipLabel(kind)}',
              fontSize: 12.5,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              onTap: () {
                HapticFeedback.selectionClick();
                onOpen(kind);
              },
            ),
          PopupMenuButton<MetaEntityKind>(
            key: const Key('meta_add_menu'),
            tooltip: 'Aggiungi domanda, decisione, task o fonte',
            color: const Color(0xFF1E1E24),
            onSelected: onAdd,
            itemBuilder: (_) => [
              for (final kind in addable)
                PopupMenuItem(
                  value: kind,
                  child: Row(
                    children: [
                      SymbolBadge(MetaEntityStyle.symbol(kind)),
                      const SizedBox(width: 8),
                      Text(
                        'Aggiungi ${MetaEntityStyle.singular(kind)}',
                        style: const TextStyle(color: Colors.white),
                      ),
                    ],
                  ),
                ),
            ],
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.add_rounded, size: 14, color: Colors.white54),
                  if (visible.isEmpty) ...[
                    const SizedBox(width: 4),
                    const Text(
                      'Domanda, decisione, task, fonte',
                      style: TextStyle(color: Colors.white54, fontSize: 12),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
