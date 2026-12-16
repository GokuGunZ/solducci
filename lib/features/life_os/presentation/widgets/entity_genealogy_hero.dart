import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/presentation/controllers/entity_vitrine_state.dart';
import 'package:solducci/features/life_os/presentation/widgets/life_os_role_style.dart';
import 'package:solducci/theme/app_theme.dart';

/// Parents-only block designed to live inside the negative sliver of a
/// `CustomScrollView(center: centerKey)`. Because it renders in negative scroll space
/// above `scrollOffset == 0`, loading parents asynchronously causes ZERO layout shift
/// on the Current Entity Hero Chip below it.
class EntityParentsHeroSection extends StatelessWidget {
  final List<ConnectedEntityItem> parents;
  final VoidCallback? onEntityReturned;

  const EntityParentsHeroSection({
    super.key,
    required this.parents,
    this.onEntityReturned,
  });

  @override
  Widget build(BuildContext context) {
    if (parents.isEmpty) return const SizedBox.shrink();

    return parents.length == 1
        ? _SingleLinkedNeonChip(
            entity: parents.first.entity,
            relationCaption: 'genitore',
            onTap: () => _openEntity(context, parents.first.entity),
          )
        : _MultiLinkedEntitiesBox(
            title: 'Genitori',
            items: parents,
            onTapEntity: (e) => _openEntity(context, e),
          );
  }

  Future<void> _openEntity(BuildContext context, LifeEntity target) async {
    HapticFeedback.selectionClick();
    await context.push('/life_os/entity/${target.id}', extra: target);
    onEntityReturned?.call();
  }
}

/// Center-anchored section containing:
/// 1. Fixed-height downward arrow slot above the Current Hero Chip (fades in smoothly
///    when parents exist — zero vertical layout shift!)
/// 2. Largest centered Current Entity Hero Chip (neon glow matching its Nature)
/// 3. Smoothly animated Children section below (arrow + single chip OR "Figli" box)
class EntityCurrentAndChildrenHeroSection extends StatelessWidget {
  final LifeEntity currentEntity;
  final List<ConnectedEntityItem> parents;
  final List<ConnectedEntityItem> children;
  final VoidCallback onTapCurrentEntity;
  final VoidCallback? onAddConnection;
  final VoidCallback? onEntityReturned;
  final bool reserveParentArrowSlot;

  const EntityCurrentAndChildrenHeroSection({
    super.key,
    required this.currentEntity,
    required this.parents,
    required this.children,
    required this.onTapCurrentEntity,
    this.onAddConnection,
    this.onEntityReturned,
    this.reserveParentArrowSlot = true,
  });

  @override
  Widget build(BuildContext context) {
    final hasParents = parents.isNotEmpty;
    final currentColor = LifeOsRoleStyle.roleColor(currentEntity.semanticRole);
    final parentArrowColor = parents.length == 1
        ? LifeOsRoleStyle.roleColor(parents.first.entity.semanticRole)
        : AppTheme.primary;
    final childArrowColor = children.length == 1
        ? LifeOsRoleStyle.roleColor(children.first.entity.semanticRole)
        : currentColor;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Fixed-height downward arrow slot peeking under the transparent AppBar
        // Fixed 40px height guarantees 0px shift on CurrentEntityHeroChip when parents load!
        if (reserveParentArrowSlot)
          SizedBox(
            height: 40,
            child: AnimatedOpacity(
              opacity: hasParents ? 1.0 : 0.0,
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOut,
              child: hasParents
                  ? _DirectionalFlowArrow(
                      topColor: parentArrowColor,
                      bottomColor: currentColor,
                      height: 40,
                    )
                  : const SizedBox.shrink(),
            ),
          )
        else if (hasParents)
          _DirectionalFlowArrow(
            topColor: parentArrowColor,
            bottomColor: currentColor,
            height: 40,
          ),

        // 2. CURRENT ENTITY HERO CHIP (largest, centered, neon-rimmed, opens Name + Nature sheet)
        Center(
          child: _CurrentEntityHeroChip(
            entity: currentEntity,
            onTap: () {
              HapticFeedback.selectionClick();
              onTapCurrentEntity();
            },
            onAddConnection: onAddConnection,
          ),
        ),

        // 3. CHILDREN SECTION (smooth animated reveal below Current Entity — never shifts top!)
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: children.isEmpty
              ? const SizedBox.shrink()
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _DirectionalFlowArrow(
                      topColor: currentColor,
                      bottomColor: childArrowColor,
                      height: 36,
                    ),
                    if (children.length == 1)
                      _SingleLinkedNeonChip(
                        entity: children.first.entity,
                        relationCaption: 'figlio',
                        onTap: () => _openEntity(context, children.first.entity),
                      )
                    else
                      _MultiLinkedEntitiesBox(
                        title: 'Figli',
                        items: children,
                        onTapEntity: (e) => _openEntity(context, e),
                      ),
                  ],
                ),
        ),
      ],
    );
  }

  Future<void> _openEntity(BuildContext context, LifeEntity target) async {
    HapticFeedback.selectionClick();
    await context.push('/life_os/entity/${target.id}', extra: target);
    onEntityReturned?.call();
  }
}

