import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:solducci/features/life_os/presentation/widgets/life_os_symbol.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/presentation/controllers/entity_vitrine_state.dart';
import 'package:solducci/features/life_os/presentation/widgets/life_os_role_style.dart';

/// Collections in the vitrine: for an entity, where it is catalogued (home
/// first); for a collection, its members.
class EntityMembershipPanel extends StatelessWidget {
  final LifeEntity entity;
  final List<ConnectedEntityItem> memberships;
  final List<ConnectedEntityItem> members;
  final VoidCallback? onCatalog;
  final VoidCallback? onAddMember;
  final void Function(ConnectedEntityItem item)? onRemove;
  final VoidCallback? onEntityReturned;

  const EntityMembershipPanel({
    super.key,
    required this.entity,
    this.memberships = const [],
    this.members = const [],
    this.onCatalog,
    this.onAddMember,
    this.onRemove,
    this.onEntityReturned,
  });

  static final _accent = LifeOsSymbol.collection.color;

  @override
  Widget build(BuildContext context) {
    final isCollection = entity.isCollection;
    final items = isCollection ? members : memberships;
    final title = isCollection ? 'MEMBRI' : 'COLLEZIONI';
    final action = isCollection ? onAddMember : onCatalog;

    return Container(
      key: const Key('entity_membership_panel'),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: _accent.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _accent.withValues(alpha: 0.22)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.folder_special_rounded, size: 15, color: _accent),
              const SizedBox(width: 6),
              Text(
                title,
                style: const TextStyle(
                  color: Colors.white70,
                  fontSize: 11.5,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.1,
                ),
              ),
              if (items.isNotEmpty) ...[
                const SizedBox(width: 6),
                Text('${items.length}', style: TextStyle(color: _accent, fontSize: 11)),
              ],
              const Spacer(),
              if (action != null)
                GestureDetector(
                  key: const Key('membership_panel_add'),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    action();
                  },
                  child: Text(
                    isCollection ? '+ Aggiungi' : (items.isEmpty ? '+ Cataloga' : '+ Altra'),
                    style: TextStyle(color: _accent, fontSize: 11, fontWeight: FontWeight.bold),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (items.isEmpty)
            Text(
              isCollection
                  ? 'Ancora nessun membro.'
                  : 'Non è in nessuna collezione: compare tra le radici.',
              style: const TextStyle(color: Colors.white38, fontSize: 12),
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [for (final item in items) _chip(context, item, isCollection)],
            ),
        ],
      ),
    );
  }

  Widget _chip(BuildContext context, ConnectedEntityItem item, bool isCollection) {
    final other = item.entity;
    final isHome = item.relation.metadata['home'] == true;
    final color = LifeOsRoleStyle.roleColor(other.semanticRole);
    return GestureDetector(
      onTap: () async {
        HapticFeedback.selectionClick();
        await context.push('/life_os/entity/${other.id}', extra: other);
        onEntityReturned?.call();
      },
      onLongPress: onRemove == null ? null : () => _confirmRemove(context, item),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.11),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: color.withValues(alpha: isHome ? 0.6 : 0.3)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              !isCollection && isHome ? Icons.home_rounded : LifeOsRoleStyle.roleIcon(other.semanticRole),
              size: 13,
              color: color,
            ),
            const SizedBox(width: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 180),
              child: Text(
                other.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontSize: 12.5),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmRemove(BuildContext context, ConnectedEntityItem item) async {
    final collectionTitle = entity.isCollection ? entity.title : item.entity.title;
    final memberTitle = entity.isCollection ? item.entity.title : entity.title;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF18181B),
        title: const Text('Togliere dalla collezione?', style: TextStyle(color: Colors.white)),
        content: Text(
          '"$memberTitle" non sarà più in "$collectionTitle". Nessuna entità viene eliminata.',
          style: const TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annulla')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Togli')),
        ],
      ),
    );
    if (ok == true) onRemove?.call(item);
  }
}

