import 'package:solducci/features/life_os/presentation/widgets/life_os_symbol.dart';
import 'package:solducci/features/life_os/domain/services/meta_entities.dart';
import 'package:solducci/features/life_os/presentation/widgets/meta_entity_access_row.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/presentation/widgets/entity_copy_modal.dart';
import 'package:solducci/features/life_os/presentation/widgets/life_os_role_style.dart';
import 'package:solducci/features/life_os/domain/capture/capture_reader.dart';
import 'package:solducci/features/life_os/domain/services/seed_capture_service.dart';
import 'package:solducci/features/life_os/presentation/widgets/symbol_input.dart';
import 'package:solducci/theme/app_theme.dart';

/// Unified Living Content Block Tile (matches the exact visual design of RecentSeedsSection / LifeEntityTile,
/// including 1st-level nested children when the block represents a sub-node with children).
/// Supports inline editing (View = Edit), direct navigation when linked to a child entity, and block deletion.
class LivingBlockCard extends StatefulWidget {
  final EntityBlock block;
  final LifeEntity? linkedEntity;
  final List<LifeEntity> children;

  /// Stores a change to the text; false keeps it open.
  final Future<bool> Function(SeedSubmission submission) onSave;
  final VoidCallback onDelete;
  final VoidCallback? onEntityReturned;

  /// The names for `@` and `<`, and whose block it is.
  final SymbolSource? source;
  final String ownerName;

  const LivingBlockCard({
    super.key,
    required this.block,
    this.linkedEntity,
    this.children = const [],
    required this.onSave,
    required this.onDelete,
    this.onEntityReturned,
    this.source,
    this.ownerName = 'questa entità',
  });

  @override
  State<LivingBlockCard> createState() => _LivingBlockCardState();
}

class _LivingBlockCardState extends State<LivingBlockCard> {
  /// What is being changed; null while reading.
  SymbolInput? _input;
  bool get _isEditing => _input != null;

  @override
  void dispose() {
    _input?.dispose();
    super.dispose();
  }

  void _edit() => setState(() => _input ??= SymbolInput.edit(
        widget.source,
        CaptureField.block,
        widget.block.content,
        blockId: widget.block.id,
      ));

  Future<void> _save() async {
    final input = _input!;
    final nothing = input.isUnchanged || input.text.text.trim().isEmpty;
    if (!nothing && !await input.send(widget.onSave)) return;
    if (mounted) _close();
  }

  void _close() {
    final input = _input;
    setState(() => _input = null);
    WidgetsBinding.instance.addPostFrameCallback((_) => input?.dispose());
  }

  /// The MetaEntità this block belongs to, if it is typed.
  MetaEntityKind? get _metaKind => switch (widget.block.kind) {
        BlockKind.question => MetaEntityKind.questions,
        BlockKind.decision => MetaEntityKind.decisions,
        BlockKind.source => MetaEntityKind.sources,
        BlockKind.text => null,
      };

