import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/domain/repositories/repositories.dart';

/// Repositories kept in memory, for tests that need real reads after writes.
class InMemoryEntities implements LifeEntityRepository {
  final Map<String, LifeEntity> store = {};

  @override
  Future<LifeEntity> createEntity(LifeEntity entity) async => store[entity.id] = entity;

  @override
  Future<void> deleteEntity(String id) async => store.remove(id);

  @override
  Future<List<LifeEntity>> getEntities({
    String? groupId,
    List<String>? groupIds,
    bool isPersonal = false,
    SemanticRole? role,
    LifecycleState? lifecycle,
  }) async =>
      store.values.toList();

  @override
  Future<LifeEntity?> getEntityById(String id) async => store[id];

  @override
  Future<LifeEntity> updateEntity(LifeEntity entity) async => store[entity.id] = entity;

  @override
  Stream<List<LifeEntity>> watchEntities({String? groupId, bool isPersonal = false}) =>
      Stream.value(store.values.toList());

  @override
  Future<void> updateMeaningfulActivity(String entityId, DateTime activityTime) async {}

  @override
  Future<DateTime?> recalculateMeaningfulActivity(String entityId) async => null;
}

class InMemoryRelations implements EntityRelationRepository {
  final List<EntityRelation> store = [];
  final List<List<String>> sourceQueries = [];

  @override
  Future<EntityRelation> createRelation(EntityRelation relation) async {
    store.add(relation);
    return relation;
  }

  @override
  Future<void> deleteRelation(String id) async => store.removeWhere((r) => r.id == id);

  @override
  Future<void> deleteRelationsBySource(String sourceId) async =>
      store.removeWhere((r) => r.sourceId == sourceId);

  @override
  Future<List<EntityRelation>> getRelationsForSource(String sourceId) async =>
      store.where((r) => r.sourceId == sourceId).toList();

  @override
  Future<List<EntityRelation>> getRelationsForSources(List<String> sourceIds) async {
    sourceQueries.add(sourceIds);
    final set = sourceIds.toSet();
    return store.where((r) => set.contains(r.sourceId)).toList();
  }

  @override
  Future<List<EntityRelation>> getRelationsForTarget(String targetId, TargetType targetType) async =>
      store.where((r) => r.targetId == targetId && r.targetType == targetType).toList();

  @override
  Future<EntityRelation> updateRelation(EntityRelation relation) async {
    final i = store.indexWhere((r) => r.id == relation.id);
    if (i != -1) store[i] = relation;
    return relation;
  }
}

