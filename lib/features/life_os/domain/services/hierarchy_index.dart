import 'package:solducci/features/life_os/domain/models/models.dart';

/// Who is "part of" whom, built from every `partOf` edge between entities.
///
/// Pure and immutable: it reads relations and answers questions, it never
/// writes. An entity can have more than one parent; the *primary* parent is the
/// one shown when a single path is needed (the most recently created edge,
/// which is what the lists showed before more parents were supported).
class HierarchyIndex {
  /// childId → parent ids, primary parent first, without repeats.
  final Map<String, List<String>> _parentsByChild;

  const HierarchyIndex._(this._parentsByChild);

  static const HierarchyIndex empty = HierarchyIndex._({});

  /// Builds the index from any relations; only `partOf` edges towards an
  /// entity count (or the given [types], e.g. `partOf` and `memberOf` for
  /// "contained in" questions such as cycle checks). Self-edges are ignored.
  factory HierarchyIndex.fromRelations(
    Iterable<EntityRelation> relations, {
    Set<RelationType> types = const {RelationType.partOf},
  }) {
    final edges = relations
        .where((r) =>
            types.contains(r.relationType) &&
            r.targetType == TargetType.entity &&
            r.sourceId != r.targetId)
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final parents = <String, List<String>>{};
    for (final edge in edges) {
      final list = parents.putIfAbsent(edge.sourceId, () => []);
      if (!list.contains(edge.targetId)) list.add(edge.targetId);
    }
    return HierarchyIndex._(parents);
  }

  /// Builds the index from an explicit map (primary parent first).
  factory HierarchyIndex.fromParents(Map<String, List<String>> parentsByChild) {
    final clean = <String, List<String>>{};
    parentsByChild.forEach((child, parents) {
      final list = <String>[];
      for (final p in parents) {
        if (p != child && !list.contains(p)) list.add(p);
      }
      if (list.isNotEmpty) clean[child] = list;
    });
    return HierarchyIndex._(clean);
  }

  /// All parents of [childId], primary first.
  List<String> parentsOf(String childId) => _parentsByChild[childId] ?? const [];

  String? primaryParentOf(String childId) {
    final parents = _parentsByChild[childId];
    return parents == null || parents.isEmpty ? null : parents.first;
  }

  /// childId → primary parent id, for views that show a single path.
  Map<String, String> get primaryParents => {
        for (final entry in _parentsByChild.entries)
          if (entry.value.isNotEmpty) entry.key: entry.value.first,
      };

  /// childId → every parent id, primary first.
  Map<String, List<String>> get allParents => {
        for (final entry in _parentsByChild.entries) entry.key: List.unmodifiable(entry.value),
      };

  /// Ids of the direct children of [parentId], in no particular order.
  List<String> childrenOf(String parentId) => [
        for (final entry in _parentsByChild.entries)
          if (entry.value.contains(parentId)) entry.key,
      ];

  /// True when [childId] would become its own ancestor if it were made
  /// `partOf` [parentId] (including the case `childId == parentId`).
  bool wouldCreateCycle({required String childId, required String parentId}) {
    if (childId == parentId) return true;
    return _ancestorsOf(parentId).contains(childId);
  }

  /// Every ancestor of [id] (parents, their parents, ...), cycles tolerated.
  Set<String> ancestorsOf(String id) => _ancestorsOf(id);

  Set<String> _ancestorsOf(String id) {
    final seen = <String>{};
    final stack = <String>[...parentsOf(id)];
    while (stack.isNotEmpty) {
      final current = stack.removeLast();
      if (!seen.add(current)) continue;
      stack.addAll(parentsOf(current));
    }
    return seen;
  }

  /// Entities that are their own ancestor: they sit on a `partOf` loop and
  /// would never show up as roots. Lists should offer them somewhere safe.
  Set<String> get cyclicIds => {
        for (final child in _parentsByChild.keys)
          if (_ancestorsOf(child).contains(child)) child,
      };

  /// A copy where [childId] has exactly [parents] (primary first).
  HierarchyIndex withParents(String childId, List<String> parents) {
    final next = Map<String, List<String>>.from(_parentsByChild);
    next[childId] = parents;
    return HierarchyIndex.fromParents(next);
  }

  /// A copy where [parentId] is added to [childId] as its new primary parent.
  HierarchyIndex withAddedParent(String childId, String parentId) =>
      withParents(childId, [parentId, ...parentsOf(childId).where((p) => p != parentId)]);

  /// A copy without [entityId], neither as child nor as parent.
  HierarchyIndex without(String entityId) {
    final next = <String, List<String>>{};
    _parentsByChild.forEach((child, parents) {
      if (child == entityId) return;
      next[child] = parents.where((p) => p != entityId).toList();
    });
    return HierarchyIndex.fromParents(next);
  }
}
