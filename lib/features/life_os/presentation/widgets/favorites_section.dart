import 'package:flutter/material.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/presentation/widgets/life_entity_tile.dart';

/// "Preferiti" section displayed above "Semi Recenti" in LifeOS Center.
/// Uses the unified [LifeEntityTile] showing 1st-level children and supporting drag & drop.
class FavoritesSection extends StatelessWidget {
  final List<LifeEntity> favorites;
  final Map<String, List<LifeEntity>> directChildrenMap;
  final Map<String, int> grandchildCountsMap;
  final NodeDropCallback? onDropNode;
  final void Function(LifeEntity entity)? onToggleFavorite;
  final void Function(LifeEntity entity)? onArchive;
  final void Function(LifeEntity entity)? onDelete;
  final VoidCallback? onEntityReturned;

  const FavoritesSection({
    super.key,
    required this.favorites,
    this.directChildrenMap = const {},
    this.grandchildCountsMap = const {},
    this.onDropNode,
    this.onToggleFavorite,
    this.onArchive,
    this.onDelete,
    this.onEntityReturned,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.star_rounded, color: Color(0xFFF59E0B), size: 18),
            const SizedBox(width: 8),
            const Text(
              'Preferiti',
              style: TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.bold,
                letterSpacing: -0.2,
              ),
            ),
            if (favorites.isNotEmpty) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFFF59E0B).withOpacity(0.18),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '${favorites.length}',
                  style: const TextStyle(
                    color: Color(0xFFF59E0B),
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 10),
        if (favorites.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: const Color(0xFF18181B),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.white.withOpacity(0.06)),
            ),
            child: const Row(
              children: [
                Icon(Icons.star_outline_rounded, color: Colors.white30, size: 20),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Nessun preferito. Tocca ★ su un seme o un\'entità per tenerla sempre in cima.',
                    style: TextStyle(color: Colors.white54, fontSize: 12.5, height: 1.35),
                  ),
                ),
              ],
            ),
          )
        else
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: favorites.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final entity = favorites[index];
              final children = directChildrenMap[entity.id] ?? const <LifeEntity>[];
              return LifeEntityTile(
                entity: entity,
                children: children,
                grandchildCounts: grandchildCountsMap,
                activityDate: entity.updatedAt,
                showModeBadge: true,
                enableDragAndDrop: onDropNode != null,
                onDropNode: onDropNode,
                onToggleFavorite: onToggleFavorite,
                onArchive: onArchive,
                onDelete: onDelete,
                onEntityReturned: onEntityReturned,
              );
            },
          ),
      ],
    );
  }
}
