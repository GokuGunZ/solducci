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
///
/// What was just [added] stands in a frame of its own that says so. When the
/// entity was there before ([wasThere]), what it already had is only counted,
/// until asked for.
class EntityContents extends StatefulWidget {
  final LifeEntity entity;
  final List<EntityTaskItem> tasks;
  final LifeEntity? collection;

  /// Ids of the blocks and tasks just added.
  final Set<String> added;

  /// The entity before anything was added: its properties that changed since
  /// are new too, and so is its [collection] when [isNewCollection].
  final LifeEntity? before;
  final bool isNewCollection;
  final bool wasThere;

  /// Children shown elsewhere, not to be counted among what was there.
  final Set<String> shownChildren;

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
    this.added = const {},
    this.before,
    this.isNewCollection = false,
    this.wasThere = false,
    this.shownChildren = const {},
    this.maxItems = 8,
    this.fontSize = 13.5,
  });

  @override
  State<EntityContents> createState() => _EntityContentsState();
}

typedef _Item = ({String id, Widget widget});

class _EntityContentsState extends State<EntityContents> {
  bool _allOld = false;
  bool _allNew = false;
  bool _showOld = false;

  @override
  Widget build(BuildContext context) {
    final chips = _chips(widget.entity, widget.collection);
    final before = widget.before;
    final known = before == null
        ? null
        : {for (final c in _chips(before, widget.isNewCollection ? null : widget.collection)) _wordsOf(c)};
    final newChips = known == null
        ? const <SymbolChip>[]
        : [for (final c in chips) if (!known.contains(_wordsOf(c))) c];
    final oldChips = [for (final c in chips) if (!newChips.contains(c)) c];

    final blocks = [...widget.entity.blocks]..sort((a, b) => a.position.compareTo(b.position));
    List<_Item> itemsOf(bool isNew) => [
          for (final block in blocks)
            if (block.linkedEntityId == null || block.kind != BlockKind.text)
              if (widget.added.contains(block.id) == isNew)
                (id: block.id, widget: _buildBlock(block)),
          for (final (:task, :depth) in EntityTaskItem.asTree([
            for (final t in widget.tasks)
              if (widget.added.contains(t.id) == isNew) t,
          ]))
            (id: task.id, widget: _buildTask(task, depth)),
        ];
    final fresh = itemsOf(true);
    final old = itemsOf(false);
    if (chips.isEmpty && fresh.isEmpty && old.isEmpty) return const SizedBox.shrink();

    final hasNew = fresh.isNotEmpty || newChips.isNotEmpty;
    final children = widget.wasThere && hasNew
        ? [
            for (final b in blocks)
              if (b.linkedEntityId != null &&
                  b.kind == BlockKind.text &&
                  !widget.shownChildren.contains(b.linkedEntityId))
                _buildChild(b),
          ]
        : const <Widget>[];
    final others = old.length + children.length;
    final oldParts = [
      if (oldChips.isNotEmpty) _buildChips(oldChips),
      ..._capped(old, _allOld, 'entity_contents_more', () => _allOld = !_allOld),
      ...children,
    ];
    return Column(
      key: Key('entity_contents_${widget.entity.id}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!widget.wasThere || !hasNew) ...oldParts,
        if (hasNew) _buildAdded(newChips, fresh),
        if (widget.wasThere && hasNew && oldParts.isNotEmpty) ...[
          _buildOldToggle(others),
          // It gives way to what is new, but it can still be read
          if (_showOld)
            Opacity(
              opacity: 0.65,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: oldParts),
            ),
        ],
      ],
    );
  }

  /// In a frame, under words that say it: the color alone would not.
  Widget _buildAdded(List<SymbolChip> chips, List<_Item> items) {
    final count = items.length + chips.length;
    return Container(
      key: Key('entity_added_${widget.entity.id}'),
      margin: const EdgeInsets.only(top: 8, bottom: 2),
      padding: const EdgeInsets.fromLTRB(10, 7, 10, 5),
      decoration: BoxDecoration(
        color: _addedColor.withOpacity(0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _addedColor.withOpacity(0.7), width: 1.2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.add_circle_rounded, size: 14, color: _addedColor),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  count == 1 ? 'Appena aggiunto' : 'Appena aggiunti ($count)',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: _addedColor,
                    fontSize: 11.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          if (chips.isNotEmpty) _buildChips(chips),
          ..._capped(items, _allNew, 'entity_added_more', () => _allNew = !_allNew, last: true),
        ],
      ),
    );
  }

  static const _addedColor = Color(0xFFA78BFA);

  Widget _buildOldToggle(int others) => Semantics(
        button: true,
        expanded: _showOld,
        child: InkWell(
          key: Key('entity_existing_${widget.entity.id}'),
          borderRadius: BorderRadius.circular(8),
          onTap: () => setState(() => _showOld = !_showOld),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 2),
            child: Row(
              children: [
                Icon(
                  _showOld ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                  size: 18,
                  color: Colors.white60,
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    switch (others) {
                      0 => 'Le proprietà che aveva già',
                      1 => 'Un altro elemento che c\'era già',
                      _ => 'Altri $others elementi che c\'erano già',
                    },
                    style: const TextStyle(color: Colors.white70, fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
        ),
      );

  Widget _buildChips(List<Widget> chips) => Padding(
        padding: const EdgeInsets.only(top: 8, bottom: 2),
        child: Wrap(spacing: 6, runSpacing: 6, children: chips),
      );

  /// The first of [items], or the [last] ones, until all are asked for.
  List<Widget> _capped(
    List<_Item> items,
    bool all,
    String key,
    VoidCallback toggle, {
    bool last = false,
  }) {
    final extra = items.length - widget.maxItems;
    final shown = all || extra <= 0
        ? items
        : (last ? items.skip(extra) : items.take(widget.maxItems)).toList();
    return [
      for (final item in shown) item.widget,
      if (extra > 0)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            key: Key('${key}_${widget.entity.id}'),
            onPressed: () => setState(toggle),
            style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 4)),
            child: Text(
              all ? 'Mostra meno' : 'Mostra tutto (${items.length})',
              style: const TextStyle(color: Colors.white70, fontSize: 12),
            ),
          ),
        ),
    ];
  }

  Widget _buildChild(EntityBlock block) => Padding(
        key: Key('entity_child_${block.linkedEntityId}'),
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            const Icon(Icons.subdirectory_arrow_right_rounded, size: 16, color: Colors.white60),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                block.content,
                style: TextStyle(color: Colors.white, fontSize: widget.fontSize),
              ),
            ),
          ],
        ),
      );

  static (LifeOsSymbol, String) _wordsOf(SymbolChip chip) => (chip.symbol, chip.text);

  static List<SymbolChip> _chips(LifeEntity entity, LifeEntity? home) {
    final mode = entity.currentMode;
    return [
      // Everything starts in exploration: said of a bare seed it is only noise
      if (mode != null && (mode != OperationMode.exploration || !entity.isSeed))
        SymbolChip(symbol: LifeOsSymbol.posture, text: ' ${LifeOsRoleStyle.modeLabel(mode)}'),
      if (home case final collection?)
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

  static Iterable<SymbolChip> _propertyChips(EntityProperty property) {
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
