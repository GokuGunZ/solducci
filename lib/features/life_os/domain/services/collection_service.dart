import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/domain/repositories/repositories.dart';
import 'package:solducci/features/life_os/domain/services/hierarchy_index.dart';
import 'package:uuid/uuid.dart';

/// Why a membership was not stored.
enum MembershipError {
  /// The target is not a collection.
  notACollection,

  /// An entity cannot be catalogued in itself.
  self,

  /// The collection is already inside the entity (through parents or
  /// collections): storing it would make a loop.
  cycle,
}

class MembershipResult {
  final EntityRelation? relation;
  final MembershipError? error;

  const MembershipResult.ok(this.relation) : error = null;
  const MembershipResult.failed(this.error) : relation = null;

  bool get success => error == null;
}

/// Writes collections and memberships (`memberOf`). The one place that keeps
/// an entity with a single home collection.
class CollectionService {
  final LifeEntityRepository _entities;
  final EntityRelationRepository _relations;
  final Uuid _uuid;

  const CollectionService({
    required LifeEntityRepository entityRepository,
    required EntityRelationRepository relationRepository,
    Uuid uuid = const Uuid(),
  })  : _entities = entityRepository,
        _relations = relationRepository,
        _uuid = uuid;

  /// A collection not stored yet.
  static LifeEntity newCollection({
    required String id,
    required String title,
    String? userId,
    String? groupId,
  }) {
    final now = DateTime.now();
    return LifeEntity(
      id: id,
      userId: userId,
      groupId: groupId,
      title: title.trim(),
      semanticRole: SemanticRole.collection,
      lifecycleState: LifecycleState.active,
      createdAt: now,
      updatedAt: now,
    );
  }

  /// What each of [collections] is part of, by its id.
  static Future<Map<String, Set<String>>> ownersOf(
    EntityRelationRepository relations,
    List<LifeEntity> collections,
  ) async {
    final index = HierarchyIndex.fromRelations(
      await relations.getRelationsForSources([for (final c in collections) c.id]),
    );
    return {for (final c in collections) c.id: index.parentsOf(c.id).toSet()};
  }

  /// Creates a collection; with [ownerId] it is part of that entity
  /// (e.g. "Moduli" of Solducci).
  Future<LifeEntity> createCollection({
    required String title,
    String? userId,
    String? groupId,
    String? ownerId,
  }) async {
    final created = await _entities.createEntity(
      newCollection(id: _uuid.v4(), title: title, userId: userId, groupId: groupId),
    );
    if (ownerId != null) {
      await _relations.createRelation(EntityRelation(
        id: _uuid.v4(),
        userId: userId ?? '',
        sourceId: created.id,
        targetType: TargetType.entity,
        targetId: ownerId,
        relationType: RelationType.partOf,
        createdAt: DateTime.now(),
      ));
    }
    return created;
  }

  /// Makes [collection] the home of [member]; any previous home becomes a
  /// secondary membership.
  Future<MembershipResult> setHome({
    required LifeEntity member,
    required LifeEntity collection,
    String? userId,
  }) =>
      _addMembership(member: member, collection: collection, home: true, userId: userId);

  /// Catalogues [member] in [collection] too, without changing its home.
  /// When [member] has no home yet, [collection] becomes it.
  Future<MembershipResult> addMember({
    required LifeEntity member,
    required LifeEntity collection,
    String? userId,
  }) =>
      _addMembership(member: member, collection: collection, home: null, userId: userId);

  /// Removes [memberId] from [collectionId]. If it was the home, the entity is
  /// left without one (its other memberships stay secondary).
  Future<void> removeMember({required String memberId, required String collectionId}) async {
    final outgoing = await _relations.getRelationsForSource(memberId);
    for (final edge in outgoing) {
      if (edge.relationType == RelationType.memberOf && edge.targetId == collectionId) {
        await _relations.deleteRelation(edge.id);
      }
    }
  }

  /// [home]: true = make it the home, null = home only if there is none.
  Future<MembershipResult> _addMembership({
    required LifeEntity member,
    required LifeEntity collection,
    required bool? home,
    String? userId,
  }) async {
    if (!collection.isCollection) {
      return const MembershipResult.failed(MembershipError.notACollection);
    }
    if (member.id == collection.id) return const MembershipResult.failed(MembershipError.self);
    if (await _isInside(containerId: collection.id, entityId: member.id)) {
      return const MembershipResult.failed(MembershipError.cycle);
    }

    final outgoing = await _relations.getRelationsForSource(member.id);
    final memberships =
        outgoing.where((r) => r.relationType == RelationType.memberOf).toList();
    final currentHomes = memberships.where((r) => r.metadata['home'] == true).toList();
    final makeHome = home ?? currentHomes.every((r) => r.targetId == collection.id);

    if (makeHome) {
      for (final old in currentHomes) {
        if (old.targetId == collection.id) continue;
        await _relations.updateRelation(
          old.copyWith(metadata: {...old.metadata, 'home': false}),
        );
      }
    }

    final existing = memberships.where((r) => r.targetId == collection.id).firstOrNull;
    if (existing != null) {
      final isHome = existing.metadata['home'] == true;
      // Already there; only a secondary membership may need promoting.
      if (!makeHome || isHome) {
        return MembershipResult.ok(existing);
      }
      final updated = await _relations.updateRelation(
        existing.copyWith(metadata: {...existing.metadata, 'home': true}),
      );
      return MembershipResult.ok(updated);
    }

    final created = await _relations.createRelation(EntityRelation(
      id: _uuid.v4(),
      userId: userId ?? member.userId ?? '',
      sourceId: member.id,
      targetType: TargetType.entity,
      targetId: collection.id,
      relationType: RelationType.memberOf,
      metadata: {'home': makeHome},
      createdAt: DateTime.now(),
    ));
    return MembershipResult.ok(created);
  }

  /// True when [containerId] is [entityId] or is contained in it, going up
  /// through parents (`partOf`) and collections (`memberOf`).
  Future<bool> _isInside({required String containerId, required String entityId}) async {
    final seen = <String>{};
    final stack = [containerId];
    while (stack.isNotEmpty) {
      final id = stack.removeLast();
      if (id == entityId) return true;
      if (!seen.add(id)) continue;
      final outgoing = await _relations.getRelationsForSource(id);
      for (final edge in outgoing) {
        final contains = edge.relationType == RelationType.partOf ||
            edge.relationType == RelationType.memberOf;
        if (contains && edge.targetType == TargetType.entity) stack.add(edge.targetId);
      }
    }
    return false;
  }
}
