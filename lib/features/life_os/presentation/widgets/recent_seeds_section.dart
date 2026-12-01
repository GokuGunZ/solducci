import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/presentation/controllers/life_os_center_state.dart';
import 'package:solducci/features/life_os/presentation/widgets/life_entity_tile.dart';

class RecentSeedsSection extends StatelessWidget {
  final List<LifeEntity> seeds;
  final List<RecentSeedGroup>? seedGroups;
  final VoidCallback? onRefresh;
  final NodeDropCallback? onDropNode;
  final void Function(LifeEntity entity)? onToggleFavorite;
  final void Function(LifeEntity entity)? onArchive;
  final void Function(LifeEntity entity)? onDelete;
  final VoidCallback? onEntityReturned;

  const RecentSeedsSection({
    super.key,
    required this.seeds,
    this.seedGroups,
    this.onRefresh,
    this.onDropNode,
    this.onToggleFavorite,
    this.onArchive,
    this.onDelete,
    this.onEntityReturned,
  });

  List<RecentSeedGroup> get _effectiveGroups {
    if (seedGroups != null) return seedGroups!;
    return seeds
        .map((s) => RecentSeedGroup(root: s, sortActivityAt: s.createdAt))
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final groups = _effectiveGroups;
    final visibleCount = groups.length > 5 ? 5 : groups.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.eco_rounded, color: Color(0xFF10B981), size: 18),
            const SizedBox(width: 8),
            const Text(
              'Semi Recenti',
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
                '${seeds.length}',
                style: const TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.bold),
              ),
            ),
            const Spacer(),
            if (seeds.isNotEmpty)
              TextButton(
                onPressed: () async {
                  await context.push('/life_os/explore?role=seed');
                  onEntityReturned?.call();
                },
                style: TextButton.styleFrom(
                  foregroundColor: const Color(0xFF10B981),
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: Text(
                  'Vedi tutti (${seeds.length})',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                ),
              ),
            if (onRefresh != null)
              IconButton(
                icon: const Icon(Icons.refresh_rounded, color: Colors.white38, size: 18),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                onPressed: onRefresh,
              ),
          ],
        ),
        const SizedBox(height: 10),
        if (groups.isEmpty)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFF18181B),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.white.withOpacity(0.06)),
            ),
            child: const Row(
              children: [
                Icon(Icons.inbox_outlined, color: Colors.white30, size: 28),
                SizedBox(width: 14),
                Expanded(
                  child: Text(
                    'Nessun seme in attesa.\nUsa la barra di cattura per appuntare idee grezze senza dover decidere subito cosa siano.',
                    style: TextStyle(color: Colors.white54, fontSize: 13, height: 1.4),
                  ),
                ),
              ],
            ),
          )
        else
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: visibleCount,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final group = groups[index];
              return LifeEntityTile(
                entity: group.root,
                children: group.children,
                activityDate: group.sortActivityAt,
                isParentPromoted: group.isParentPromoted,
                grandchildCounts: group.grandchildCounts,
                enableDragAndDrop: onDropNode != null,
                onDropNode: onDropNode,
                onToggleFavorite: onToggleFavorite,
                onArchive: onArchive,
                onDelete: onDelete,
                onEntityReturned: onEntityReturned,
              );
            },
          ),
        if (groups.length > 5 || seeds.length > 5) ...[
          const SizedBox(height: 8),
          Center(
            child: TextButton.icon(
              onPressed: () async {
                await context.push('/life_os/explore?role=seed');
                onEntityReturned?.call();
              },
              icon: const Icon(Icons.arrow_forward_rounded, color: Color(0xFF10B981), size: 14),
              label: Text(
                'Esplora tutti i ${seeds.length} semi',
                style: const TextStyle(color: Color(0xFF10B981), fontSize: 12.5, fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ],
      ],
    );
  }
}