/// What the user chose in [showEntityPickerSheet].
class EntityPick {
  final LifeEntity? entity;

  /// A new collection to create with this title.
  final String? newTitle;

  /// For a collection: make it the home (true) or a secondary membership.
  final bool asHome;

  const EntityPick.existing(this.entity, {this.asHome = true}) : newTitle = null;
  const EntityPick.create(this.newTitle)
      : entity = null,
        asHome = true;
}

/// A searchable list of [candidates]. With [allowCreate], what is typed can
/// become a new collection; with [offerSecondary], each row can be added as a
/// secondary membership instead of the home.
Future<EntityPick?> showEntityPickerSheet(
  BuildContext context, {
  required String title,
  required List<LifeEntity> candidates,
  bool allowCreate = false,
  bool offerSecondary = false,
}) {
  return showModalBottomSheet<EntityPick>(
    context: context,
    isScrollControlled: true,
    backgroundColor: const Color(0xFF18181B),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) => _EntityPickerSheet(
      title: title,
      candidates: candidates,
      allowCreate: allowCreate,
      offerSecondary: offerSecondary,
    ),
  );
}

class _EntityPickerSheet extends StatefulWidget {
  final String title;
  final List<LifeEntity> candidates;
  final bool allowCreate;
  final bool offerSecondary;

  const _EntityPickerSheet({
    required this.title,
    required this.candidates,
    required this.allowCreate,
    required this.offerSecondary,
  });

  @override
  State<_EntityPickerSheet> createState() => _EntityPickerSheetState();
}

class _EntityPickerSheetState extends State<_EntityPickerSheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final matches = widget.candidates
        .where((e) => q.isEmpty || e.title.toLowerCase().contains(q))
        .toList();
    final exact = widget.candidates.any((e) => e.title.toLowerCase() == q);

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.6,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Text(
                widget.title,
                style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                key: const Key('entity_picker_search'),
                autofocus: true,
                style: const TextStyle(color: Colors.white),
                decoration: InputDecoration(
                  hintText: widget.allowCreate ? 'Cerca o scrivi un nome nuovo' : 'Cerca',
                  hintStyle: const TextStyle(color: Colors.white38),
                  prefixIcon: const Icon(Icons.search_rounded, color: Colors.white38),
                ),
                onChanged: (v) => setState(() => _query = v),
              ),
            ),
            Expanded(
              child: ListView(
                children: [
                  if (widget.allowCreate && q.isNotEmpty && !exact)
                    ListTile(
                      key: const Key('entity_picker_create'),
                      leading: Icon(Icons.create_new_folder_rounded, color: LifeOsSymbol.collection.color),
                      title: Text(
                        'Nuova collezione "${_query.trim()}"',
                        style: const TextStyle(color: Colors.white),
                      ),
                      onTap: () => Navigator.pop(context, EntityPick.create(_query.trim())),
                    ),
                  for (final e in matches)
                    ListTile(
                      leading: Icon(
                        LifeOsRoleStyle.roleIcon(e.semanticRole),
                        color: LifeOsRoleStyle.roleColor(e.semanticRole),
                      ),
                      title: Text(e.title, style: const TextStyle(color: Colors.white)),
                      subtitle: Text(
                        LifeOsRoleStyle.roleLabel(e.semanticRole),
                        style: const TextStyle(color: Colors.white38, fontSize: 11),
                      ),
                      trailing: widget.offerSecondary
                          ? TextButton(
                              onPressed: () =>
                                  Navigator.pop(context, EntityPick.existing(e, asHome: false)),
                              child: const Text('Anche qui'),
                            )
                          : null,
                      onTap: () => Navigator.pop(context, EntityPick.existing(e)),
                    ),
                  if (matches.isEmpty && !(widget.allowCreate && q.isNotEmpty))
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'Nessun risultato.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.white38),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
