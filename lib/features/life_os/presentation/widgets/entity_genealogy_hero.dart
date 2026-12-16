import 'dart:math' as math;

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
  final VoidCallback? onLongPressParent;

  const EntityParentsHeroSection({
    super.key,
    required this.parents,
    this.onEntityReturned,
    this.onLongPressParent,
  });

  @override
  Widget build(BuildContext context) {
    if (parents.isEmpty) return const SizedBox.shrink();

    return parents.length == 1
        ? _SingleLinkedNeonChip(
            entity: parents.first.entity,
            relationCaption: 'genitore',
            onTap: () => _openEntity(context, parents.first.entity),
            onLongPress: onLongPressParent,
          )
        : _MultiLinkedEntitiesBox(
            title: 'Genitori',
            items: parents,
            onTapEntity: (e) => _openEntity(context, e),
            onLongPressEntity: onLongPressParent != null ? (_) => onLongPressParent!() : null,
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
  final List<LifeEntity> siblings;
  final bool isSiblingCarouselActive;
  final VoidCallback? onToggleSiblingCarousel;

  const EntityCurrentAndChildrenHeroSection({
    super.key,
    required this.currentEntity,
    required this.parents,
    required this.children,
    required this.onTapCurrentEntity,
    this.onAddConnection,
    this.onEntityReturned,
    this.reserveParentArrowSlot = true,
    this.siblings = const [],
    this.isSiblingCarouselActive = false,
    this.onToggleSiblingCarousel,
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
                  ? GestureDetector(
                      key: const Key('parent_arrow_carousel_trigger'),
                      behavior: HitTestBehavior.opaque,
                      onTap: onToggleSiblingCarousel,
                      onLongPress: onToggleSiblingCarousel,
                      child: _DirectionalFlowArrow(
                        topColor: parentArrowColor,
                        bottomColor: currentColor,
                        height: 40,
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
          )
        else if (hasParents)
          GestureDetector(
            key: const Key('parent_arrow_carousel_trigger'),
            behavior: HitTestBehavior.opaque,
            onTap: onToggleSiblingCarousel,
            onLongPress: onToggleSiblingCarousel,
            child: _DirectionalFlowArrow(
              topColor: parentArrowColor,
              bottomColor: currentColor,
              height: 40,
            ),
          ),

        // 2. CURRENT ENTITY HERO CHIP (or 3D Horizontal Sibling Carousel when active)
        if (isSiblingCarouselActive && hasParents)
          _Sibling3DCarousel(
            currentEntity: currentEntity,
            siblings: siblings.isEmpty ? [currentEntity] : siblings,
            onTapCurrentEntity: () {
              HapticFeedback.selectionClick();
              onTapCurrentEntity();
            },
            onAddConnection: onAddConnection,
            onOpenSibling: (target) => _openEntity(context, target),
            onClose: onToggleSiblingCarousel,
          )
        else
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
  final VoidCallback? onLongPressParent;
  final List<LifeEntity> siblings;
  final bool isSiblingCarouselActive;
  final VoidCallback? onToggleSiblingCarousel;

  const EntityGenealogyHeroColumn({
    super.key,
    required this.currentEntity,
    required this.parents,
    required this.children,
    this.parentsSectionKey,
    required this.onTapCurrentEntity,
    this.onAddConnection,
    this.onEntityReturned,
    this.onLongPressParent,
    this.siblings = const [],
    this.isSiblingCarouselActive = false,
    this.onToggleSiblingCarousel,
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
              onLongPressParent: onLongPressParent,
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
          siblings: siblings,
          isSiblingCarouselActive: isSiblingCarouselActive,
          onToggleSiblingCarousel: onToggleSiblingCarousel,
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
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: const Color(0xFF121216),
          borderRadius: BorderRadius.circular(26),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(26),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            decoration: BoxDecoration(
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
      ),
    );

    if (onAddConnection == null) return chip;

    // Clipped semicircle "+)" emerging cleanly from the right edge of the hero chip
    // without any left-side curve bleeding underneath.
    return Stack(
      alignment: Alignment.center,
      children: [
        Positioned(
          right: 0,
          child: Tooltip(
            message: 'Aggiungi collegamento',
            child: ClipRect(
              child: Align(
                alignment: Alignment.centerRight,
                widthFactor: 0.56,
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
                      alignment: const Alignment(0.55, 0),
                      child: Icon(Icons.add_rounded, size: 17, color: color),
                    ),
                  ),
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
  final VoidCallback? onLongPress;

  const _SingleLinkedNeonChip({
    required this.entity,
    required this.relationCaption,
    required this.onTap,
    this.onLongPress,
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
                onLongPress: onLongPress,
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
  final ValueChanged<LifeEntity>? onLongPressEntity;

  const _MultiLinkedEntitiesBox({
    required this.title,
    required this.items,
    required this.onTapEntity,
    this.onLongPressEntity,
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
                onLongPress: onLongPressEntity != null ? () => onLongPressEntity!(item.entity) : null,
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

/// 3D horizontal ring carousel of sibling entities sharing the same parent.
///
/// The circle lies in the horizontal X-Z plane cutting through the center of
/// the current hero chip: dragging horizontally rotates siblings around the
/// ring with perspective scale, depth sorting, and subtle Y-axis tilt.
class _Sibling3DCarousel extends StatefulWidget {
  final LifeEntity currentEntity;
  final List<LifeEntity> siblings;
  final VoidCallback onTapCurrentEntity;
  final VoidCallback? onAddConnection;
  final ValueChanged<LifeEntity> onOpenSibling;
  final VoidCallback? onClose;

  const _Sibling3DCarousel({
    required this.currentEntity,
    required this.siblings,
    required this.onTapCurrentEntity,
    this.onAddConnection,
    required this.onOpenSibling,
    this.onClose,
  });

  @override
  State<_Sibling3DCarousel> createState() => _Sibling3DCarouselState();
}

class _Sibling3DCarouselState extends State<_Sibling3DCarousel>
    with SingleTickerProviderStateMixin {
  double _rotationAngle = 0.0;
  late final AnimationController _snapController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 240),
  );
  double _snapStart = 0.0;
  double _snapEnd = 0.0;

  @override
  void initState() {
    super.initState();
    _snapController.addListener(() {
      final t = Curves.easeOutCubic.transform(_snapController.value);
      setState(() => _rotationAngle = _snapStart + (_snapEnd - _snapStart) * t);
    });
  }

  @override
  void dispose() {
    _snapController.dispose();
    super.dispose();
  }

  void _animateTo(double target) {
    _snapStart = _rotationAngle;
    _snapEnd = target;
    _snapController.forward(from: 0);
  }

  void _snapToNearest(int count) {
    if (count <= 1) return;
    final step = (2 * math.pi) / count;
    final nearest = (_rotationAngle / step).round() * step;
    _animateTo(nearest);
  }

  @override
  Widget build(BuildContext context) {
    final siblings = widget.siblings;
    final count = siblings.length;
    final radiusX = math.min(135.0, MediaQuery.sizeOf(context).width * 0.34);

    // Compute 3D projection for each sibling and sort back-to-front.
    final entries = <({LifeEntity entity, int index, double angle, double depth})>[];
    for (int i = 0; i < count; i++) {
      final angle = count == 1 ? 0.0 : (2 * math.pi / count) * i + _rotationAngle;
      final depth = math.cos(angle);
      entries.add((entity: siblings[i], index: i, angle: angle, depth: depth));
    }
    entries.sort((a, b) => a.depth.compareTo(b.depth));

    return Column(
      key: const Key('sibling_3d_carousel'),
      mainAxisSize: MainAxisSize.min,
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragUpdate: count <= 1
              ? null
              : (details) {
                  _snapController.stop();
                  setState(() {
                    _rotationAngle += details.delta.dx * 0.012;
                  });
                },
          onHorizontalDragEnd: count <= 1 ? null : (_) => _snapToNearest(count),
          child: SizedBox(
            height: 92,
            width: double.infinity,
            child: Stack(
              alignment: Alignment.center,
              clipBehavior: Clip.none,
              children: entries.map((item) {
                final t = (item.depth + 1.0) / 2.0; // 0 (back) .. 1 (front)
                final scale = 0.50 + 0.50 * t;
                // Keep back items faint and distant until rotated forward.
                final opacity = count == 1
                    ? 1.0
                    : (0.14 + 0.86 * math.pow(t, 1.6)).clamp(0.0, 1.0);
                final x = count == 1 ? 0.0 : radiusX * math.sin(item.angle);
                final y = count == 1 ? 0.0 : -14.0 * (1.0 - item.depth);
                final isFront = item.depth > 0.85;
                final isCurrent = item.entity.id == widget.currentEntity.id;

                final matrix = Matrix4.identity()
                  ..setEntry(3, 2, 0.0016)
                  ..translate(x, y)
                  ..rotateY(-math.sin(item.angle) * 0.42)
                  ..scale(scale);

                Widget nodeWidget;
                if (isCurrent && isFront) {
                  nodeWidget = _CurrentEntityHeroChip(
                    entity: item.entity,
                    onTap: widget.onTapCurrentEntity,
                    onAddConnection: widget.onAddConnection,
                  );
                } else {
                  final color = LifeOsRoleStyle.roleColor(item.entity.semanticRole);
                  final icon = LifeOsRoleStyle.roleIcon(item.entity.semanticRole);
                  nodeWidget = InkWell(
                    key: Key('carousel_sibling_${item.entity.id}'),
                    borderRadius: BorderRadius.circular(24),
                    onTap: () {
                      HapticFeedback.selectionClick();
                      if (isFront) {
                        widget.onOpenSibling(item.entity);
                      } else {
                        final targetAngle = -(2 * math.pi / count) * item.index;
                        _animateTo(targetAngle);
                      }
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                      decoration: BoxDecoration(
                        color: const Color(0xFF14141A),
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(
                          color: color.withOpacity(isFront ? 0.85 : 0.45),
                          width: isFront ? 1.5 : 1.0,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: color.withOpacity(isFront ? 0.35 : 0.14),
                            blurRadius: isFront ? 18 : 8,
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(icon, size: 17, color: color),
                          const SizedBox(width: 8),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 150),
                            child: Text(
                              item.entity.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }

                return Transform(
                  alignment: Alignment.center,
                  transform: matrix,
                  child: Opacity(
                    opacity: opacity,
                    child: IgnorePointer(
                      ignoring: opacity < 0.28,
                      child: nodeWidget,
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              count > 1
                  ? 'Trascina per ruotare ($count fratelli) · Tocca per aprire'
                  : 'Nessun altro fratello sullo stesso livello',
              style: const TextStyle(color: Colors.white38, fontSize: 11),
            ),
            if (widget.onClose != null) ...[
              const SizedBox(width: 6),
              GestureDetector(
                key: const Key('close_sibling_carousel_btn'),
                onTap: widget.onClose,
                child: const Icon(Icons.close_rounded, size: 14, color: Colors.white54),
              ),
            ],
          ],
        ),
      ],
    );
  }
}
