import 'package:equatable/equatable.dart';
import 'package:solducci/core/logging/app_logger.dart';
import 'package:solducci/features/life_os/domain/capture/capture_plan.dart';
import 'package:solducci/features/life_os/domain/capture/capture_reader.dart';
import 'package:solducci/features/life_os/domain/capture/collection_match.dart';
import 'package:solducci/features/life_os/domain/capture/tag_resolver.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/domain/repositories/repositories.dart';
import 'package:solducci/features/life_os/domain/services/collection_schema.dart';
import 'package:solducci/features/life_os/domain/services/collection_service.dart';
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

  /// The seed is stored, something else is not: links (see
  /// [SeedCaptureResult.failedMentions]) or parts of the text (see
  /// [SeedCaptureResult.isIncomplete]).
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

  /// `@Name` written in the text that matched no single entity, and
  /// `<Collection` that matched more than one.
  final List<String> unresolvedNames;

  /// Collections that did not exist and were created for `<Name`.
  final List<LifeEntity> createdCollections;

  /// Part of the text (tasks, children, the collection...) is not stored. The
  /// same text must be kept and sent again with the same [SeedDraft.seedId]:
  /// only what is missing is added.
  final bool isIncomplete;

  static const incompleteMessage =
      'Salvato solo in parte. Il testo è ancora qui: riprova per aggiungere quello che manca, senza doppioni.';

  const SeedCaptureResult({
    required this.status,
    this.seed,
    this.failedMentions = const [],
    this.updatedParents = const [],
    this.created = const [],
    this.appendedTo,
    this.unresolvedNames = const [],
    this.createdCollections = const [],
    this.isIncomplete = false,
  });

  const SeedCaptureResult.failed() : this(status: SeedCaptureStatus.failed);

  /// Everything confirmed is stored or, for links, waits to be tried again: the
  /// text can go.
  bool get isDone => seed != null && !isIncomplete;

  /// Read with the capture syntax: more than one seed, a new collection, or an
  /// addition.
  bool get isStructured =>
      created.length > 1 || createdCollections.isNotEmpty || appendedTo != null;

  @override
  List<Object?> get props => [
        status,
        seed,
        failedMentions,
        updatedParents,
        created,
        appendedTo,
        unresolvedNames,
        createdCollections,
        isIncomplete,
      ];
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
  final CapturedTaskStore? _tasks;
  final Future<List<LifeEntity>> Function()? _nameCandidates;
  final Uuid _uuid;

  /// [taskGateway] stores the `[ ]` lines as tasks; without it they are kept
  /// as text blocks. [nameCandidates] are the entities a `@Name` written in
  /// the text may stand for; by default those of the draft's group.
  const SeedCaptureService({
    required LifeEntityRepository entityRepository,
    EntityRelationRepository? relationRepository,
    CapturedTaskStore? taskGateway,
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
      // The schema of a chosen collection says what the tags are
      final plain = plans.isEmpty ||
          (plans.length == 1 &&
              plans.single.isPlain &&
              !draft.mentions.any((m) => m.isHomeCollection));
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
    final ownerChip = SeedMention.ownerAmong(draft.mentions);
    final chosenHome = draft.mentions.where((m) => m.isHomeCollection).firstOrNull;
    try {
      // Names decide where things go: without them nothing is written.
      if (plans.any((p) => p.reading.links.isNotEmpty || p.reading.collections.isNotEmpty)) {
        await resolver.load();
      }
    } catch (e, stackTrace) {
      AppLogger.error('Names of the capture not read', e, stackTrace);
      return const SeedCaptureResult.failed();
    }

    final createdCollections = <LifeEntity>[];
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

      try {
        // The owner: a "figlio di" chip, else the first `@` of the header.
        final ownerLink = reading.owner;
        LifeEntity? owner;
        if (ownerChip != null) {
          owner = await _entities.getEntityById(ownerChip.entityId);
        } else if (ownerLink != null) {
          owner = resolver.entity(ownerLink.name);
          if (owner == null) unresolved.add(ownerLink.name);
        }

        if (plan.isAddition && owner == null) plan = plan.withTitleFromBody(now: now);
        if (plan.title == null && plan.items.isEmpty && owner == null) continue;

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
              if (m.entityId != target.id && !m.isHomeCollection) m,
          ];
          final links = await linkMentions(target, others, verifyFirst: isRetry, guardCycles: true);
          failedMentions.addAll(links.failed);
          updatedParents.addAll(links.updatedParents);
        } else {
          // Home collection (`<Moduli`, `@Solducci/Moduli`): its schema
          // says which `#Key:value` are its fields.
          final ref = reading.collections.firstOrNull;
          LifeEntity? collection;
          ({LifeEntity collection, LifeEntity? owner})? toCreate;
          if (chosenHome != null) {
            collection = await _entities.getEntityById(chosenHome.entityId);
          } else if (ref != null) {
            final inside =
                ref.ownerName == null ? owner : resolver.entity(ref.ownerName!);
            // The same for every part, and for every attempt
            final newId =
                _idFor(draft, 'col/${TagResolver.normalize(ref.name)}/${inside?.id ?? ''}');
            final match = await resolver.collection(ref, reading, inside, newId, _relations);
            collection = match.collection;
            if (match.kind == CollectionMatchKind.ambiguous) unresolved.add(ref.name);
            // Ours from an earlier attempt may still miss its owner
            if (match.kind == CollectionMatchKind.creates || collection?.id == newId) {
              toCreate = (
                collection: CollectionService.newCollection(
                  id: newId,
                  title: ref.name,
                  userId: draft.userId,
                  groupId: draft.groupId,
                ),
                owner: inside,
              );
            }
          }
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
          target = await _ensureSeed(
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
          if (toCreate != null && _relations != null) {
            collection = createdCollections
                .where((c) => c.id == toCreate!.collection.id)
                .firstOrNull;
            if (collection == null) {
              collection = await ensureEntity(toCreate.collection, verifyFirst: true);
              final inside = toCreate.owner;
              if (inside != null) {
                await _link(collection, inside.id, RelationType.partOf,
                    verifyFirst: true, livingBlock: false);
              }
              createdCollections.add(collection);
              resolver.add(collection);
            }
          }
          if (collection != null && chosenHome == null) {
            await _link(target, collection.id, RelationType.memberOf,
                metadata: const {'home': true}, verifyFirst: isRetry);
          }
        }

        // `@~Name`, `@!Name` and `@Name` written inside the text.
        for (final link in reading.links) {
          if (link.isOwner) continue;
          final other = resolver.entity(link.name);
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

        final ok = await _storeItems(draft, target, plan.items, path, now, created);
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
      createdCollections: createdCollections,
      isIncomplete: problems,
    );
  }

  /// [existing] blocks followed by the planned blocks not stored yet (and,
  /// without a task gateway, the tasks as text). One stored by an earlier
  /// attempt with other words takes those confirmed now.
  List<EntityBlock> _blocksFor(
    SeedDraft draft,
    List<PlannedItem> items,
    String path,
    List<EntityBlock> existing,
    DateTime now,
  ) {
    final blocks = [...existing];
    var k = 0;
    void add(String content, {BlockKind kind = BlockKind.text, BlockStatus? status, String? answer}) {
      final id = _idFor(draft, '$path/b${k++}');
      final block = EntityBlock(
        id: id,
        content: content,
        position: blocks.length,
        createdAt: now,
        kind: kind,
        status: status,
        answer: answer,
      );
      final at = blocks.indexWhere((b) => b.id == id);
      if (at < 0) {
        blocks.add(block);
      } else {
        blocks[at] = _latest(blocks[at], block);
      }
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

  /// [stored], unless [planned] says something else. What was done to it since
  /// (an answer, a decision) is not a difference.
  static EntityBlock _latest(EntityBlock stored, EntityBlock planned) {
    final same = stored.content == planned.content &&
        stored.kind == planned.kind &&
        (planned.answer == null || stored.answer == planned.answer);
    return same ? stored : planned.copyWith(position: stored.position);
  }

  /// Like [ensureEntity], for a seed with contents: a stored one also gets the
  /// blocks and the header confirmed now, and keeps what else is in it.
  Future<LifeEntity> _ensureSeed(LifeEntity seed, {required bool verifyFirst}) async {
    final stored = verifyFirst ? await _entities.getEntityById(seed.id) : null;
    if (stored == null) return _entities.createEntity(seed);
    final before = {for (final b in stored.blocks) b.id: b};
    final planned = {for (final b in seed.blocks) b.id};
    final blocks = [
      for (final b in seed.blocks)
        if (before[b.id] case final known?) _latest(known, b) else b,
      ...stored.blocks.where((b) => !planned.contains(b.id)),
    ];
    final updated = seed.copyWith(
      blocks: [for (final (i, b) in blocks.indexed) b.copyWith(position: i)],
    );
    final unchanged = stored.title == updated.title &&
        stored.groupId == updated.groupId &&
        stored.semanticRole == updated.semanticRole &&
        stored.currentMode == updated.currentMode &&
        _sameItems(stored.properties, updated.properties) &&
        _sameItems(stored.blocks, updated.blocks);
    return unchanged ? stored : _entities.updateEntity(updated);
  }

  static bool _sameItems(List<Object?> a, List<Object?> b) =>
      a.length == b.length && [for (var i = 0; i < a.length; i++) a[i] == b[i]].every((s) => s);

  /// Child seeds and tasks of [owner], depth first. False when something
  /// could not be stored (the rest is still tried).
  Future<bool> _storeItems(
    SeedDraft draft,
    LifeEntity owner,
    List<PlannedItem> items,
    String path,
    DateTime now,
    List<LifeEntity> created,
  ) async {
    var ok = true;
    var c = 0;
    final store = _tasks;
    if (store != null) {
      final tasks = _tasksOf(draft, items, path);
      try {
        if (tasks.isNotEmpty) await store.storeTasks(owner.id, tasks);
      } catch (e, stackTrace) {
        AppLogger.error('Capture tasks not stored', e, stackTrace);
        ok = false;
      }
    }
    for (final item in items) {
      try {
        switch (item) {
          case PlannedBlock():
          case PlannedTask():
            break;
          case PlannedChild():
            final childPath = '$path/c${c++}';
            final child = await _ensureSeed(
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
            if (!await _storeItems(draft, child, item.items, childPath, now, created)) {
              ok = false;
            }
        }
      } catch (e, stackTrace) {
        AppLogger.error('Capture item not stored', e, stackTrace);
        ok = false;
      }
    }
    return ok;
  }

  /// The tasks among [items], each followed by its sub-tasks, ready to store.
  /// As in the task module, one with sub-tasks is done when they all are.
  List<EntityTaskItem> _tasksOf(SeedDraft draft, List<PlannedItem> items, String path) {
    final out = <EntityTaskItem>[];
    bool done(PlannedTask task) =>
        task.subtasks.isEmpty ? task.done : task.subtasks.every(done);
    void add(PlannedTask task, String place, String? parentId) {
      final id = _idFor(draft, place);
      out.add(EntityTaskItem(
        id: id,
        title: task.title.trim(),
        isDone: done(task),
        dueDate: task.dueDate,
        parentId: parentId,
      ));
      for (final (i, sub) in task.subtasks.indexed) {
        add(sub, '$place.$i', id);
      }
    }

    for (final (i, task) in items.whereType<PlannedTask>().indexed) {
      add(task, '$path/t$i', null);
    }
    return out;
  }

  /// Stores a relation from [source] to [targetId]; for `partOf` also the
  /// living block in the parent, which is returned, unless not wanted.
  Future<LifeEntity?> _link(
    LifeEntity source,
    String targetId,
    RelationType type, {
    bool blocker = false,
    Map<String, dynamic> metadata = const {},
    bool verifyFirst = false,
    bool livingBlock = true,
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
    if (type != RelationType.partOf || !livingBlock) return null;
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
      metadata: mention.isHomeCollection ? const {'home': true} : const {},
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
  List<LifeEntity> _candidates = const [];

  _NameResolver(this._load);

  /// To be called first. Throws when they cannot be read: taking that for "no
  /// such name" would lose links and repeat collections.
  Future<void> load() async => _candidates = await _load();

  void add(LifeEntity entity) => _candidates = [..._candidates, entity];

  LifeEntity? entity(String name) {
    final key = TagResolver.normalize(name);
    final matches = _candidates.where((e) => TagResolver.normalize(e.title) == key).toList();
    return matches.length == 1 ? matches.single : null;
  }

  /// What [ref] stands for, inside [owner] if any. [newId] is the one it would
  /// be created with: an earlier attempt may have done it.
  Future<CollectionMatch> collection(
    CaptureCollectionRef ref,
    CaptureReading reading,
    LifeEntity? owner,
    String newId,
    EntityRelationRepository? relations,
  ) async {
    final ours = _candidates.where((e) => e.id == newId && !e.isArchived).toList();
    if (ours.isNotEmpty) return CollectionMatch.of(ref.name, ours);
    final explicit = CollectionMatch.isExplicit(reading, ref);
    final same = CollectionMatch.named(ref.name, _candidates);
    final ask = relations != null &&
        CollectionMatch.needsOwners(same, ownerId: owner?.id, explicit: explicit);
    return CollectionMatch.of(
      ref.name,
      _candidates,
      ownerId: owner?.id,
      explicit: explicit,
      ownersOf: ask ? await CollectionService.ownersOf(relations, same) : const {},
    );
  }
}
