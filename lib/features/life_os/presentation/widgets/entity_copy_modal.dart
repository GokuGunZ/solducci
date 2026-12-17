import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:solducci/core/di/service_locator.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/domain/repositories/repositories.dart';
import 'package:solducci/features/life_os/domain/services/entity_export_formatter.dart';
import 'package:solducci/features/life_os/presentation/controllers/entity_vitrine_state.dart';
import 'package:solducci/theme/app_theme.dart';

/// Format-selector modal with a live preview slider (JSON / YAML / Markdown / Testo),
/// "Copia contenuto", and "Selezione avanzata" opening a dedicated granular picker.
class EntityCopyModal extends StatefulWidget {
  final LifeEntity entity;
  final List<ConnectedEntityItem> initialConnections;
  final bool loadConnectionsIfEmpty;

  const EntityCopyModal({
    super.key,
    required this.entity,
    this.initialConnections = const [],
    this.loadConnectionsIfEmpty = false,
  });

  static Future<void> show(
    BuildContext context, {
    required LifeEntity entity,
    List<ConnectedEntityItem> connections = const [],
    bool loadConnectionsIfEmpty = false,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => EntityCopyModal(
        entity: entity,
        initialConnections: connections,
        loadConnectionsIfEmpty: loadConnectionsIfEmpty,
      ),
    );
  }

  @override
  State<EntityCopyModal> createState() => _EntityCopyModalState();
}

class _EntityCopyModalState extends State<EntityCopyModal> {
  static const _formats = EntityExportFormat.values;

  late final PageController _pageController;
  int _formatIndex = 0;
  EntityExportSelection _selection = const EntityExportSelection();
  late List<ConnectedEntityItem> _connections;

