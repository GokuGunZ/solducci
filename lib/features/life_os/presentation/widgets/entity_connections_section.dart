import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/presentation/controllers/entity_vitrine_state.dart';
import 'package:solducci/theme/app_theme.dart';

/// Base property row ("Connections") present on every LifeEntity.
/// Displays all bilateral entity connections (incoming & outgoing) as tappable chips
/// that navigate directly to the connected entity, plus an optional "+ Collega" action.
class EntityConnectionsPropertyRow extends StatelessWidget {
  final List<ConnectedEntityItem> connections;
  final VoidCallback? onAddConnection;
  final VoidCallback? onConnectionReturned;

  const EntityConnectionsPropertyRow({
    super.key,
    required this.connections,
    this.onAddConnection,
    this.onConnectionReturned,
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
      case SemanticRole.collection:
        return const Color(0xFF14B8A6);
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
        return Icons.eco_outlined;
      case SemanticRole.collection:
        return Icons.folder_special_rounded;
    }
  }

  String _relationBadge(ConnectedEntityItem item) {
    final propLabel = item.relation.metadata['property_label'] as String?;
    if (propLabel != null && propLabel.isNotEmpty) {
      return propLabel;
    }
    if (item.relation.relationType == RelationType.partOf) {
      return item.isOutgoing ? '↑' : '↳';
    }
    return '↔';
  }

  @override
  Widget build(BuildContext context) {
    if (connections.isEmpty) return const SizedBox.shrink();

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF141418),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: connections.isNotEmpty
              ? AppTheme.primary.withOpacity(0.22)
              : Colors.white.withOpacity(0.06),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.link_rounded, size: 15, color: AppTheme.primary),
              const SizedBox(width: 6),
              const Text(
                'Connections',
                style: TextStyle(
                  color: Colors.white70,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.2,
                ),
              ),
              if (connections.isNotEmpty) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(
                    color: AppTheme.primary.withOpacity(0.18),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '${connections.length}',
                    style: const TextStyle(
                      color: AppTheme.primary,
                      fontSize: 10.5,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
              const Spacer(),
              if (onAddConnection != null)
                GestureDetector(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    onAddConnection!();
                  },
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.add_link_rounded, size: 14, color: AppTheme.primary),
                      SizedBox(width: 4),
                      Text(
                        'Collega',
                        style: TextStyle(
                          color: AppTheme.primary,
                          fontSize: 11.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          if (connections.isEmpty) ...[
            const SizedBox(height: 6),
            const Text(
              'Nessuna connessione attiva. Collega un\'altra entità o usa @menzioni.',
              style: TextStyle(color: Colors.white30, fontSize: 12),
            ),
          ] else ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: connections.map((item) {
                final color = _roleColor(item.entity.semanticRole);
                final badge = _relationBadge(item);
                return InkWell(
                  onTap: () async {
                    HapticFeedback.selectionClick();
                    await context.push(
                      '/life_os/entity/${item.entity.id}',
                      extra: item.entity,
                    );
                    onConnectionReturned?.call();
                  },
                  borderRadius: BorderRadius.circular(20),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: color.withOpacity(0.12),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: color.withOpacity(0.32), width: 1),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          badge,
                          style: TextStyle(
                            color: color.withOpacity(0.85),
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(width: 5),
                        Icon(_roleIcon(item.entity.semanticRole), size: 13, color: color),
                        const SizedBox(width: 5),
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
                        const SizedBox(width: 3),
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
        ],
      ),
    );
  }
}

/// Modal picker to link an existing entity to the current entity.
Future<LifeEntity?> showEntityConnectionPickerSheet(
  BuildContext context, {
  required List<LifeEntity> candidates,
}) {
  return showModalBottomSheet<LifeEntity>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (sheetCtx) => _EntityConnectionPickerSheet(candidates: candidates),
  );
}

class _EntityConnectionPickerSheet extends StatefulWidget {
  final List<LifeEntity> candidates;

  const _EntityConnectionPickerSheet({required this.candidates});

  @override
  State<_EntityConnectionPickerSheet> createState() => _EntityConnectionPickerSheetState();
}

class _EntityConnectionPickerSheetState extends State<_EntityConnectionPickerSheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final filtered = widget.candidates.where((e) {
      if (_query.isEmpty) return true;
      return e.title.toLowerCase().contains(_query.toLowerCase());
    }).toList();

    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return Container(
      padding: EdgeInsets.fromLTRB(20, 14, 20, 20 + bottomInset),
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.65),
      decoration: const BoxDecoration(
        color: Color(0xFF18181B),
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.white24,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 14),
          const Text(
            'Collega un\'entità',
            style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          const Text(
            'La connessione sarà visibile e navigabile in entrambe le entità.',
            style: TextStyle(color: Colors.white54, fontSize: 12.5),
          ),
          const SizedBox(height: 12),
          TextField(
            autofocus: true,
            style: const TextStyle(color: Colors.white, fontSize: 14),
            decoration: InputDecoration(
              hintText: 'Cerca seme o entità...',
              hintStyle: const TextStyle(color: Colors.white38, fontSize: 13),
              prefixIcon: const Icon(Icons.search_rounded, color: Colors.white38, size: 18),
              filled: true,
              fillColor: const Color(0xFF27272A),
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
            ),
            onChanged: (v) => setState(() => _query = v.trim()),
          ),
          const SizedBox(height: 12),
          Flexible(
            child: filtered.isEmpty
                ? const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'Nessuna entità disponibile da collegare.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white38, fontSize: 13),
                    ),
                  )
                : ListView.separated(
                    shrinkWrap: true,
                    itemCount: filtered.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 6),
                    itemBuilder: (ctx, i) {
                      final entity = filtered[i];
                      return InkWell(
                        onTap: () => Navigator.of(context).pop(entity),
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.04),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: Colors.white.withOpacity(0.06)),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.link_rounded, size: 15, color: AppTheme.primary),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  entity.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                entity.semanticRole.value.toUpperCase(),
                                style: const TextStyle(color: Colors.white38, fontSize: 10),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
