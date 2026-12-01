import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/presentation/controllers/life_os_center_state.dart';
import 'package:solducci/features/life_os/presentation/widgets/entity_action_dialogs.dart';

class RecentSeedsSection extends StatelessWidget {
  final List<LifeEntity> seeds;
  final List<RecentSeedGroup>? seedGroups;
  final VoidCallback? onRefresh;
  final void Function(LifeEntity entity)? onToggleFavorite;
  final void Function(LifeEntity entity)? onArchive;
  final void Function(LifeEntity entity)? onDelete;
  final VoidCallback? onEntityReturned;

  const RecentSeedsSection({
    super.key,
    required this.seeds,
    this.seedGroups,
    this.onRefresh,
    this.onToggleFavorite,
    this.onArchive,
    this.onDelete,
    this.onEntityReturned,
  });

  String _formatRelativeDate(DateTime date) {
    final now = DateTime.now();
    final difference = now.difference(date);

    if (difference.inMinutes < 60) {
      return 'Poco fa';
    } else if (difference.inHours < 24 && date.day == now.day) {
      return 'Oggi';
    } else if (difference.inDays < 2) {
      return 'Ieri';
    } else {
      return '${difference.inDays} giorni fa';
    }
  }

  Color _roleColor(SemanticRole role) {
    switch (role) {
      case SemanticRole.project:
        return const Color(0xFF6366F1);
      case SemanticRole.practice:
        return const Color(0xFF10B981);
      case SemanticRole.concept:
        return const Color(0xFF3B82F6);
      case SemanticRole.idea:
        return const Color(0xFFF59E0B);
      case SemanticRole.entity:
        return const Color(0xFFEC4899);
      case SemanticRole.seed:
        return const Color(0xFF10B981);
    }
  }

  IconData _roleIcon(SemanticRole role) {
    switch (role) {
      case SemanticRole.project:
        return Icons.rocket_launch_rounded;
      case SemanticRole.practice:
        return Icons.repeat_rounded;
      case SemanticRole.concept:
        return Icons.menu_book_rounded;
      case SemanticRole.idea:
        return Icons.lightbulb_outline_rounded;
      case SemanticRole.entity:
        return Icons.category_rounded;
      case SemanticRole.seed:
        return Icons.eco_rounded;
    }
  }

  String _roleLabel(SemanticRole role) {
    switch (role) {
      case SemanticRole.project:
        return 'Progetto';
      case SemanticRole.practice:
        return 'Pratica';
      case SemanticRole.concept:
        return 'Conoscenza';
      case SemanticRole.idea:
        return 'Idea';
      case SemanticRole.entity:
        return 'Entità';
      case SemanticRole.seed:
        return 'Seme';
    }
  }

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
              return _buildSeedGroupTile(context, groups[index]);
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

