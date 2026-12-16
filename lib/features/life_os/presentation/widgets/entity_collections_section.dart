import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/presentation/controllers/entity_vitrine_state.dart';
import 'package:solducci/features/life_os/presentation/widgets/life_os_role_style.dart';
import 'package:solducci/theme/app_theme.dart';

/// Groups and renders special collection connections (e.g. "Idee" on a Project)
/// defined in "Personalizza LifeOS" as [PropertyType.collection].
class EntityCollectionsSection extends StatelessWidget {
  final List<ConnectedEntityItem> connections;
  final List<PropertyTemplate> roleTemplates;
  final void Function(String optionId)? onAddToCollection;
  final VoidCallback? onEntityReturned;

  const EntityCollectionsSection({
    super.key,
    required this.connections,
    required this.roleTemplates,
    this.onAddToCollection,
    this.onEntityReturned,
  });

  /// Connections that belong to a [PropertyType.collection] relation.
  static bool isCollectionConnection(
    ConnectedEntityItem item,
    Set<String> collectionKeys,
  ) {
    final meta = item.relation.metadata;
    if (meta['is_collection'] == true) return true;
    final key = meta['property_key'] as String?;
    return key != null && collectionKeys.contains(key);
  }

  @override
  Widget build(BuildContext context) {
    final collectionTemplates = {
      for (final t in roleTemplates)
        if (t.isCollection) t.key: t,
    };

    final grouped = <String, List<ConnectedEntityItem>>{};
    final labels = <String, String>{};
    final roles = <String, SemanticRole?>{};

    for (final item in connections) {
      if (!isCollectionConnection(item, collectionTemplates.keys.toSet())) {
        continue;
      }
      final meta = item.relation.metadata;
      final key = (meta['property_key'] as String?) ?? 'collection';
      final template = collectionTemplates[key];
      grouped.putIfAbsent(key, () => []).add(item);
      labels[key] = template?.label ?? (meta['property_label'] as String?) ?? key;
      final rawRole = meta['target_role'] as String?;
      roles[key] = template?.targetRole ??
          (rawRole != null && rawRole.isNotEmpty
              ? SemanticRole.fromString(rawRole)
              : null);
    }

    if (grouped.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final entry in grouped.entries)
          _CollectionCard(
            collectionKey: entry.key,
            label: labels[entry.key] ?? entry.key,
            targetRole: roles[entry.key],
            items: entry.value,
            onAdd: onAddToCollection == null
                ? null
                : () => onAddToCollection!('prop:${entry.key}'),
            onEntityReturned: onEntityReturned,
          ),
      ],
    );
  }
}

class _CollectionCard extends StatelessWidget {
  final String collectionKey;
  final String label;
  final SemanticRole? targetRole;
  final List<ConnectedEntityItem> items;
  final VoidCallback? onAdd;
  final VoidCallback? onEntityReturned;

  const _CollectionCard({
    required this.collectionKey,
    required this.label,
    required this.targetRole,
    required this.items,
    this.onAdd,
    this.onEntityReturned,
  });

  @override
  Widget build(BuildContext context) {
    final accent = targetRole != null
        ? LifeOsRoleStyle.roleColor(targetRole!)
        : AppTheme.primary;
    final icon = targetRole != null
        ? LifeOsRoleStyle.roleIcon(targetRole!)
        : Icons.collections_bookmark_rounded;

    return Container(
      key: Key('collection_card_$collectionKey'),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF141418),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: accent.withOpacity(0.28)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 15, color: accent),
              const SizedBox(width: 6),
              Text(
                label,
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
                  color: accent.withOpacity(0.18),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '${items.length}',
                  style: TextStyle(
                    color: accent,
                    fontSize: 10.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const Spacer(),
              if (onAdd != null)
                GestureDetector(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    onAdd!();
                  },
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.add_rounded, size: 14, color: accent),
                      const SizedBox(width: 3),
                      Text(
                        'Aggiungi',
                        style: TextStyle(
                          color: accent,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: items.map((item) {
              final roleColor = LifeOsRoleStyle.roleColor(item.entity.semanticRole);
              final roleIcon = LifeOsRoleStyle.roleIcon(item.entity.semanticRole);
              return GestureDetector(
                onTap: () async {
                  HapticFeedback.selectionClick();
                  await context.push('/life_os/entity/${item.entity.id}', extra: item.entity);
                  onEntityReturned?.call();
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(
                    color: roleColor.withOpacity(0.11),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: roleColor.withOpacity(0.32)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(roleIcon, size: 13, color: roleColor),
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
                            fontWeight: FontWeight.w500,
                          ),
                        ),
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