/// Convenience combined column rendering Parents -> Arrow -> Current -> Arrow -> Children
/// for standalone contexts or tests outside a bidirectional CustomScrollView.
class EntityGenealogyHeroColumn extends StatelessWidget {
  final LifeEntity currentEntity;
  final List<ConnectedEntityItem> parents;
  final List<ConnectedEntityItem> children;
  final GlobalKey? parentsSectionKey;
  final VoidCallback onTapCurrentEntity;
  final VoidCallback? onAddConnection;
  final VoidCallback? onEntityReturned;

  const EntityGenealogyHeroColumn({
    super.key,
    required this.currentEntity,
    required this.parents,
    required this.children,
    this.parentsSectionKey,
    required this.onTapCurrentEntity,
    this.onAddConnection,
    this.onEntityReturned,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (parents.isNotEmpty)
          Container(
            key: parentsSectionKey,
            padding: const EdgeInsets.only(top: 10, bottom: 4),
            child: EntityParentsHeroSection(
              parents: parents,
              onEntityReturned: onEntityReturned,
            ),
          ),
        EntityCurrentAndChildrenHeroSection(
          currentEntity: currentEntity,
          parents: parents,
          children: children,
          reserveParentArrowSlot: false,
          onTapCurrentEntity: onTapCurrentEntity,
          onAddConnection: onAddConnection,
          onEntityReturned: onEntityReturned,
        ),
      ],
    );
  }
}

/// Largest centered neon Hero Chip for the current entity.
/// Styled like the Nature selector chip, scaled up with neon halo.
class _CurrentEntityHeroChip extends StatelessWidget {
  final LifeEntity entity;
  final VoidCallback onTap;
  final VoidCallback? onAddConnection;

  const _CurrentEntityHeroChip({
    required this.entity,
    required this.onTap,
    this.onAddConnection,
  });

  @override
  Widget build(BuildContext context) {
    final color = LifeOsRoleStyle.roleColor(entity.semanticRole);
    final icon = LifeOsRoleStyle.roleIcon(entity.semanticRole);

    final chip = ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: MediaQuery.sizeOf(context).width - (onAddConnection != null ? 72 : 40),
        minWidth: 160,
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(26),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          decoration: BoxDecoration(
            color: const Color(0xFF121216),
            gradient: LinearGradient(
              colors: [color.withOpacity(0.18), color.withOpacity(0.12)],
            ),
            borderRadius: BorderRadius.circular(26),
            border: Border.all(
              color: color.withOpacity(0.75),
              width: 1.6,
            ),
            boxShadow: [
              BoxShadow(
                color: color.withOpacity(0.38),
                blurRadius: 22,
                spreadRadius: 1,
              ),
              BoxShadow(
                color: color.withOpacity(0.16),
                blurRadius: 8,
                spreadRadius: 0,
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: color.withOpacity(0.22),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 20, color: color),
              ),
              const SizedBox(width: 11),
              Flexible(
                child: Text(
                  entity.title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    letterSpacing: -0.3,
                    height: 1.2,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 18,
                color: color.withOpacity(0.85),
              ),
            ],
          ),
        ),
      ),
    );

    if (onAddConnection == null) return chip;

    // Semicircle "+ link" action peeking out from behind the right edge of the hero chip.
    // Symmetric horizontal padding keeps the hero chip centered while keeping
    // the protruding semicircle inside the Stack's hit-test bounds.
    return Stack(
      alignment: Alignment.center,
      children: [
        Positioned(
          right: 0,
          child: Tooltip(
            message: 'Aggiungi collegamento',
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                key: const Key('hero_add_connection_btn'),
                customBorder: const CircleBorder(),
                onTap: () {
                  HapticFeedback.selectionClick();
                  onAddConnection!();
                },
                child: Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xFF18181F),
                    border: Border.all(color: color.withOpacity(0.65), width: 1.3),
                    boxShadow: [
                      BoxShadow(
                        color: color.withOpacity(0.25),
                        blurRadius: 10,
                      ),
                    ],
                  ),
                  alignment: const Alignment(0.52, 0),
                  child: Icon(Icons.add_rounded, size: 17, color: color),
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: chip,
        ),
      ],
    );
  }
}

