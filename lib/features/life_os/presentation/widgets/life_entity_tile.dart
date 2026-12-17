import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/presentation/widgets/entity_action_dialogs.dart';
import 'package:solducci/features/life_os/presentation/widgets/entity_copy_modal.dart';
import 'package:solducci/features/life_os/presentation/widgets/life_os_role_style.dart';
import 'package:solducci/theme/app_theme.dart';

typedef NodeDropCallback = void Function(LifeEntity dragged, LifeEntity target);

/// Unified LifeOS Tile used across:
/// - Semi Recenti (with 1-level nested children)
/// - Entità Attive
/// - Esploratore LifeOS
/// - Preferiti (optionally)
///
/// Supports tactile Long-Press Drag & Drop on BOTH the root header and any nested child row:
/// - Long-pressing the root header drags the root node (and its subtree).
/// - Long-pressing a nested child drags that child node individually.
/// - Dropping onto a root header or onto a nested child inserts the dragged node inside that target.
class LifeEntityTile extends StatelessWidget {
  final LifeEntity entity;
  final List<LifeEntity> children;
  final DateTime? activityDate;
  final bool isParentPromoted;
  final Map<String, int> grandchildCounts;
  final bool showModeBadge;
  final bool showDescription;
  final bool showBlockCount;
  final bool enableDragAndDrop;
  final NodeDropCallback? onDropNode;
  final void Function(LifeEntity entity)? onToggleFavorite;
  final void Function(LifeEntity entity)? onArchive;
  final void Function(LifeEntity entity)? onDelete;
  final VoidCallback? onEntityReturned;

  const LifeEntityTile({
    super.key,
    required this.entity,
    this.children = const [],
    this.activityDate,
    this.isParentPromoted = false,
    this.grandchildCounts = const {},
    this.showModeBadge = false,
    this.showDescription = true,
    this.showBlockCount = false,
    this.enableDragAndDrop = false,
    this.onDropNode,
    this.onToggleFavorite,
    this.onArchive,
    this.onDelete,
    this.onEntityReturned,
  });

