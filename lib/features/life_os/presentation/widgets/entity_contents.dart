import 'package:flutter/material.dart';
import 'package:solducci/features/life_os/domain/capture/capture_plan.dart';
import 'package:solducci/features/life_os/domain/capture/tag_resolver.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/domain/services/meta_entities.dart';
import 'package:solducci/features/life_os/presentation/widgets/life_os_role_style.dart';
import 'package:solducci/features/life_os/presentation/widgets/life_os_symbol.dart';
import 'package:solducci/features/life_os/presentation/widgets/meta_entity_access_row.dart';
import 'package:solducci/features/life_os/presentation/widgets/meta_item.dart';

/// What [entity] has inside, to be read in a card: posture, collection and
/// properties as chips, then texts, questions, decisions, sources and tasks.
/// Its children are not among them. Nothing at all for an entity with a title only.
class EntityContents extends StatefulWidget {
  final LifeEntity entity;
  final List<EntityTaskItem> tasks;
  final LifeEntity? collection;

  /// Items just added: when not everything fits, these are the ones to see.
  final Set<String> latest;

  /// How many items to show without "Mostra tutto".
  final int maxItems;
  final double fontSize;
  final void Function(MetaEntityItem item) onOpen;

  const EntityContents({
    super.key,
    required this.entity,
    required this.onOpen,
    this.tasks = const [],
    this.collection,
    this.latest = const {},
    this.maxItems = 8,
    this.fontSize = 13.5,
  });

  @override
  State<EntityContents> createState() => _EntityContentsState();
}

class _EntityContentsState extends State<EntityContents> {
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final chips = _chips();
    final blocks = widget.entity.blocks
        .where((b) => b.linkedEntityId == null || b.kind != BlockKind.text)
        .toList()
      ..sort((a, b) => a.position.compareTo(b.position));
    final items = <({String id, Widget widget})>[
      for (final block in blocks) (id: block.id, widget: _buildBlock(block)),
      for (final (:task, :depth) in EntityTaskItem.asTree(widget.tasks))
        (id: task.id, widget: _buildTask(task, depth)),
    ];
    if (chips.isEmpty && items.isEmpty) return const SizedBox.shrink();
    final latest = [for (final i in items) if (widget.latest.contains(i.id)) i];
    final short = items.length <= widget.maxItems
        ? items
        : (latest.isEmpty ? items : latest).take(widget.maxItems).toList();
    return Column(
      key: Key('entity_contents_${widget.entity.id}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (chips.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 2),
            child: Wrap(spacing: 6, runSpacing: 6, children: chips),
          ),
        for (final item in _all ? items : short) item.widget,
        if (short.length < items.length)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              key: Key('entity_contents_more_${widget.entity.id}'),
              onPressed: () => setState(() => _all = !_all),
              style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 4)),
              child: Text(
                _all ? 'Mostra meno' : 'Mostra tutto (${items.length})',
                style: const TextStyle(color: Colors.white70, fontSize: 12),
              ),
            ),
          ),
      ],
    );
  }

  List<Widget> _chips() {
    final entity = widget.entity;
    final mode = entity.currentMode;
    return [
      // Everything starts in exploration: said of a bare seed it is only noise
      if (mode != null && (mode != OperationMode.exploration || !entity.isSeed))
        SymbolChip(symbol: LifeOsSymbol.posture, text: ' ${LifeOsRoleStyle.modeLabel(mode)}'),
      if (widget.collection case final collection?)
        SymbolChip(symbol: LifeOsSymbol.collection, text: ' ${collection.title}'),
      if (entity.lifecycleState != LifecycleState.active)
        SymbolChip(
          symbol: LifeOsSymbol.property,
          text: switch (entity.lifecycleState) {
            LifecycleState.active => 'In corso',
            LifecycleState.paused => 'In pausa',
            LifecycleState.completed => 'Concluso',
            LifecycleState.archived => 'Archiviato',
          },
        ),
      for (final property in entity.properties)
        if (property.type != PropertyType.list) ..._propertyChips(property),
    ];
  }

  Iterable<Widget> _propertyChips(EntityProperty property) {
    final symbol = symbolOfProperty(property);
    if (property.key == TagResolver.labelsKey) {
      return [
        for (final label in property.displayValue.split(','))
          if (label.trim().isNotEmpty) SymbolChip(symbol: symbol, text: label.trim()),
      ];
    }
    final date = property.type == PropertyType.date ? property.asDate : null;
    final value =
        date == null ? property.displayValue : '${date.day}/${date.month}/${date.year}';
    if (value.isEmpty) return const [];
    if (date != null && property.key == CapturePlan.deadlineKey) {
      return [SymbolChip(symbol: symbol, text: ' entro il $value')];
    }
    return [
      SymbolChip(
        symbol: symbol,
        text: symbol == LifeOsSymbol.progress ? value : '${property.label}: $value',
      ),
    ];
  }

  Widget _buildBlock(EntityBlock block) {
    final kind = metaKindOf(block);
    return _item(
      block.id,
      kind,
      MetaBlockBody(block, fontSize: widget.fontSize),
    );
  }

  Widget _buildTask(EntityTaskItem task, int depth) => Padding(
        padding: EdgeInsets.only(left: MetaTaskText.indentOf(depth)),
        child: _item(
          task.id,
          MetaEntityKind.tasks,
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SymbolBadge(MetaEntityStyle.symbol(MetaEntityKind.tasks), glyph: task.isDone ? '[x]' : null),
              const SizedBox(width: 8),
              Expanded(child: MetaTaskText(task, fontSize: widget.fontSize)),
            ],
          ),
        ),
      );

  Widget _item(String id, MetaEntityKind? kind, Widget child) {
    final padded = Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: child);
    if (kind == null) return KeyedSubtree(key: Key('entity_item_$id'), child: padded);
    return Semantics(
      button: true,
      child: InkWell(
        key: Key('entity_item_$id'),
        borderRadius: BorderRadius.circular(8),
        onTap: () => widget.onOpen((kind: kind, id: id)),
        child: padded,
      ),
    );
  }
}