/// Centered neon chip for a single Parent or single Child,
/// with a small caption ("genitore" / "figlio") aligned top-left above the chip
/// underscored by a very thin light-gray subtle-neon line.
class _SingleLinkedNeonChip extends StatelessWidget {
  final LifeEntity entity;
  final String relationCaption;
  final VoidCallback onTap;

  const _SingleLinkedNeonChip({
    required this.entity,
    required this.relationCaption,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = LifeOsRoleStyle.roleColor(entity.semanticRole);
    final icon = LifeOsRoleStyle.roleIcon(entity.semanticRole);

    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width - 64,
        ),
        child: IntrinsicWidth(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              // Small "genitore" / "figlio" label aligned top-left of the chip with subtle light-gray neon underline
              Padding(
                padding: const EdgeInsets.only(left: 12, bottom: 5),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      relationCaption,
                      style: TextStyle(
                        color: const Color(0xFFD4D4D8).withOpacity(0.88),
                        fontSize: 10.5,
                        fontWeight: FontWeight.w500,
                        letterSpacing: 0.45,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Container(
                      width: 44,
                      height: 1.1,
                      decoration: BoxDecoration(
                        color: const Color(0xFFE4E4E7).withOpacity(0.65),
                        borderRadius: BorderRadius.circular(1),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFFF4F4F5).withOpacity(0.45),
                            blurRadius: 4,
                            spreadRadius: 0.3,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              // Large Neon Chip (slightly smaller than Current Entity Hero Chip)
              InkWell(
                onTap: onTap,
                borderRadius: BorderRadius.circular(22),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  decoration: BoxDecoration(
                    color: color.withOpacity(0.13),
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(
                      color: color.withOpacity(0.58),
                      width: 1.25,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: color.withOpacity(0.28),
                        blurRadius: 15,
                        spreadRadius: 0.5,
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(icon, size: 16, color: color),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          entity.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Icon(
                        Icons.north_east_rounded,
                        size: 13,
                        color: color.withOpacity(0.75),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Aggregator box used when there are 2+ Parents ("Genitori") or 2+ Children ("Figli"),
/// matching the exact design and icon of the "Connections" box.
class _MultiLinkedEntitiesBox extends StatelessWidget {
  final String title;
  final List<ConnectedEntityItem> items;
  final ValueChanged<LifeEntity> onTapEntity;

  const _MultiLinkedEntitiesBox({
    required this.title,
    required this.items,
    required this.onTapEntity,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF141418),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.primary.withOpacity(0.24)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.link_rounded, size: 15, color: AppTheme.primary),
              const SizedBox(width: 6),
              Text(
                title,
                style: const TextStyle(
                  color: Colors.white70,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.2,
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: AppTheme.primary.withOpacity(0.18),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '${items.length}',
                  style: const TextStyle(
                    color: AppTheme.primary,
                    fontSize: 10.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: items.map((item) {
              final color = LifeOsRoleStyle.roleColor(item.entity.semanticRole);
              final icon = LifeOsRoleStyle.roleIcon(item.entity.semanticRole);
              return InkWell(
                onTap: () => onTapEntity(item.entity),
                borderRadius: BorderRadius.circular(20),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                  decoration: BoxDecoration(
                    color: color.withOpacity(0.13),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: color.withOpacity(0.42), width: 1.1),
                    boxShadow: [
                      BoxShadow(
                        color: color.withOpacity(0.18),
                        blurRadius: 8,
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(icon, size: 13.5, color: color),
                      const SizedBox(width: 6),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 180),
                        child: Text(
                          item.entity.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        Icons.north_east_rounded,
                        size: 12,
                        color: Colors.white.withOpacity(0.45),
                      ),
                    ],
                  ),
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }
}

/// Glowing vertical connector line + downward arrow head showing logical parent -> child direction.
class _DirectionalFlowArrow extends StatelessWidget {
  final Color topColor;
  final Color bottomColor;
  final double height;

  const _DirectionalFlowArrow({
    required this.topColor,
    required this.bottomColor,
    this.height = 40,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Expanded(
              child: Container(
                width: 1.8,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      topColor.withOpacity(0.65),
                      bottomColor.withOpacity(0.85),
                    ],
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: bottomColor.withOpacity(0.4),
                      blurRadius: 6,
                    ),
                  ],
                ),
              ),
            ),
            Transform.translate(
              offset: const Offset(0, -5),
              child: Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 18,
                color: bottomColor.withOpacity(0.9),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
