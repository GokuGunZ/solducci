import 'package:solducci/features/life_os/domain/models/models.dart';

/// Where a dragged thought would land in a [FlowTree].
class FlowPlace {
  final String parentId;

  /// The sibling it goes before; null to be the last child of [parentId].
  final String? beforeId;

  /// Depth it would have (0 = directly in the root).
  final int depth;

  /// Whether it was dropped onto its parent rather than between two rows.
  final bool inside;

  /// Between two rows: the row to draw the insertion line above, null for the
  /// end of the list.
  final String? lineBeforeId;

  const FlowPlace({
    required this.parentId,
    required this.beforeId,
    required this.depth,
    this.inside = false,
    this.lineBeforeId,
  });

  @override
  bool operator ==(Object other) =>
      other is FlowPlace &&
      other.parentId == parentId &&
      other.beforeId == beforeId &&
      other.depth == depth &&
      other.inside == inside &&
      other.lineBeforeId == lineBeforeId;

  @override
  int get hashCode => Object.hash(parentId, beforeId, depth, inside, lineBeforeId);
}

typedef FlowRow = ({String id, int depth});

/// The thoughts of a "Flusso del Seme" as a tree of ids. Pure and immutable.
///
/// Moving a thought changes only its own parent: what it contains follows it.
class FlowTree {
  final String rootId;

  /// Every thought; siblings are shown in this order.
  final List<String> order;

  /// childId → parentId. A thought without one belongs to the root.
  final Map<String, String> parents;

  const FlowTree({required this.rootId, required this.order, required this.parents});

  String parentOf(String id) => parents[id] ?? rootId;

  List<String> childrenOf(String parentId) => [
        for (final id in order)
          if (parentOf(id) == parentId) id,
      ];

  /// Every thought at any depth, each followed by what it contains.
  List<FlowRow> get rows {
    final children = <String, List<String>>{};
    for (final id in order) {
      children.putIfAbsent(parentOf(id), () => []).add(id);
    }
    final result = <FlowRow>[];
    void visit(String parentId, int depth) {
      for (final id in children[parentId] ?? const <String>[]) {
        result.add((id: id, depth: depth));
        visit(id, depth + 1);
      }
    }

    visit(rootId, 0);
    return result;
  }

  int depthOf(String id) {
    var depth = 0;
    for (var p = parentOf(id); p != rootId; p = parentOf(p)) {
      depth++;
    }
    return depth;
  }

  /// [id] and everything it contains.
  Set<String> subtreeOf(String id) {
    final result = {id};
    for (final row in rows) {
      if (result.contains(parentOf(row.id))) result.add(row.id);
    }
    return result;
  }

  /// The sibling after [id], null when it is the last.
  String? nextSiblingOf(String id) {
    final siblings = childrenOf(parentOf(id));
    final next = siblings.indexOf(id) + 1;
    return next < siblings.length ? siblings[next] : null;
  }

  /// As the last child of [parentId]; null inside itself or its own content.
  FlowPlace? inside(String dragged, String parentId) {
    if (subtreeOf(dragged).contains(parentId)) return null;
    return FlowPlace(
      parentId: parentId,
      beforeId: null,
      depth: parentId == rootId ? 0 : depthOf(parentId) + 1,
      inside: true,
    );
  }

  /// Between two rows, above [nextId] (null: after the last one), as close to
  /// depth [wanted] as the rows around it allow.
  FlowPlace gap(String dragged, String? nextId, int wanted) {
    final moving = subtreeOf(dragged);
    final others = rows.where((r) => !moving.contains(r.id)).toList();
    final found = nextId == null ? -1 : others.indexWhere((r) => r.id == nextId);
    final index = found == -1 ? others.length : found;
    final next = index < others.length ? others[index] : null;
    final previous = index > 0 ? others[index - 1] : null;

    final depth = wanted.clamp(next?.depth ?? 0, previous == null ? 0 : previous.depth + 1);
    var parentId = rootId;
    if (depth > 0) {
      parentId = previous!.id;
      for (var d = previous.depth; d >= depth; d--) {
        parentId = parentOf(parentId);
      }
    }
    return FlowPlace(
      parentId: parentId,
      beforeId: next != null && next.depth == depth ? next.id : null,
      depth: depth,
      lineBeforeId: next?.id,
    );
  }

