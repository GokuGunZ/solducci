import 'package:mocktail/mocktail.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/domain/repositories/repositories.dart';

/// How the fake server answers the next write.
enum Answer {
  /// Stored and confirmed.
  ok,

  /// Never reached the server.
  offline,

  /// Stored, but the confirmation got lost on the way back.
  lostResponse,
}

/// Shared connection state, so one test can break entities and relations alike.
class FakeServer {
  final entities = <String, LifeEntity>{};
  final relations = <EntityRelation>[];
  final log = <String>[];

  /// Answer for a write, by operation name and title or target.
  Answer Function(String operation, String subject) answer = (_, __) => Answer.ok;

  Future<T> write<T>(String operation, String subject, T Function() store) async {
    await Future<void>.delayed(Duration.zero);
    final reply = answer(operation, subject);
    if (reply == Answer.offline) throw Exception('offline');
    final stored = store();
    log.add('$operation $subject');
    if (reply == Answer.lostResponse) throw Exception('timeout');
    return stored;
  }

  late final entityRepository = FakeEntityRepository(this);
  late final relationRepository = FakeRelationRepository(this);
}

class FakeEntityRepository extends Fake implements LifeEntityRepository {
  final FakeServer server;
  FakeEntityRepository(this.server);

  @override
  Future<LifeEntity?> getEntityById(String id) async => server.entities[id];

  @override
  Future<LifeEntity> createEntity(LifeEntity entity) =>
      server.write('create', entity.title, () {
        if (server.entities.containsKey(entity.id)) throw Exception('duplicate key');
        return server.entities[entity.id] = entity;
      });

  @override
  Future<LifeEntity> updateEntity(LifeEntity entity) =>
      server.write('update', entity.title, () => server.entities[entity.id] = entity);
}

/// Like the real table: accepts duplicates, so callers must avoid them.
class FakeRelationRepository extends Fake implements EntityRelationRepository {
  final FakeServer server;
  FakeRelationRepository(this.server);

  @override
  Future<List<EntityRelation>> getRelationsForSource(String sourceId) async =>
      server.relations.where((r) => r.sourceId == sourceId).toList();

  @override
  Future<List<EntityRelation>> getRelationsForTarget(String targetId, TargetType targetType) async =>
      server.relations.where((r) => r.targetId == targetId).toList();

  @override
  Future<EntityRelation> createRelation(EntityRelation relation) =>
      server.write('link', relation.targetId, () {
        server.relations.add(relation);
        return relation;
      });

  @override
  Future<List<EntityRelation>> getRelationsForSources(List<String> sourceIds) async =>
      server.relations.where((r) => sourceIds.contains(r.sourceId)).toList();

  @override
  Future<EntityRelation> updateRelation(EntityRelation relation) =>
      server.write('relink', relation.targetId, () {
        final index = server.relations.indexWhere((r) => r.id == relation.id);
        return server.relations[index] = relation;
      });

  @override
  Future<void> deleteRelation(String id) => server.write(
      'unlink', id, () => server.relations.removeWhere((r) => r.id == id));
}

LifeEntity entity(String id, {String? title, String? groupId}) => LifeEntity(
      id: id,
      userId: 'user-1',
      groupId: groupId,
      title: title ?? id,
      semanticRole: SemanticRole.seed,
      lifecycleState: LifecycleState.active,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );

SeedMention childOf(LifeEntity parent) => SeedMention(
      entityId: parent.id,
      entityTitle: parent.title,
      role: parent.semanticRole,
      relationType: RelationType.partOf,
      isLeadingTag: true,
    );
