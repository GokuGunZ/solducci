import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/presentation/widgets/life_entity_tile.dart';
import 'package:solducci/theme/app_theme.dart';

class ActiveEntitiesSection extends StatelessWidget {
  final List<LifeEntity> entities;
  final Map<String, List<LifeEntity>> directChildrenMap;
  final Map<String, int> grandchildCountsMap;
  final NodeDropCallback? onDropNode;
  final void Function(LifeEntity entity)? onToggleFavorite;
  final void Function(LifeEntity entity)? onArchive;
  final void Function(LifeEntity entity)? onDelete;
  final VoidCallback? onEntityReturned;

  const ActiveEntitiesSection({
    super.key,
    required this.entities,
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
    if (entities.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.layers_outlined, color: AppTheme.primary, size: 18),
            const SizedBox(width: 8),
            const Text(
              'Entità Attive',
              style: TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.bold,
                letterSpacing: -0.2,
              ),
            ),
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.white12,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '${entities.length}',
                style: const TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.bold),
              ),
            ),
            const Spacer(),
            TextButton(
              onPressed: () async {
                await context.push('/life_os/explore');
                onEntityReturned?.call();
              },
              style: TextButton.styleFrom(
                foregroundColor: AppTheme.primary,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text('Esplora tutto', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
            ),
          ],
        ),
        const SizedBox(height: 10),
        ListView.separated(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: entities.length,
          separatorBuilder: (_, __) => const SizedBox(height: 8),
          itemBuilder: (context, index) {
            final entity = entities[index];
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