  @override
  Widget build(BuildContext context) {
    final hasChildren = children.isNotEmpty;
    final roleColor = LifeOsRoleStyle.roleColor(entity.semanticRole);
    final displayDate = activityDate ?? entity.createdAt;

    return DragTarget<LifeEntity>(
      onWillAcceptWithDetails: (details) =>
          enableDragAndDrop && onDropNode != null && details.data.id != entity.id,
      onAcceptWithDetails: (details) {
        HapticFeedback.mediumImpact();
        onDropNode?.call(details.data, entity);
      },
      builder: (context, candidateData, rejectedData) {
        final isDropHovering = candidateData.isNotEmpty;

        return AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          decoration: BoxDecoration(
            color: isDropHovering
                ? AppTheme.primary.withOpacity(0.14)
                : const Color(0xFF18181B),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isDropHovering
                  ? AppTheme.primary
                  : isParentPromoted
                      ? roleColor.withOpacity(0.28)
                      : hasChildren
                          ? const Color(0xFF10B981).withOpacity(0.22)
                          : Colors.white.withOpacity(0.06),
              width: isDropHovering ? 1.8 : 1.0,
            ),
            boxShadow: isDropHovering
                ? [
                    BoxShadow(
                      color: AppTheme.primary.withOpacity(0.32),
                      blurRadius: 14,
                      spreadRadius: 1,
                    ),
                  ]
                : null,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Drop cue banner when hovering over root
              if (isDropHovering)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppTheme.primary.withOpacity(0.22),
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.subdirectory_arrow_right_rounded,
                          size: 13, color: Colors.white),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Rilascia per inserire dentro "${entity.title}"',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

              // Root Header (draggable by itself so nested children remain independently draggable)
              _maybeDraggable(
                item: entity,
                child: _buildRootRow(
                  context,
                  roleColor: roleColor,
                  displayDate: displayDate,
                  hasChildren: hasChildren,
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
                      if (isParentPromoted)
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
                                children.length == 1
                                    ? 'Nuovo nodo collegato'
                                    : '${children.length} nuovi nodi collegati',
                                style: TextStyle(
                                  color: const Color(0xFF10B981).withOpacity(0.85),
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ...children.asMap().entries.map((entry) {
                        final idx = entry.key;
                        final child = entry.value;
                        final isLast = idx == children.length - 1;
                        final nestedCount = grandchildCounts[child.id] ?? 0;
                        return _buildNestedChildRow(
                          context,
                          child: child,
                          isLast: isLast,
                          isHighlighted: isParentPromoted,
                          nestedCount: nestedCount,
                        );
                      }),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _maybeDraggable({required LifeEntity item, required Widget child}) {
    if (!enableDragAndDrop) return child;
    return LongPressDraggable<LifeEntity>(
      data: item,
      delay: const Duration(milliseconds: 280),
      hapticFeedbackOnStart: true,
      feedback: Material(
        color: Colors.transparent,
        child: _FloatingDragCard(entity: item),
      ),
      childWhenDragging: Opacity(opacity: 0.35, child: child),
      child: child,
    );
  }

  Widget _buildRootRow(
    BuildContext context, {
    required Color roleColor,
    required DateTime displayDate,
    required bool hasChildren,
  }) {
    final modeColor = LifeOsRoleStyle.modeColor(entity.currentMode);

    return InkWell(
      onTap: () async {
        await context.push('/life_os/entity/${entity.id}', extra: entity);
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
            if (entity.isSeed)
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
                child: Icon(
                  LifeOsRoleStyle.roleIcon(entity.semanticRole),
                  color: roleColor,
                  size: 13,
                ),
              ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (!entity.isSeed)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                          margin: const EdgeInsets.only(right: 6),
                          decoration: BoxDecoration(
                            color: roleColor.withOpacity(0.14),
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Text(
                            LifeOsRoleStyle.roleLabel(entity.semanticRole),
                            style: TextStyle(
                              color: roleColor,
                              fontSize: 9.5,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      if (entity.isFavorite)
                        const Padding(
                          padding: EdgeInsets.only(right: 4),
                          child: Icon(Icons.star_rounded, color: Color(0xFFF59E0B), size: 13),
                        ),
                      Expanded(
                        child: Text(
                          entity.title,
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
                  if (showDescription &&
                      entity.description != null &&
                      entity.description!.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      entity.description!,
                      style: const TextStyle(color: Colors.white38, fontSize: 12),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                  if (showModeBadge && entity.currentMode != null) ...[
                    const SizedBox(height: 4),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                          decoration: BoxDecoration(
                            color: modeColor.withOpacity(0.12),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            LifeOsRoleStyle.modeLabel(entity.currentMode),
                            style: TextStyle(
                              color: modeColor,
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                  if (showBlockCount && entity.blocks.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        const Icon(Icons.bubble_chart_outlined, color: Color(0xFF8B5CF6), size: 12),
                        const SizedBox(width: 4),
                        Text(
                          '${entity.blocks.length} ${entity.blocks.length == 1 ? "pensiero nel flusso" : "pensieri nel flusso"}',
                          style: TextStyle(
                            color: const Color(0xFF8B5CF6).withOpacity(0.9),
                            fontSize: 10.5,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              LifeOsRoleStyle.formatRelativeDate(displayDate),
              style: const TextStyle(color: Colors.white38, fontSize: 11),
            ),
            if (onToggleFavorite != null || onArchive != null || onDelete != null)
              _buildQuickActionsMenu(context, entity)
            else ...[
              const SizedBox(width: 4),
              const Icon(Icons.chevron_right_rounded, color: Colors.white24, size: 18),
            ],
          ],
        ),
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
    final childRoleColor = LifeOsRoleStyle.roleColor(child.semanticRole);

    final rowContent = DragTarget<LifeEntity>(
      onWillAcceptWithDetails: (details) =>
          enableDragAndDrop && onDropNode != null && details.data.id != child.id,
      onAcceptWithDetails: (details) {
        HapticFeedback.mediumImpact();
        onDropNode?.call(details.data, child);
      },
      builder: (context, candidateData, rejectedData) {
        final isChildHovering = candidateData.isNotEmpty;

        return InkWell(
          onTap: () async {
            await context.push('/life_os/entity/${child.id}', extra: child);
            onEntityReturned?.call();
          },
          borderRadius: BorderRadius.circular(10),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: isChildHovering
                  ? AppTheme.primary.withOpacity(0.22)
                  : isHighlighted
                      ? const Color(0xFF10B981).withOpacity(0.08)
                      : const Color(0xFF121216),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: isChildHovering
                    ? AppTheme.primary
                    : isHighlighted
                        ? const Color(0xFF10B981).withOpacity(0.28)
                        : Colors.white.withOpacity(0.05),
                width: isChildHovering ? 1.5 : 1.0,
              ),
              boxShadow: isChildHovering
                  ? [
                      BoxShadow(
                        color: AppTheme.primary.withOpacity(0.35),
                        blurRadius: 10,
                      ),
                    ]
                  : null,
            ),
            child: Row(
              children: [
                if (child.isSeed)
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: isHighlighted
                          ? const Color(0xFF10B981)
                          : const Color(0xFF8B5CF6),
                      shape: BoxShape.circle,
                    ),
                  )
                else
                  Icon(
                    LifeOsRoleStyle.roleIcon(child.semanticRole),
                    size: 12,
                    color: childRoleColor,
                  ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    isChildHovering ? 'Inserisci in "${child.title}"' : child.title,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: isChildHovering ? FontWeight.bold : FontWeight.w500,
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
        );
      },
    );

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
            Expanded(
              child: _maybeDraggable(item: child, child: rowContent),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildQuickActionsMenu(BuildContext context, LifeEntity item) {
    return PopupMenuButton<String>(
      icon: const Icon(Icons.more_vert_rounded, color: Colors.white38, size: 18),
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
      color: const Color(0xFF222228),
      onSelected: (val) async {
        if (val == 'copy') {
          await EntityCopyModal.show(
            context,
            entity: item,
            loadConnectionsIfEmpty: true,
          );
        } else if (val == 'favorite' && onToggleFavorite != null) {
          HapticFeedback.selectionClick();
          onToggleFavorite!(item);
        } else if (val == 'archive' && onArchive != null) {
          onArchive!(item);
        } else if (val == 'delete' && onDelete != null) {
          final confirmed = await showDeleteEntityConfirmDialog(
            context,
            entityTitle: item.title,
          );
          if (confirmed) onDelete!(item);
        }
      },
      itemBuilder: (_) => [
        const PopupMenuItem(
          value: 'copy',
          child: Row(
            children: [
              Icon(Icons.copy_all_rounded, size: 16, color: Colors.white70),
              SizedBox(width: 8),
              Text('Copia contenuto',
                  style: TextStyle(color: Colors.white, fontSize: 13)),
            ],
          ),
        ),
        if (onToggleFavorite != null)
          PopupMenuItem(
            value: 'favorite',
            child: Row(
              children: [
                Icon(
                  item.isFavorite ? Icons.star_rounded : Icons.star_outline_rounded,
                  size: 16,
                  color: const Color(0xFFF59E0B),
                ),
                const SizedBox(width: 8),
                Text(
                  item.isFavorite ? 'Rimuovi dai preferiti' : 'Aggiungi ai preferiti',
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                ),
              ],
            ),
          ),
        if (onArchive != null)
          PopupMenuItem(
            value: 'archive',
            child: Row(
              children: [
                Icon(
                  item.isArchived ? Icons.unarchive_outlined : Icons.archive_outlined,
                  size: 16,
                  color: Colors.amberAccent,
                ),
                const SizedBox(width: 8),
                Text(
                  item.isArchived ? 'Ripristina' : 'Archivia',
                  style: const TextStyle(color: Colors.white70, fontSize: 13),
                ),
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

class _FloatingDragCard extends StatelessWidget {
  final LifeEntity entity;

  const _FloatingDragCard({required this.entity});

  @override
  Widget build(BuildContext context) {
    final color = LifeOsRoleStyle.roleColor(entity.semanticRole);
    return Container(
      constraints: const BoxConstraints(maxWidth: 260, minWidth: 160),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF1F1F26),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color, width: 1.5),
        boxShadow: [
          BoxShadow(
            color: color.withOpacity(0.45),
            blurRadius: 18,
            spreadRadius: 2,
          ),
          BoxShadow(
            color: Colors.black.withOpacity(0.6),
            blurRadius: 16,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(LifeOsRoleStyle.roleIcon(entity.semanticRole), color: color, size: 16),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              entity.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 13.5,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
