import 'package:equatable/equatable.dart';
import 'package:solducci/core/logging/app_logger.dart';
import 'package:solducci/features/life_os/domain/capture/capture_plan.dart';
import 'package:solducci/features/life_os/domain/capture/capture_reader.dart';
import 'package:solducci/features/life_os/domain/capture/tag_resolver.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/domain/repositories/repositories.dart';
import 'package:solducci/features/life_os/domain/services/collection_schema.dart';
import 'package:solducci/features/life_os/domain/services/meta_entities.dart';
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

  /// A structured capture: every entity it created (seeds of each `---`
  /// part, child seeds), in order.
  final List<LifeEntity> created;

  /// A capture without a title: the existing entity it added to, as stored.
  /// [seed] is then that entity.
  final LifeEntity? appendedTo;

  /// `@Name` and `<Collection` written in the text that matched no single
  /// entity: they stay as text.
  final List<String> unresolvedNames;

  const SeedCaptureResult({
    required this.status,
    this.seed,
    this.failedMentions = const [],
    this.updatedParents = const [],
    this.created = const [],
    this.appendedTo,
    this.unresolvedNames = const [],
  });

  const SeedCaptureResult.failed() : this(status: SeedCaptureStatus.failed);

  /// Read with the capture syntax: more than one seed, or an addition.
  bool get isStructured => created.length > 1 || appendedTo != null;

  @override
  List<Object?> get props =>
      [status, seed, failedMentions, updatedParents, created, appendedTo, unresolvedNames];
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
  final EntityTaskGateway? _tasks;
  final Future<List<LifeEntity>> Function()? _nameCandidates;
  final Uuid _uuid;

  /// [taskGateway] stores the `[ ]` lines as tasks; without it they are kept
  /// as text blocks. [nameCandidates] are the entities a `@Name` written in
  /// the text may stand for; by default those of the draft's group.
  const SeedCaptureService({
    required LifeEntityRepository entityRepository,
    EntityRelationRepository? relationRepository,
    EntityTaskGateway? taskGateway,
    Future<List<LifeEntity>> Function()? nameCandidates,
    Uuid uuid = const Uuid(),
  })  : _entities = entityRepository,
        _relations = relationRepository,
        _tasks = taskGateway,
        _nameCandidates = nameCandidates,
        _uuid = uuid;

  /// Stores [draft]. Pass [isRetry] when an earlier attempt with the same
  /// [SeedDraft.seedId] may have reached the server.
  ///
  /// Text using the capture syntax beyond a single line with `#tags` (a
  /// header, typed lines, indentation, `---`, no title) is stored by
  /// [_captureStructured].
  Future<SeedCaptureResult> capture(SeedDraft draft, {bool isRetry = false}) async {
    final now = DateTime.now();
    if (draft.description == null) {
      final plans = [
        for (final reading in CaptureReader.readAll(draft.title)) CapturePlan.of(reading, now: now),
      ];
      final plain = plans.isEmpty || (plans.length == 1 && plans.single.isPlain);
      if (!plain) return _captureStructured(draft, plans, now: now, isRetry: isRetry);
    }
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

  // ---------------------------------------------------------------------------
  // Structured capture (LIFE_OS_COLLECTIONS_AND_CAPTURE_SYNTAX_V0_1 §5)
  // ---------------------------------------------------------------------------

  /// Ids of everything a structured capture creates come from the draft's
  /// [SeedDraft.seedId] and the place in the text, so a retry finds what an
  /// earlier attempt stored instead of creating it twice.
  String _idFor(SeedDraft draft, String path) =>
      _uuid.v5(Namespace.url.value, 'lifeos-capture:${draft.seedId}/$path');

  Future<SeedCaptureResult> _captureStructured(
    SeedDraft draft,
    List<CapturePlan> plans, {
    required DateTime now,
    required bool isRetry,
  }) async {
    final resolver = _NameResolver(
      () => _nameCandidates?.call() ??
          _entities.getEntities(groupId: draft.groupId, isPersonal: draft.groupId == null),
    );
    final ownerChip = draft.mentions
            .where((m) => m.relationType == RelationType.partOf && m.isLeadingTag)
            .firstOrNull ??
        draft.mentions.where((m) => m.relationType == RelationType.partOf).firstOrNull;

    final created = <LifeEntity>[];
    final updatedParents = <LifeEntity>[];
    final failedMentions = <SeedMention>[];
    final unresolved = <String>{};
    LifeEntity? appendedTo;
    var problems = false;

    for (var i = 0; i < plans.length; i++) {
      var plan = plans[i];
      final reading = plan.reading;
      final path = 'p$i';

      // The owner: a "figlio di" chip, else the first `@` of the header.
      final ownerLink = reading.owner;
      LifeEntity? owner;
      if (ownerChip != null) {
        owner = await _entities.getEntityById(ownerChip.entityId);
      } else if (ownerLink != null) {
        owner = await resolver.entity(ownerLink.name);
        if (owner == null) unresolved.add(ownerLink.name);
      }

      if (plan.isAddition && owner == null) plan = plan.withTitleFromBody(now: now);
      if (plan.title == null && plan.items.isEmpty && owner == null) continue;

      try {
        final LifeEntity target;
        if (plan.isAddition) {
          // No title: the blocks go to the owner.
          final ownerEntity = owner!;
          final blocks = _blocksFor(draft, plan.items, path, ownerEntity.blocks, now);
          final updated = plan.applyTo(ownerEntity).copyWith(blocks: blocks, updatedAt: now);
          target = updated == ownerEntity ? ownerEntity : await _entities.updateEntity(updated);
          appendedTo = target;
          final others = [
            for (final m in draft.mentions)
              if (m.entityId != target.id) m,
          ];
          final links = await linkMentions(target, others, verifyFirst: isRetry, guardCycles: true);
          failedMentions.addAll(links.failed);
          updatedParents.addAll(links.updatedParents);
        } else {
          // Home collection (`<Moduli`, `@Solducci/Moduli`): its schema
          // says which `#Key:value` are its fields.
          final home = reading.collections.firstOrNull;
          final collection = home == null ? null : await resolver.collection(home.name);
          if (home != null && collection == null) unresolved.add(home.name);
          final schema = collection == null ? CollectionSchema.empty : CollectionSchema.of(collection);

          final id = i == 0 ? draft.seedId : _idFor(draft, path);
          final entity = plan.applyTo(templates: [for (final f in schema.fields) f.template], LifeEntity(
            id: id,
            userId: draft.userId,
            groupId: draft.groupId,
            title: plan.title!,
            semanticRole: SemanticRole.seed,
            lifecycleState: LifecycleState.active,
            currentMode: OperationMode.exploration,
            createdAt: now,
            updatedAt: now,
          ));
          target = await ensureEntity(
            entity.copyWith(blocks: _blocksFor(draft, plan.items, path, const [], now)),
            verifyFirst: isRetry || i > 0,
          );
          created.add(target);
          final links = await linkMentions(target, draft.mentions, verifyFirst: isRetry);
          failedMentions.addAll(links.failed);
          updatedParents.addAll(links.updatedParents);

          // A typed owner (`@Solducci` in the header) when there is no chip.
          if (ownerChip == null && owner != null) {
            final parent = await _link(target, owner.id, RelationType.partOf, verifyFirst: isRetry);
            if (parent != null) updatedParents.add(parent);
          }
          if (collection != null) {
            await _link(target, collection.id, RelationType.memberOf,
                metadata: const {'home': true}, verifyFirst: isRetry);
          }
        }

        // `@~Name`, `@!Name` and `@Name` written inside the text.
        for (final link in reading.links) {
          if (link.isOwner) continue;
          final other = await resolver.entity(link.name);
          if (other == null) {
            unresolved.add(link.name);
            continue;
          }
          if (other.id == target.id || draft.mentions.any((m) => m.entityId == other.id)) continue;
          await _link(
            target,
            other.id,
            RelationType.relatesTo,
            blocker: link.modifier == LinkModifier.blocker,
            verifyFirst: isRetry,
          );
        }

        final ok = await _storeItems(draft, target, plan.items, path, now, isRetry, created);
        if (!ok) problems = true;
      } catch (e, stackTrace) {
        AppLogger.error('Structured capture not stored', e, stackTrace);
        if (i == 0 && created.isEmpty && appendedTo == null) return const SeedCaptureResult.failed();
        problems = true;
      }
    }

    final seed = created.firstOrNull ?? appendedTo;
    if (seed == null) return const SeedCaptureResult.failed();
    return SeedCaptureResult(
      status: problems || failedMentions.isNotEmpty ? SeedCaptureStatus.partial : SeedCaptureStatus.saved,
      seed: seed,
      failedMentions: failedMentions,
      updatedParents: updatedParents,
      created: created,
      appendedTo: appendedTo,
      unresolvedNames: unresolved.toList(),
    );
  }

  /// [existing] blocks followed by the planned blocks not stored yet (and,
  /// without a task gateway, the tasks as text).
  List<EntityBlock> _blocksFor(
    SeedDraft draft,
    List<PlannedItem> items,
    String path,
    List<EntityBlock> existing,
    DateTime now,
  ) {
    final blocks = [...existing];
    final known = {for (final b in existing) b.id};
    var k = 0;
    void add(String content, {BlockKind kind = BlockKind.text, BlockStatus? status, String? answer}) {
      final id = _idFor(draft, '$path/b${k++}');
      if (known.contains(id)) return;
      blocks.add(EntityBlock(
        id: id,
        content: content,
        position: blocks.length,
        createdAt: now,
        kind: kind,
        status: status,
        answer: answer,
      ));
    }

    void addTask(PlannedTask task, int depth) {
      add('${'  ' * depth}${task.done ? '[x]' : '[ ]'} ${task.title}');
      for (final sub in task.subtasks) {
        addTask(sub, depth + 1);
      }
    }

    for (final item in items) {
      switch (item) {
        case PlannedBlock():
          add(item.content, kind: item.kind, status: item.status, answer: item.answer);
        case PlannedTask():
          if (_tasks == null) addTask(item, 0);
        case PlannedChild():
          break;
      }
    }
    return blocks;
  }

  /// Child seeds and tasks of [owner], depth first. False when something
  /// could not be stored (the rest is still tried).
  Future<bool> _storeItems(
    SeedDraft draft,
    LifeEntity owner,
    List<PlannedItem> items,
    String path,
    DateTime now,
    bool verifyFirst,
    List<LifeEntity> created,
  ) async {
    var ok = true;
    var c = 0;
    List<EntityTaskItem>? existingTasks;
    for (final item in items) {
      try {
        switch (item) {
          case PlannedBlock():
            break;
          case PlannedChild():
            final childPath = '$path/c${c++}';
            final child = await ensureEntity(
              LifeEntity(
                id: _idFor(draft, childPath),
                userId: draft.userId,
                groupId: owner.groupId ?? draft.groupId,
                title: item.title,
                semanticRole: SemanticRole.seed,
                lifecycleState: LifecycleState.active,
                currentMode: OperationMode.exploration,
                createdAt: now,
                updatedAt: now,
                blocks: _blocksFor(draft, item.items, childPath, const [], now),
              ),
              verifyFirst: true,
            );
            created.add(child);
            await _link(child, owner.id, RelationType.partOf, verifyFirst: true);
            if (!await _storeItems(draft, child, item.items, childPath, now, verifyFirst, created)) {
              ok = false;
            }
          case PlannedTask():
            final tasks = _tasks;
            if (tasks == null) break;
            existingTasks ??= verifyFirst ? await tasks.tasksFor(owner.id) : const [];
            await _storeTask(tasks, owner.id, item, null, existingTasks);
        }
      } catch (e, stackTrace) {
        AppLogger.error('Capture item not stored', e, stackTrace);
        ok = false;
      }
    }
    return ok;
  }

  Future<void> _storeTask(
    EntityTaskGateway tasks,
    String entityId,
    PlannedTask task,
    String? parentTaskId,
    List<EntityTaskItem> existing,
  ) async {
    // On a retry the task may be there without all its sub-tasks
    final already = existing
        .where((t) => t.title == task.title.trim() && t.parentId == parentTaskId)
        .firstOrNull;
    final stored = already ??
        await tasks.create(entityId, task.title, parentTaskId: parentTaskId, dueDate: task.dueDate);
    if (already == null && task.done) await tasks.setDone(stored.id, true);
    for (final sub in task.subtasks) {
      await _storeTask(tasks, entityId, sub, stored.id, existing);
    }
  }

  /// Stores a relation from [source] to [targetId]; for `partOf` also the
  /// living block in the parent, which is returned.
  Future<LifeEntity?> _link(
    LifeEntity source,
    String targetId,
    RelationType type, {
    bool blocker = false,
    Map<String, dynamic> metadata = const {},
    bool verifyFirst = false,
  }) async {
    await ensureRelation(
      EntityRelation(
        id: _uuid.v4(),
        userId: source.userId ?? '',
        sourceId: source.id,
        targetType: TargetType.entity,
        targetId: targetId,
        relationType: type,
        contextStatus: blocker ? ContextStatus.blocker : null,
        metadata: metadata,
        createdAt: DateTime.now(),
      ),
      verifyFirst: verifyFirst,
    );
    if (type != RelationType.partOf) return null;
    return _appendToParent(targetId, source);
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

/// Finds the entity a name written in a capture stands for: the only one
/// with that title (case and accents aside). Loads the candidates once.
class _NameResolver {
  final Future<List<LifeEntity>> Function() _load;
  List<LifeEntity>? _candidates;

  _NameResolver(this._load);

  Future<List<LifeEntity>> _all() async {
    try {
      return _candidates ??= await _load();
    } catch (e) {
      return _candidates = const [];
    }
  }

  Future<LifeEntity?> entity(String name) async {
    final key = TagResolver.normalize(name);
    final matches = (await _all()).where((e) => TagResolver.normalize(e.title) == key).toList();
    return matches.length == 1 ? matches.single : null;
  }

  Future<LifeEntity?> collection(String name) async {
    final key = TagResolver.normalize(name);
    final matches = (await _all())
        .where((e) => e.isCollection && TagResolver.normalize(e.title) == key)
        .toList();
    return matches.length == 1 ? matches.single : null;
  }
}
