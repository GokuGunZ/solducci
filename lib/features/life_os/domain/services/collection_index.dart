import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/domain/services/hierarchy_index.dart';

/// Which collections each entity is catalogued in, built from `memberOf`
/// edges. Pure and immutable.
///
/// An entity has at most one *home* collection (`metadata['home'] == true`);
/// if stored data has more, the most recent one wins. Other memberships are
/// secondary.
class CollectionIndex {
  final Map<String, String> _homeByMember;
  final Map<String, List<String>> _collectionsByMember;

  const CollectionIndex._(this._homeByMember, this._collectionsByMember);

  static const CollectionIndex empty = CollectionIndex._({}, {});

  factory CollectionIndex.fromRelations(Iterable<EntityRelation> relations) {
    final edges = relations
        .where((r) =>
            r.relationType == RelationType.memberOf &&
            r.targetType == TargetType.entity &&
            r.sourceId != r.targetId)
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final homes = <String, String>{};
    final all = <String, List<String>>{};
    for (final edge in edges) {
      if (isHomeEdge(edge)) homes.putIfAbsent(edge.sourceId, () => edge.targetId);
      final list = all.putIfAbsent(edge.sourceId, () => []);
      if (!list.contains(edge.targetId)) list.add(edge.targetId);
    }
    for (final entry in homes.entries) {
      final list = all[entry.key]!;
      list
        ..remove(entry.value)
        ..insert(0, entry.value);
    }
    return CollectionIndex._(homes, all);
  }

  static bool isHomeEdge(EntityRelation relation) =>
      relation.relationType == RelationType.memberOf && relation.metadata['home'] == true;

  String? homeOf(String entityId) => _homeByMember[entityId];

  /// Every collection of [entityId], home first.
  List<String> collectionsOf(String entityId) => _collectionsByMember[entityId] ?? const [];

  /// Ids of the members of [collectionId] (home or secondary).
  List<String> membersOf(String collectionId) => [
        for (final entry in _collectionsByMember.entries)
          if (entry.value.contains(collectionId)) entry.key,
      ];

  Map<String, String> get homes => Map.unmodifiable(_homeByMember);
}

/// A "Base" collection: not stored, computed from the nature of entities.
class BaseCollection {
  final SemanticRole role;
  final int count;

  const BaseCollection(this.role, this.count);

  @override
  bool operator ==(Object other) =>
      other is BaseCollection && other.role == role && other.count == count;

  @override
  int get hashCode => Object.hash(role, count);

  @override
  String toString() => 'BaseCollection(${role.name}: $count)';
}

/// One row of the "in linea" view: an entity and the titles of what contains
/// it, outermost first (e.g. `['Solducci', 'Moduli']`).
class InlineEntry {
  final LifeEntity entity;
  final List<String> path;

  const InlineEntry(this.entity, this.path);
}

/// The views over a set of loaded entities: roots, orphans, Base collections,
/// the flat "in linea" list and paths. Pure.
///
/// Only entities in the set count as containers: an entity whose parent or
/// home is not loaded (archived, other context) is treated as a root, so it
/// never disappears.
class EntityLibrary {
  final List<LifeEntity> entities;
  final HierarchyIndex hierarchy;
  final CollectionIndex collections;
  final Map<String, LifeEntity> _byId;

  EntityLibrary({
    required this.entities,
    this.hierarchy = HierarchyIndex.empty,
    this.collections = CollectionIndex.empty,
  }) : _byId = {for (final e in entities) e.id: e};

  /// Natures offered as Base collections, in display order.
  static const baseRoles = [
    SemanticRole.project,
    SemanticRole.idea,
    SemanticRole.practice,
    SemanticRole.concept,
    SemanticRole.entity,
    SemanticRole.seed,
  ];

  /// What directly contains [id]: its home collection, else its primary
  /// parent, among the loaded entities.
  String? containerOf(String id) {
    final home = collections.homeOf(id);
    if (home != null && home != id && _byId.containsKey(home)) return home;
    for (final parent in hierarchy.parentsOf(id)) {
      if (_byId.containsKey(parent)) return parent;
    }
    return null;
  }

  bool _hasContainer(String id) {
    final home = collections.homeOf(id);
    if (home != null && home != id && _byId.containsKey(home)) return true;
    return hierarchy.parentsOf(id).any(_byId.containsKey);
  }

  /// Entities with no home collection and no parent: the default view.
  List<LifeEntity> get roots => [
        for (final e in entities)
          if (!_hasContainer(e.id)) e,
      ];

  /// Entities that cannot be reached from any root by going into parents and
  /// collections (they sit on a loop). Shown in a safety section.
  List<LifeEntity> get orphans {
    final reached = <String>{};
    final stack = [for (final r in roots) r.id];
    final children = <String, List<String>>{};
    for (final e in entities) {
      for (final parent in hierarchy.parentsOf(e.id)) {
        children.putIfAbsent(parent, () => []).add(e.id);
      }
      for (final collection in collections.collectionsOf(e.id)) {
        children.putIfAbsent(collection, () => []).add(e.id);
      }
    }
    while (stack.isNotEmpty) {
      final id = stack.removeLast();
      if (!reached.add(id)) continue;
      stack.addAll(children[id] ?? const []);
    }
    return [
      for (final e in entities)
        if (!reached.contains(e.id)) e,
    ];
  }

  /// Base collections with at least one entity, in [baseRoles] order.
  List<BaseCollection> get baseCollections {
    final counts = <SemanticRole, int>{};
    for (final e in entities) {
      counts[e.semanticRole] = (counts[e.semanticRole] ?? 0) + 1;
    }
    return [
      for (final role in baseRoles)
        if ((counts[role] ?? 0) > 0) BaseCollection(role, counts[role]!),
    ];
  }

  /// Titles of the containers of [id], outermost first, loops cut.
  List<String> pathOf(String id) {
    final titles = <String>[];
    final seen = <String>{id};
    var current = containerOf(id);
    while (current != null && seen.add(current)) {
      titles.add(_byId[current]!.title);
      current = containerOf(current);
    }
    return titles.reversed.toList();
  }

  /// Every entity in one list, collections left out, each with its path.
  List<InlineEntry> inline({bool includeSeeds = true}) => [
        for (final e in entities)
          if (!e.isCollection && (includeSeeds || !e.isSeed)) InlineEntry(e, pathOf(e.id)),
      ];
}
