import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/presentation/widgets/entity_action_dialogs.dart';

/// "Preferiti" section displayed above "Semi Recenti" in LifeOS Center.
class FavoritesSection extends StatelessWidget {
  final List<LifeEntity> favorites;
  final void Function(LifeEntity entity)? onToggleFavorite;
  final void Function(LifeEntity entity)? onArchive;
  final void Function(LifeEntity entity)? onDelete;
  final VoidCallback? onEntityReturned;

  const FavoritesSection({
    super.key,
    required this.favorites,
    this.onToggleFavorite,
    this.onArchive,
    this.onDelete,
    this.onEntityReturned,
  });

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
              final roleColor = _roleColor(entity.semanticRole);

              return InkWell(
                onTap: () async {
                  await context.push('/life_os/entity/${entity.id}', extra: entity);
                  onEntityReturned?.call();
                },
                borderRadius: BorderRadius.circular(14),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                  decoration: BoxDecoration(
                    color: const Color(0xFF18181B),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFF59E0B).withOpacity(0.24)),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: roleColor.withOpacity(0.14),
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: Icon(_roleIcon(entity.semanticRole), color: roleColor, size: 15),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              entity.title,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _roleLabel(entity.semanticRole),
                              style: TextStyle(
                                color: roleColor.withOpacity(0.85),
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (onToggleFavorite != null)
                        IconButton(
                          tooltip: 'Rimuovi dai preferiti',
                          icon: const Icon(Icons.star_rounded, color: Color(0xFFF59E0B), size: 19),
                          padding: const EdgeInsets.all(4),
                          constraints: const BoxConstraints(),
                          onPressed: () {
                            HapticFeedback.selectionClick();
                            onToggleFavorite!(entity);
                          },
                        ),
                      if (onArchive != null || onDelete != null)
                        PopupMenuButton<String>(
                          icon: const Icon(Icons.more_vert_rounded, color: Colors.white38, size: 18),
                          padding: EdgeInsets.zero,
                          color: const Color(0xFF222228),
                          onSelected: (val) async {
                            if (val == 'archive' && onArchive != null) {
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
                            if (onArchive != null)
                              const PopupMenuItem(
                                value: 'archive',
                                child: Text('Archivia', style: TextStyle(color: Colors.white70, fontSize: 13)),
                              ),
                            if (onDelete != null)
                              const PopupMenuItem(
                                value: 'delete',
                                child: Text('Elimina', style: TextStyle(color: Colors.redAccent, fontSize: 13)),
                              ),
                          ],
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
      ],
    );
  }
}