  @override
  void initState() {
    super.initState();
    _pageController = PageController(initialPage: 0);
    _connections = widget.initialConnections;
    if (widget.loadConnectionsIfEmpty && _connections.isEmpty) {
      _loadConnections();
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _loadConnections() async {
    if (!getIt.isRegistered<EntityRelationRepository>() ||
        !getIt.isRegistered<LifeEntityRepository>()) {
      return;
    }
    try {
      final relRepo = getIt<EntityRelationRepository>();
      final entRepo = getIt<LifeEntityRepository>();
      final outgoing = await relRepo.getRelationsForSource(widget.entity.id);
      final incoming =
          await relRepo.getRelationsForTarget(widget.entity.id, TargetType.entity);

      final items = <ConnectedEntityItem>[];
      final seen = <String>{};
      for (final rel in outgoing) {
        if (rel.targetType != TargetType.entity) continue;
        if (!seen.add('${rel.id}:out')) continue;
        final target = await entRepo.getEntityById(rel.targetId);
        if (target != null) {
          items.add(ConnectedEntityItem(entity: target, relation: rel, isOutgoing: true));
        }
      }
      for (final rel in incoming) {
        if (!seen.add('${rel.id}:in')) continue;
        final source = await entRepo.getEntityById(rel.sourceId);
        if (source != null) {
          items.add(ConnectedEntityItem(entity: source, relation: rel, isOutgoing: false));
        }
      }
      if (mounted && items.isNotEmpty) {
        setState(() => _connections = items);
      }
    } catch (_) {}
  }

  EntityExportFormat get _currentFormat => _formats[_formatIndex];

  String _previewFor(EntityExportFormat format) => EntityExportFormatter.format(
        widget.entity,
        format: format,
        selection: _selection,
        connections: _connections,
      );

  Future<void> _copyAndClose() async {
    final text = _previewFor(_currentFormat);
    await Clipboard.setData(ClipboardData(text: text));
    HapticFeedback.mediumImpact();
    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    Navigator.of(context).pop();
    messenger?.showSnackBar(
      SnackBar(
        content: Text('Contenuto copiato (${_currentFormat.label})'),
        backgroundColor: AppTheme.success,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _openAdvancedSelection() async {
    final updated = await showModalBottomSheet<EntityExportSelection>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _AdvancedSelectionModal(
        entity: widget.entity,
        connections: _connections,
        initialSelection: _selection,
      ),
    );
    if (updated != null && mounted) {
      setState(() => _selection = updated);
    }
  }

  void _selectFormat(int index) {
    HapticFeedback.selectionClick();
    setState(() => _formatIndex = index);
    _pageController.animateToPage(
      index,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final maxH = MediaQuery.sizeOf(context).height * 0.82;
    return Container(
      constraints: BoxConstraints(maxHeight: maxH),
      decoration: const BoxDecoration(
        color: Color(0xFF141418),
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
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
              Row(
                children: [
                  const Icon(Icons.copy_all_rounded, color: AppTheme.primary, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Copia "${widget.entity.title}"',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // Format selector pills (synced with preview PageView slider)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (int i = 0; i < _formats.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          key: Key('copy_format_${_formats[i].name}'),
                          label: Text(_formats[i].label),
                          selected: _formatIndex == i,
                          onSelected: (_) => _selectFormat(i),
                          selectedColor: AppTheme.primary.withOpacity(0.24),
                          backgroundColor: const Color(0xFF1C1C22),
                          labelStyle: TextStyle(
                            color: _formatIndex == i ? AppTheme.primary : Colors.white70,
                            fontSize: 12.5,
                            fontWeight:
                                _formatIndex == i ? FontWeight.bold : FontWeight.w500,
                          ),
                          side: BorderSide(
                            color: _formatIndex == i
                                ? AppTheme.primary.withOpacity(0.6)
                                : Colors.white12,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 10),

              // Preview Slider
              Flexible(
                child: Container(
                  constraints: const BoxConstraints(minHeight: 180, maxHeight: 340),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0D0D11),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: Colors.white12),
                  ),
                  child: PageView.builder(
                    controller: _pageController,
                    itemCount: _formats.length,
                    onPageChanged: (idx) => setState(() => _formatIndex = idx),
                    itemBuilder: (context, idx) {
                      final formatted = _previewFor(_formats[idx]);
                      return SingleChildScrollView(
                        padding: const EdgeInsets.all(14),
                        child: SelectableText(
                          formatted,
                          key: Key('copy_preview_${_formats[idx].name}'),
                          style: const TextStyle(
                            color: Colors.white70,
                            fontFamily: 'monospace',
                            fontSize: 12,
                            height: 1.45,
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // Bottom Actions: Selezione avanzata + Copia contenuto
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const Key('entity_copy_advanced_btn'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white70,
                        side: const BorderSide(color: Colors.white24),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: _openAdvancedSelection,
                      icon: const Icon(Icons.tune_rounded, size: 18),
                      label: const Text('Selezione avanzata'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      key: const Key('entity_copy_confirm_btn'),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppTheme.primary,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: _copyAndClose,
                      icon: const Icon(Icons.copy_rounded, size: 18),
                      label: const Text('Copia contenuto'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AdvancedSelectionModal extends StatefulWidget {
  final LifeEntity entity;
  final List<ConnectedEntityItem> connections;
  final EntityExportSelection initialSelection;

  const _AdvancedSelectionModal({
    required this.entity,
    required this.connections,
    required this.initialSelection,
  });

  @override
  State<_AdvancedSelectionModal> createState() => _AdvancedSelectionModalState();
}

class _AdvancedSelectionModalState extends State<_AdvancedSelectionModal> {
  late EntityExportSelection _sel;
  late Set<String> _propKeys;
  late Set<String> _blockIds;
  late Set<String> _connIds;

  @override
  void initState() {
    super.initState();
    _sel = widget.initialSelection;
    _propKeys = _sel.selectedPropertyKeys ??
        widget.entity.properties.map((p) => p.key).toSet();
    _blockIds =
        _sel.selectedBlockIds ?? widget.entity.blocks.map((b) => b.id).toSet();
    _connIds = _sel.selectedConnectionIds ??
        widget.connections.map((c) => c.entity.id).toSet();
  }

  void _apply() {
    Navigator.of(context).pop(
      _sel.copyWith(
        selectedPropertyKeys: () => Set<String>.from(_propKeys),
        selectedBlockIds: () => Set<String>.from(_blockIds),
        selectedConnectionIds: () => Set<String>.from(_connIds),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final maxH = MediaQuery.sizeOf(context).height * 0.85;
    return Container(
      key: const Key('entity_advanced_selection_modal'),
      constraints: BoxConstraints(maxHeight: maxH),
      decoration: const BoxDecoration(
        color: Color(0xFF16161C),
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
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
              const SizedBox(height: 12),
              const Text(
                'Selezione avanzata',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Scegli quali proprietà, blocchi, collegamenti o schema includere.',
                style: TextStyle(color: Colors.white54, fontSize: 12),
              ),
              const SizedBox(height: 12),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    SwitchListTile.adaptive(
                      title: const Text('Metadati (Natura, Stato, Date)',
                          style: TextStyle(color: Colors.white, fontSize: 14)),
                      value: _sel.includeMetadata,
                      activeColor: AppTheme.primary,
                      onChanged: (v) =>
                          setState(() => _sel = _sel.copyWith(includeMetadata: v)),
                    ),
                    SwitchListTile.adaptive(
                      title: const Text('Descrizione',
                          style: TextStyle(color: Colors.white, fontSize: 14)),
                      value: _sel.includeDescription,
                      activeColor: AppTheme.primary,
                      onChanged: (v) => setState(
                          () => _sel = _sel.copyWith(includeDescription: v)),
                    ),
                    SwitchListTile.adaptive(
                      key: const Key('advanced_toggle_schema'),
                      title: const Text('Schema / Tipi struttura',
                          style: TextStyle(color: Colors.white, fontSize: 14)),
                      value: _sel.includeSchema,
                      activeColor: AppTheme.primary,
                      onChanged: (v) =>
                          setState(() => _sel = _sel.copyWith(includeSchema: v)),
                    ),
                    if (widget.entity.properties.isNotEmpty) ...[
                      SwitchListTile.adaptive(
                        title: Text(
                            'Proprietà (${_propKeys.length}/${widget.entity.properties.length})',
                            style: const TextStyle(color: Colors.white, fontSize: 14)),
                        value: _sel.includeProperties,
                        activeColor: AppTheme.primary,
                        onChanged: (v) => setState(
                            () => _sel = _sel.copyWith(includeProperties: v)),
                      ),
                      if (_sel.includeProperties)
                        for (final prop in widget.entity.properties)
                          CheckboxListTile(
                            dense: true,
                            contentPadding: const EdgeInsets.only(left: 28, right: 8),
                            title: Text(prop.label,
                                style: const TextStyle(
                                    color: Colors.white70, fontSize: 13)),
                            subtitle: Text(prop.type.name,
                                style: const TextStyle(
                                    color: Colors.white38, fontSize: 11)),
                            value: _propKeys.contains(prop.key),
                            activeColor: AppTheme.primary,
                            onChanged: (checked) => setState(() {
                              if (checked == true) {
                                _propKeys.add(prop.key);
                              } else {
                                _propKeys.remove(prop.key);
                              }
                            }),
                          ),
                    ],
                    if (widget.entity.blocks.isNotEmpty) ...[
                      SwitchListTile.adaptive(
                        title: Text(
                            'Flusso evolutivo (${_blockIds.length}/${widget.entity.blocks.length})',
                            style: const TextStyle(color: Colors.white, fontSize: 14)),
                        value: _sel.includeBlocks,
                        activeColor: AppTheme.primary,
                        onChanged: (v) =>
                            setState(() => _sel = _sel.copyWith(includeBlocks: v)),
                      ),
                      if (_sel.includeBlocks)
                        for (final block in widget.entity.blocks)
                          CheckboxListTile(
                            dense: true,
                            contentPadding: const EdgeInsets.only(left: 28, right: 8),
                            title: Text(
                              block.content,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  color: Colors.white70, fontSize: 13),
                            ),
                            value: _blockIds.contains(block.id),
                            activeColor: AppTheme.primary,
                            onChanged: (checked) => setState(() {
                              if (checked == true) {
                                _blockIds.add(block.id);
                              } else {
                                _blockIds.remove(block.id);
                              }
                            }),
                          ),
                    ],
                    if (widget.connections.isNotEmpty) ...[
                      SwitchListTile.adaptive(
                        title: Text(
                            'Collegamenti (${_connIds.length}/${widget.connections.length})',
                            style: const TextStyle(color: Colors.white, fontSize: 14)),
                        value: _sel.includeConnections,
                        activeColor: AppTheme.primary,
                        onChanged: (v) => setState(
                            () => _sel = _sel.copyWith(includeConnections: v)),
                      ),
                      if (_sel.includeConnections)
                        for (final conn in widget.connections)
                          CheckboxListTile(
                            dense: true,
                            contentPadding: const EdgeInsets.only(left: 28, right: 8),
                            title: Text(conn.entity.title,
                                style: const TextStyle(
                                    color: Colors.white70, fontSize: 13)),
                            subtitle: Text(
                              conn.relation.metadata['property_label'] as String? ??
                                  conn.relation.relationType.value,
                              style: const TextStyle(
                                  color: Colors.white38, fontSize: 11),
                            ),
                            value: _connIds.contains(conn.entity.id),
                            activeColor: AppTheme.primary,
                            onChanged: (checked) => setState(() {
                              if (checked == true) {
                                _connIds.add(conn.entity.id);
                              } else {
                                _connIds.remove(conn.entity.id);
                              }
                            }),
                          ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 12),
              FilledButton(
                key: const Key('entity_advanced_apply_btn'),
                style: FilledButton.styleFrom(
                  backgroundColor: AppTheme.primary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: _apply,
                child: const Text('Applica selezione'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