  /// Same spot, another depth: deeper goes into the sibling above, shallower
  /// goes out, right after the thought that contained it.
  FlowPlace shift(String dragged, int wanted) {
    final depth = depthOf(dragged);
    if (wanted < depth) {
      var container = dragged;
      for (var d = depth; d > wanted && d > 0; d--) {
        container = parentOf(container);
      }
      return FlowPlace(
        parentId: parentOf(container),
        beforeId: nextSiblingOf(container),
        depth: depthOf(container),
        lineBeforeId: _rowAfter(container),
      );
    }
    return gap(dragged, _rowAfter(dragged), wanted);
  }

  /// The first row that is not part of [id].
  String? _rowAfter(String id) {
    final all = rows;
    final own = subtreeOf(id);
    final end = all.lastIndexWhere((r) => own.contains(r.id)) + 1;
    return end < all.length ? all[end].id : null;
  }

  /// Whether [dragged] is already there.
  bool isAt(String dragged, FlowPlace place) =>
      parentOf(dragged) == place.parentId &&
      (place.beforeId == dragged || nextSiblingOf(dragged) == place.beforeId);

  /// Whether [dragged] inside [parentId] would end up containing itself, also
  /// through the further parents ([others], by child id) given by mentions.
  bool wouldLoop(String dragged, String parentId, Map<String, List<String>> others) {
    final seen = <String>{};
    final pending = [parentId];
    while (pending.isNotEmpty) {
      final id = pending.removeLast();
      if (id == dragged) return true;
      if (id == rootId || !seen.add(id)) continue;
      pending.addAll([if (parents[id] case final parent?) parent, ...?others[id]]);
    }
    return false;
  }

  FlowTree move(String dragged, FlowPlace place) {
    final next = order.where((id) => id != dragged).toList();
    final before = place.beforeId;
    next.insert(before == null ? next.length : next.indexOf(before), dragged);
    return FlowTree(
      rootId: rootId,
      order: next,
      parents: {...parents, dragged: place.parentId},
    );
  }
}

/// The living blocks of a parent, kept in step with the order of its children.
extension FlowChildBlocks on LifeEntity {
  EntityBlock? childBlock(String childId) =>
      blocks.where((b) => b.linkedEntityId == childId).firstOrNull;

  LifeEntity withoutChildBlock(String childId) {
    if (childBlock(childId) == null) return this;
    return _withBlocks(blocks.where((b) => b.linkedEntityId != childId).toList());
  }

  /// With [block] added if missing, and the blocks of [siblings], the ids of the
  /// children in order, following that order. Every other block keeps its place.
  LifeEntity withChildBlockPlaced(EntityBlock block, List<String> siblings) {
    final childId = block.linkedEntityId!;
    final next = blocks.where((b) => b.linkedEntityId != childId).toList();
    final following = siblings.skip(siblings.indexOf(childId) + 1).toSet();
    final index = next.indexWhere((b) => following.contains(b.linkedEntityId));
    next.insert(index == -1 ? next.length : index, block);

    // Siblings share out the places they already have, in their order
    final ordered = [
      for (final id in siblings) ...next.where((b) => b.linkedEntityId == id),
    ].iterator;
    final known = siblings.toSet();
    return _withBlocks([
      for (final b in next)
        if (known.contains(b.linkedEntityId) && ordered.moveNext()) ordered.current else b,
    ]);
  }

  LifeEntity _withBlocks(List<EntityBlock> next) => copyWith(
        blocks: [for (final (i, b) in next.indexed) b.copyWith(position: i)],
        updatedAt: DateTime.now(),
      );
}
