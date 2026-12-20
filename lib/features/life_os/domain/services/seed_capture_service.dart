import 'package:equatable/equatable.dart';
import 'package:solducci/core/logging/app_logger.dart';
import 'package:solducci/features/life_os/domain/capture/capture_reader.dart';
import 'package:solducci/features/life_os/domain/capture/tag_resolver.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/domain/repositories/repositories.dart';
import 'package:solducci/features/life_os/domain/services/project_hierarchy_service.dart';
import 'package:uuid/uuid.dart';

/// Everything needed to create one seed.
///
/// [seedId] is chosen once and reused by every attempt, so that retrying after
/// a lost response completes the same seed instead of creating a second one.
class SeedDraft {
  final String seedId;
  final String? userId;
  final String? groupId;
  final String title;
  final String? description;
  final List<SeedMention> mentions;

  const SeedDraft({
    required this.seedId,
    required this.title,
    this.userId,
    this.groupId,
    this.description,
    this.mentions = const [],
  });

  /// The text to store: the typed one, or a generated one when the seed
  /// consists of mentions only.
  static String resolveTitle(String text, List<SeedMention> mentions) {
    final clean = text.trim();
    if (clean.isNotEmpty || mentions.isEmpty) return clean;
    return 'Seme collegato a ${mentions.map((m) => m.entityTitle).join(', ')}';
  }
}

enum SeedCaptureStatus {
  /// Seed and all its links are stored.
  saved,

  /// The seed is stored, some links are not (see [SeedCaptureResult.failedMentions]).
  partial,

  /// The seed is not known to be stored.
  failed,
}

class SeedCaptureResult extends Equatable {
  final SeedCaptureStatus status;

  /// The stored seed; null only when [status] is [SeedCaptureStatus.failed].
  final LifeEntity? seed;
  final List<SeedMention> failedMentions;

  /// Parents whose living blocks were extended, as stored.
  final List<LifeEntity> updatedParents;

  const SeedCaptureResult({
    required this.status,
    this.seed,
    this.failedMentions = const [],
    this.updatedParents = const [],
  });

  const SeedCaptureResult.failed() : this(status: SeedCaptureStatus.failed);

  @override
  List<Object?> get props => [status, seed, failedMentions, updatedParents];
}

/// The single place where a seed, its links and its parent's living blocks are
/// written. Knows nothing about UI, contexts, caches or the signed-in user.
///
/// The `ensure*` operations are safe to repeat: with `verifyFirst` they look at
/// what is already stored and write only what is missing. The database has no
/// uniqueness rule on relations and assigns their ids, so a relation is
/// recognised by its source, target and type.
class SeedCaptureService {
  final LifeEntityRepository _entities;
  final EntityRelationRepository? _relations;
  final Uuid _uuid;

  const SeedCaptureService({
    required LifeEntityRepository entityRepository,
    EntityRelationRepository? relationRepository,
    Uuid uuid = const Uuid(),
  })  : _entities = entityRepository,
        _relations = relationRepository,
        _uuid = uuid;

  /// Stores [draft]. Pass [isRetry] when an earlier attempt with the same
  /// [SeedDraft.seedId] may have reached the server.
  Future<SeedCaptureResult> capture(SeedDraft draft, {bool isRetry = false}) async {
    final now = DateTime.now();
    final LifeEntity seed;
    try {
      seed = await ensureEntity(
        withTags(LifeEntity(
          id: draft.seedId,
          userId: draft.userId,
          groupId: draft.groupId,
          title: draft.title,
          description: draft.description,
          semanticRole: SemanticRole.seed,
          lifecycleState: LifecycleState.active,
          currentMode: OperationMode.exploration,
          createdAt: now,
          updatedAt: now,
        )),
        verifyFirst: isRetry,
      );
    } catch (e) {
      return const SeedCaptureResult.failed();
    }

    final links = await linkMentions(seed, draft.mentions, verifyFirst: isRetry);
    return SeedCaptureResult(
      status: links.failed.isEmpty ? SeedCaptureStatus.saved : SeedCaptureStatus.partial,
      seed: seed,
      failedMentions: links.failed,
      updatedParents: links.updatedParents,
    );
  }