  Widget _buildSeedGroupTile(BuildContext context, RecentSeedGroup group) {
    final root = group.root;
    final hasChildren = group.children.isNotEmpty;
    final roleColor = _roleColor(root.semanticRole);

    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF18181B),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: group.isParentPromoted
              ? roleColor.withOpacity(0.28)
              : hasChildren
                  ? const Color(0xFF10B981).withOpacity(0.22)
                  : Colors.white.withOpacity(0.06),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Root / Parent Entry Row
          InkWell(
            onTap: () async {
              await context.push('/life_os/entity/${root.id}', extra: root);
              onEntityReturned?.call();
            },
            borderRadius: BorderRadius.vertical(
              top: const Radius.circular(14),
              bottom: Radius.circular(hasChildren ? 0 : 14),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  if (root.isSeed)
                    Container(
                      width: 8,
                      height: 8,
                      decoration: const BoxDecoration(
                        color: Color(0xFF10B981),
                        shape: BoxShape.circle,
                      ),
                    )
                  else
                    Container(
                      padding: const EdgeInsets.all(5),
                      decoration: BoxDecoration(
                        color: roleColor.withOpacity(0.16),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Icon(_roleIcon(root.semanticRole), color: roleColor, size: 13),
                    ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            if (!root.isSeed) ...[
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                margin: const EdgeInsets.only(right: 6),
                                decoration: BoxDecoration(
                                  color: roleColor.withOpacity(0.14),
                                  borderRadius: BorderRadius.circular(5),
                                ),
                                child: Text(
                                  _roleLabel(root.semanticRole),
                                  style: TextStyle(
                                    color: roleColor,
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ],
                            Expanded(
                              child: Text(
                                root.title,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                ),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                        if (root.description != null && root.description!.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            root.description!,
                            style: const TextStyle(color: Colors.white38, fontSize: 12),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    _formatRelativeDate(group.sortActivityAt),
                    style: const TextStyle(color: Colors.white38, fontSize: 11),
                  ),
                  if (onToggleFavorite != null || onArchive != null || onDelete != null)
                    _buildQuickActionsMenu(context, root)
                  else ...[
                    const SizedBox(width: 4),
                    const Icon(Icons.chevron_right_rounded, color: Colors.white24, size: 18),
                  ],
                ],
              ),
            ),
          ),

          // Nested 1-Level Children Container (if present)
          if (hasChildren)
            Container(
              padding: const EdgeInsets.fromLTRB(16, 4, 12, 10),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.02),
                borderRadius: const BorderRadius.vertical(bottom: Radius.circular(14)),
                border: Border(
                  top: BorderSide(color: Colors.white.withOpacity(0.05)),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (group.isParentPromoted)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6, left: 2),
                      child: Row(
                        children: [
                          Icon(
                            Icons.subdirectory_arrow_right_rounded,
                            size: 12,
                            color: const Color(0xFF10B981).withOpacity(0.85),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            group.children.length == 1
                                ? 'Nuovo nodo collegato'
                                : '${group.children.length} nuovi nodi collegati',
                            style: TextStyle(
                              color: const Color(0xFF10B981).withOpacity(0.85),
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ...group.children.asMap().entries.map((entry) {
                    final idx = entry.key;
                    final child = entry.value;
                    final isLast = idx == group.children.length - 1;
                    final nestedCount = group.grandchildCounts[child.id] ?? 0;
                    return _buildNestedChildRow(
                      context,
                      child: child,
                      isLast: isLast,
                      isHighlighted: group.isParentPromoted,
                      nestedCount: nestedCount,
                    );
                  }),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildNestedChildRow(
    BuildContext context, {
    required LifeEntity child,
    required bool isLast,
    required bool isHighlighted,
    required int nestedCount,
  }) {
    return Padding(
      padding: EdgeInsets.only(bottom: isLast ? 0 : 6),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Tree Connector Line
            SizedBox(
              width: 14,
              child: Column(
                children: [
                  Expanded(
                    child: Container(
                      width: 1.5,
                      color: const Color(0xFF10B981).withOpacity(isHighlighted ? 0.45 : 0.25),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            // Child Card Row
            Expanded(
              child: InkWell(
                onTap: () async {
                  await context.push('/life_os/entity/${child.id}', extra: child);
                  onEntityReturned?.call();
                },
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: isHighlighted
                        ? const Color(0xFF10B981).withOpacity(0.08)
                        : const Color(0xFF121216),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: isHighlighted
                          ? const Color(0xFF10B981).withOpacity(0.28)
                          : Colors.white.withOpacity(0.05),
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: isHighlighted
                              ? const Color(0xFF10B981)
                              : const Color(0xFF8B5CF6),
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          child.title,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (nestedCount > 0) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.08),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            '+$nestedCount',
                            style: const TextStyle(
                              color: Colors.white60,
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(width: 4),
                      const Icon(Icons.chevron_right_rounded, color: Colors.white24, size: 15),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildQuickActionsMenu(BuildContext context, LifeEntity entity) {
    return PopupMenuButton<String>(
      icon: const Icon(Icons.more_vert_rounded, color: Colors.white38, size: 18),
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
      color: const Color(0xFF222228),
      onSelected: (val) async {
        if (val == 'favorite' && onToggleFavorite != null) {
          HapticFeedback.selectionClick();
          onToggleFavorite!(entity);
        } else if (val == 'archive' && onArchive != null) {
          onArchive!(entity);
        } else if (val == 'delete' && onDelete != null) {
          final confirmed = await showDeleteEntityConfirmDialog(
            context,
            entityTitle: entity.title,
          );
          if (confirmed) onDelete!(entity);
        }
      },
      itemBuilder: (_) => [
        if (onToggleFavorite != null)
          PopupMenuItem(
            value: 'favorite',
            child: Row(
              children: [
                Icon(
                  entity.isFavorite ? Icons.star_rounded : Icons.star_outline_rounded,
                  size: 16,
                  color: const Color(0xFFF59E0B),
                ),
                const SizedBox(width: 8),
                Text(
                  entity.isFavorite ? 'Rimuovi dai preferiti' : 'Aggiungi ai preferiti',
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                ),
              ],
            ),
          ),
        if (onArchive != null)
          const PopupMenuItem(
            value: 'archive',
            child: Row(
              children: [
                Icon(Icons.archive_outlined, size: 16, color: Colors.amberAccent),
                SizedBox(width: 8),
                Text('Archivia', style: TextStyle(color: Colors.white70, fontSize: 13)),
              ],
            ),
          ),
        if (onDelete != null)
          const PopupMenuItem(
            value: 'delete',
            child: Row(
              children: [
                Icon(Icons.delete_forever_rounded, size: 16, color: Colors.redAccent),
                SizedBox(width: 8),
                Text('Elimina', style: TextStyle(color: Colors.redAccent, fontSize: 13)),
              ],
            ),
          ),
      ],
    );
  }
}