  @override
  Widget build(BuildContext context) {
    final linked = widget.linkedEntity;
    final hasChildren = widget.children.isNotEmpty;
    final roleColor = linked != null
        ? LifeOsRoleStyle.roleColor(linked.semanticRole)
        : const Color(0xFF10B981);

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF18181B),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: _isEditing
              ? AppTheme.primary.withOpacity(0.55)
              : hasChildren
                  ? const Color(0xFF10B981).withOpacity(0.22)
                  : Colors.white.withOpacity(0.06),
        ),
      ),
      child: _isEditing
          ? Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SymbolField(
                    input: _input!,
                    targetName: widget.ownerName,
                    autofocus: true,
                    maxLines: null,
                    style: const TextStyle(color: Colors.white, fontSize: 14, height: 1.45),
                    decoration: const InputDecoration(
                      border: InputBorder.none,
                      isDense: true,
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: _close,
                        child: const Text('Annulla',
                            style: TextStyle(color: Colors.white54, fontSize: 12)),
                      ),
                      const SizedBox(width: 6),
                      ElevatedButton.icon(
                        icon: const Icon(Icons.check_rounded, size: 14, color: Colors.white),
                        label: const Text('Salva', style: TextStyle(fontSize: 12)),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.primary,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        ),
                        onPressed: _save,
                      ),
                    ],
                  ),
                ],
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: linked != null
                              ? () async {
                                  await context.push('/life_os/entity/${linked.id}', extra: linked);
                                  widget.onEntityReturned?.call();
                                }
                              : null,
                          onDoubleTap: _edit,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                if (linked != null && !linked.isSeed)
                                  Container(
                                    padding: const EdgeInsets.all(5),
                                    decoration: BoxDecoration(
                                      color: roleColor.withOpacity(0.16),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Icon(
                                      LifeOsRoleStyle.roleIcon(linked.semanticRole),
                                      color: roleColor,
                                      size: 13,
                                    ),
                                  )
                                else
                                  Container(
                                    width: 8,
                                    height: 8,
                                    decoration: BoxDecoration(
                                      color: roleColor,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                const SizedBox(width: 11),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          if (linked != null && !linked.isSeed)
                                            Container(
                                              padding: const EdgeInsets.symmetric(
                                                  horizontal: 5, vertical: 1),
                                              margin: const EdgeInsets.only(right: 6),
                                              decoration: BoxDecoration(
                                                color: roleColor.withOpacity(0.14),
                                                borderRadius: BorderRadius.circular(5),
                                              ),
                                              child: Text(
                                                LifeOsRoleStyle.roleLabel(linked.semanticRole),
                                                style: TextStyle(
                                                  color: roleColor,
                                                  fontSize: 9.5,
                                                  fontWeight: FontWeight.bold,
                                                ),
                                              ),
                                            ),
                                          if (_metaKind != null)
                                            Padding(
                                              key: Key('block_kind_${widget.block.kind.name}'),
                                              padding: const EdgeInsets.only(right: 6),
                                              child: SymbolBadge(MetaEntityStyle.symbol(_metaKind!)),
                                            ),
                                          Expanded(
                                            child: Text(
                                              widget.block.content,
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 14,
                                                fontWeight: FontWeight.w600,
                                                height: 1.35,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        LifeOsRoleStyle.formatRelativeDate(widget.block.createdAt),
                                        style: const TextStyle(color: Colors.white38, fontSize: 11),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      PopupMenuButton<String>(
                        icon: const Icon(Icons.more_vert_rounded, size: 18, color: Colors.white38),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                        color: const Color(0xFF222228),
                        onSelected: (val) async {
                          if (val == 'copy') {
                            if (widget.linkedEntity != null) {
                              await EntityCopyModal.show(
                                context,
                                entity: widget.linkedEntity!,
                                loadConnectionsIfEmpty: true,
                              );
                            } else {
                              await Clipboard.setData(ClipboardData(text: widget.block.content));
                              HapticFeedback.mediumImpact();
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('Contenuto copiato'),
                                    duration: Duration(seconds: 2),
                                  ),
                                );
                              }
                            }
                          } else if (val == 'edit') {
                            _edit();
                          } else if (val == 'delete') {
                            widget.onDelete();
                          }
                        },
                        itemBuilder: (context) => [
                          const PopupMenuItem(
                            value: 'copy',
                            child: Row(
                              children: [
                                Icon(Icons.copy_rounded, size: 15, color: Colors.white70),
                                SizedBox(width: 8),
                                Text('Copia contenuto',
                                    style: TextStyle(color: Colors.white, fontSize: 13)),
                              ],
                            ),
                          ),
                          const PopupMenuItem(
                            value: 'edit',
                            child: Text('Modifica blocco',
                                style: TextStyle(color: Colors.white70, fontSize: 13)),
                          ),
                          const PopupMenuItem(
                            value: 'delete',
                            child: Text('Elimina blocco',
                                style: TextStyle(color: Colors.redAccent, fontSize: 13)),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                // 1st-Level Nested Children inside Flusso Evolutivo (matching LifeEntityTile)
                if (hasChildren)
                  Container(
                    padding: const EdgeInsets.fromLTRB(16, 6, 12, 10),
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
                        ...widget.children.asMap().entries.map((entry) {
                          final idx = entry.key;
                          final child = entry.value;
                          final isLast = idx == widget.children.length - 1;
                          final childColor = LifeOsRoleStyle.roleColor(child.semanticRole);
                          return Padding(
                            padding: EdgeInsets.only(bottom: isLast ? 0 : 6),
                            child: IntrinsicHeight(
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  SizedBox(
                                    width: 14,
                                    child: Column(
                                      children: [
                                        Expanded(
                                          child: Container(
                                            width: 1.5,
                                            color: const Color(0xFF10B981).withOpacity(0.28),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: InkWell(
                                      onTap: () async {
                                        await context.push('/life_os/entity/${child.id}', extra: child);
                                        widget.onEntityReturned?.call();
                                      },
                                      borderRadius: BorderRadius.circular(10),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFF121216),
                                          borderRadius: BorderRadius.circular(10),
                                          border: Border.all(color: Colors.white.withOpacity(0.05)),
                                        ),
                                        child: Row(
                                          children: [
                                            if (child.isSeed)
                                              Container(
                                                width: 6,
                                                height: 6,
                                                decoration: const BoxDecoration(
                                                  color: Color(0xFF8B5CF6),
                                                  shape: BoxShape.circle,
                                                ),
                                              )
                                            else
                                              Icon(
                                                LifeOsRoleStyle.roleIcon(child.semanticRole),
                                                size: 12,
                                                color: childColor,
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
                                            const SizedBox(width: 4),
                                            const Icon(Icons.chevron_right_rounded,
                                                color: Colors.white24, size: 15),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        }),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}