  /// [entity] with the `#tags` of its title applied (state, posture,
  /// properties, labels) and taken out of the title. A title made only of
  /// tags is kept as written, so nothing typed is lost.
  static LifeEntity withTags(LifeEntity entity, {List<PropertyTemplate> templates = const []}) {
    final reading = CaptureReader.read(entity.title);
    if (reading.tags.isEmpty) return entity;
    final title = CaptureReader.withoutTags(entity.title).trim();
    if (title.isEmpty) return entity;
    final resolution = TagResolver(templates: templates).resolve(reading.tags);
    return resolution.applyTo(entity.copyWith(title: title));
  }

  /// Links [seed] to each mention and, for "figlio di" links, appends it to the
  /// parent's living blocks. One failing link does not stop the others.
  ///
  /// With [guardCycles] (for a [seed] that may already have children) a
  /// "figlio di" link that would make [seed] its own ancestor is stored as a
  /// simple link instead.
  Future<({List<SeedMention> failed, List<LifeEntity> updatedParents})> linkMentions(
    LifeEntity seed,
    List<SeedMention> mentions, {
    bool verifyFirst = false,
    bool guardCycles = false,
  }) async {
    final failed = <SeedMention>[];
    final updatedParents = <LifeEntity>[];
    final relations = _relations;
    if (relations == null) return (failed: failed, updatedParents: updatedParents);

    for (final original in mentions) {
      var mention = original;
      try {
        if (guardCycles && mention.relationType == RelationType.partOf) {
          final cycle = await ProjectHierarchyService(
            entityRepository: _entities,
            relationRepository: relations,
          ).wouldCreateCycle(childId: seed.id, parentId: mention.entityId);
          if (cycle) mention = mention.copyWith(relationType: RelationType.relatesTo);
        }
        await ensureRelation(
          relationForMention(seed, mention),
          verifyFirst: verifyFirst,
        );
        if (mention.relationType == RelationType.partOf) {
          final parent = await _appendToParent(mention.entityId, seed);
          if (parent != null) updatedParents.add(parent);
        }
      } catch (e, stackTrace) {
        AppLogger.error('Seed link not stored', e, stackTrace);
        failed.add(original);
      }
    }
    return (failed: failed, updatedParents: updatedParents);
  }

  EntityRelation relationForMention(LifeEntity source, SeedMention mention) {
    return EntityRelation(
      id: _uuid.v4(),
      userId: source.userId ?? '',
      sourceId: source.id,
      targetType: TargetType.entity,
      targetId: mention.entityId,
      relationType: mention.relationType,
      createdAt: DateTime.now(),
    );
  }

  /// Creates [entity], or with [verifyFirst] brings an already stored one up to
  /// date with the text and destination the user is confirming now.
  Future<LifeEntity> ensureEntity(LifeEntity entity, {bool verifyFirst = false}) async {
    if (verifyFirst) {
      final stored = await _entities.getEntityById(entity.id);
      if (stored != null) {
        final unchanged = stored.title == entity.title &&
            stored.description == entity.description &&
            stored.groupId == entity.groupId;
        return unchanged ? stored : _entities.updateEntity(entity);
      }
    }
    return _entities.createEntity(entity);
  }

  Future<void> ensureRelation(EntityRelation relation, {bool verifyFirst = false}) async {
    final relations = _relations;
    if (relations == null) return;
    if (verifyFirst) {
      final stored = await relations.getRelationsForSource(relation.sourceId);
      final exists = stored.any((r) =>
          r.targetId == relation.targetId &&
          r.targetType == relation.targetType &&
          r.relationType == relation.relationType);
      if (exists) return;
    }
    await relations.createRelation(relation);
  }

  /// A parent that no longer exists, or is no longer visible, is not an error:
  /// there is nothing to append to.
  Future<LifeEntity?> _appendToParent(String parentId, LifeEntity child) async {
    final parent = await _entities.getEntityById(parentId);
    if (parent == null) return null;
    final extended = withChildBlock(parent, child);
    if (identical(extended, parent)) return parent;
    await _entities.updateEntity(extended);
    return extended;
  }

  /// Returns [parent] with a living block for [child], or [parent] itself when
  /// the block is already there.
  LifeEntity withChildBlock(LifeEntity parent, LifeEntity child) {
    if (parent.blocks.any((b) => b.linkedEntityId == child.id)) return parent;
    final now = DateTime.now();
    return parent.copyWith(
      blocks: [
        ...parent.blocks,
        EntityBlock(
          id: _uuid.v4(),
          content: child.title,
          position: parent.blocks.length,
          createdAt: now,
          linkedEntityId: child.id,
        ),
      ],
      updatedAt: now,
    );
  }
}
