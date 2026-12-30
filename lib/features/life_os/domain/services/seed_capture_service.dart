import 'package:equatable/equatable.dart';
import 'package:solducci/core/logging/app_logger.dart';
import 'package:solducci/features/life_os/domain/capture/capture_plan.dart';
import 'package:solducci/features/life_os/domain/capture/capture_reader.dart';
import 'package:solducci/features/life_os/domain/capture/capture_refusal.dart';
import 'package:solducci/features/life_os/domain/capture/collection_match.dart';
import 'package:solducci/features/life_os/domain/capture/tag_resolver.dart';
import 'package:solducci/features/life_os/domain/capture/written_text.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/domain/repositories/repositories.dart';
import 'package:solducci/features/life_os/domain/services/collection_schema.dart';
import 'package:solducci/features/life_os/domain/services/collection_service.dart';
import 'package:solducci/features/life_os/domain/services/meta_entities.dart';
import 'package:solducci/features/life_os/domain/services/project_hierarchy_service.dart';
import 'package:uuid/uuid.dart';

/// A saved text being changed: which one, and what in it was written now.
class TextChange {
  final CaptureField field;

  /// The block of [CaptureField.block] and [CaptureField.answer].
  final String? blockId;
  final WrittenText written;

  const TextChange(this.field, this.written, {this.blockId});

  /// What it means.
  CaptureEdit get edit => CaptureEdit.of(written.text, field, written: written.isNew);

  factory TextChange.fromJson(Map<String, dynamic> json) => TextChange(
        CaptureField.values.byName(json['field'] as String),
        WrittenText.fromJson(json['written'] as Map<String, dynamic>),
        blockId: json['block_id'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'field': field.name,
        'block_id': blockId,
        'written': written.toJson(),
      };
}

/// What was confirmed in a field with the capture symbols.
class SeedSubmission {
  /// Identity of the seed (or of the addition), the same for every attempt to
  /// store it.
  final String seedId;
  final String text;
  final List<SeedMention> mentions;

  /// True when an earlier attempt failed and may still have reached the server.
  final bool isRetry;

  /// See [SeedDraft.lineKind] and [SeedDraft.change].
  final CaptureLineKind? lineKind;
  final TextChange? change;

  const SeedSubmission({
    required this.seedId,
    required this.text,
    required this.mentions,
    required this.isRetry,
    this.lineKind,
    this.change,
  });

  /// To be stored on the open entity [into].
  SeedDraft draftInto(LifeEntity into, {String? userId}) => SeedDraft(
        seedId: seedId,
        title: text,
        userId: userId ?? into.userId,
        groupId: into.groupId,
        mentions: mentions,
        into: into.id,
        lineKind: lineKind,
        change: change,
      );
}

/// Everything needed to store what was written: a new seed or, with [into], an
/// addition or a [change] to an entity that is already there.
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

  /// The open entity that receives everything the text says.
  final String? into;

  /// With [into]: what a line without a symbol is.
  final CaptureLineKind? lineKind;

  /// With [into]: the saved text this one replaces.
  final TextChange? change;

  /// What a new seed is part of, besides those in [mentions]. A text without a
  /// title that names nobody is added to it.
  final String? parentId;
  final Map<String, dynamic> parentMetadata;

  /// What is created, when the text does not say.
  final SemanticRole role;

  const SeedDraft({
    required this.seedId,
    required this.title,
    this.userId,
    this.groupId,
    this.description,
    this.mentions = const [],
    this.into,
    this.lineKind,
    this.change,
    this.parentId,
    this.parentMetadata = const {},
    this.role = SemanticRole.seed,
  });

  factory SeedDraft.fromJson(Map<String, dynamic> json) => SeedDraft(
        seedId: json['seed_id'] as String,
        title: json['title'] as String,
        userId: json['user_id'] as String?,
        groupId: json['group_id'] as String?,
        mentions: [
          for (final m in json['mentions'] as List)
            CaptureDraft.mentionFromJson(m as Map<String, dynamic>),
        ],
        into: json['into'] as String?,
        change: json['change'] == null
            ? null
            : TextChange.fromJson(json['change'] as Map<String, dynamic>),
        parentId: json['parent_id'] as String?,
        parentMetadata: Map<String, dynamic>.from(json['parent_metadata'] as Map? ?? const {}),
      );

  /// For the flow of a seed, whose drafts have no [description], [lineKind]
  /// nor [role].
  Map<String, dynamic> toJson() => {
        'seed_id': seedId,
        'title': title,
        'user_id': userId,
        'group_id': groupId,
        'mentions': mentions.map(CaptureDraft.mentionToJson).toList(),
        'into': into,
        'change': change?.toJson(),
        'parent_id': parentId,
        'parent_metadata': parentMetadata,
      };

  /// What the text says, part by part.
  List<CapturePlan> plans({required DateTime now}) {
    final change = this.change;
    if (change != null) return [CapturePlan.ofEdit(change.edit, now: now)];
    final text = into == null ? title : _withoutLoneMentions;
    return [
      for (final r in CaptureReader.readAll(text, into: into != null, lineKind: lineKind))
        CapturePlan.of(r, now: now),
    ];
  }

  /// Without the lines that only name a chosen entity: they are its link.
  String get _withoutLoneMentions {
    final names = {for (final m in mentions) '@${m.entityTitle}'};
    return title.split('\n').where((l) => !names.contains(l.trim())).join('\n');
  }

  /// Whether [link] is the start of a name that was chosen (`@Life OS` is read
  /// as `@Life`), which is linked already.
  bool isChosen(CaptureLink link) => mentions.any((m) =>
      TagResolver.normalize(m.entityTitle) == TagResolver.normalize(link.name) ||
      (m.entityTitle.startsWith('${link.name} ') && title.contains('@${m.entityTitle}')));

  /// The text to store: the typed one, or a generated one when the seed
  /// consists of links only. The collection it goes in says nothing of it.
  static String resolveTitle(String text, List<SeedMention> mentions) {
    final clean = text.trim();
    final links = mentions.where((m) => !m.isHomeCollection);
    if (clean.isNotEmpty || links.isEmpty) return clean;
    return 'Seme collegato a ${links.map((m) => m.entityTitle).join(', ')}';
  }

  /// What is missing to store it, as far as the text alone can tell.
  CaptureRefusal? refusal({required DateTime now}) {
    if (into != null || description != null) return null;
    if (title.trim().isEmpty) return CaptureRefusal.noTitle;
    if (parentId != null || SeedMention.ownerAmong(mentions) != null) return null;
    // Before `---` symbols alone are for the parts after it, which have a title
    final only = this.plans(now: now).singleOrNull;
    return only != null && only.isNameless && only.reading.owner == null
        ? CaptureRefusal.noTitle
        : null;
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
  /// For an addition or a change, the entity it was made to.
  final LifeEntity? seed;
  final List<SeedMention> failedMentions;

  /// Parents whose living blocks were extended, as stored.
  final List<LifeEntity> updatedParents;

  /// A structured capture: every entity it created (seeds of each `---`
  /// part, child seeds), in order.
  final List<LifeEntity> created;

  /// What each of [created] was put in, by its id.
  final Map<String, String> parentOf;

  /// A capture without a title: the existing entity it added to, as stored.
  /// [seed] is then that entity.
  final LifeEntity? appendedTo;

  /// `@Name` written in the text that matched no single entity, and
  /// `<Collection` that matched more than one.
  final List<String> unresolvedNames;

  /// Collections that did not exist and were created for `<Name`.
  final List<LifeEntity> createdCollections;

  /// The tasks stored now, by the entity they are in.
  final Map<String, List<EntityTaskItem>> tasks;

  /// The collection each entity was put in now, by the entity's id.
  final Map<String, LifeEntity> collectionOf;

  /// The blocks this capture wrote in [appendedTo], among those it had.
  final Set<String> addedBlockIds;

  /// [appendedTo] as it was before.
  final LifeEntity? before;

  /// Part of the text (tasks, children, the collection...) is not stored. The
  /// same text must be kept and sent again with the same [SeedDraft.seedId]:
  /// only what is missing is added.
  final bool isIncomplete;

  /// With [SeedCaptureStatus.failed]: nothing was tried, the text needs more.
  final CaptureRefusal? refusal;

  static const incompleteMessage =
      'Salvato solo in parte. Il testo è ancora qui: riprova per aggiungere quello che manca, senza doppioni.';

  const SeedCaptureResult({
    required this.status,
    this.seed,
    this.failedMentions = const [],
    this.updatedParents = const [],
    this.created = const [],
    this.parentOf = const {},
    this.appendedTo,
    this.unresolvedNames = const [],
    this.createdCollections = const [],
    this.tasks = const {},
    this.collectionOf = const {},
    this.addedBlockIds = const {},
    this.before,
    this.isIncomplete = false,
    this.refusal,
  });

  const SeedCaptureResult.failed() : this(status: SeedCaptureStatus.failed);

  const SeedCaptureResult.refused(CaptureRefusal refusal)
      : this(status: SeedCaptureStatus.failed, refusal: refusal);

  /// For the callbacks of a field, which says by itself what is missing.
  void throwIfRefused() {
    if (refusal case final refusal?) throw CaptureRefused(refusal);
  }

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
        parentOf,
        appendedTo,
        unresolvedNames,
        createdCollections,
        tasks,
        collectionOf,
        addedBlockIds,
        before,
        isIncomplete,
        refusal,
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
    if (draft.refusal(now: now) case final refusal?) return SeedCaptureResult.refused(refusal);
    if (draft.description == null) {
      final plans = draft.plans(now: now);
      // The schema of a chosen collection says what the tags are
      final plain = draft.into == null && plans.isEmpty ||
          (plans.length == 1 &&
              draft.parentId == null &&
              draft.role == SemanticRole.seed &&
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
    // `\#foo` is stored as `#foo`: the backslash was only for the reader
    final title = CaptureReader.unescape(CaptureReader.withoutTags(entity.title).trim());
    if (title.isEmpty || title == entity.title) return entity;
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
    final intoId = draft.into;
    final change = draft.change;
    final edit = change?.edit;
    // An addition can be made of links alone
    if (plans.isEmpty) plans = [CapturePlan.of(CaptureReading.empty, now: now)];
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
    // A text that only names somebody needs them
    final only = plans.singleOrNull;
    if (intoId == null && draft.parentId == null && ownerChip == null && only != null) {
      final name = only.isNameless ? only.reading.owner?.name : null;
      if (name != null && resolver.entity(name) == null) {
        return SeedCaptureResult.refused(CaptureRefusal.unknownName(name));
      }
    }

    final createdCollections = <LifeEntity>[];
    final created = <LifeEntity>[];
    final parentOf = <String, String>{};
    final storedTasks = <String, List<EntityTaskItem>>{};
    final collectionOf = <String, LifeEntity>{};
    final addedBlockIds = <String>{};
    LifeEntity? first;
    final updatedParents = <LifeEntity>[];
    final failedMentions = <SeedMention>[];
    final unresolved = <String>{};
    LifeEntity? appendedTo;
    LifeEntity? before;
    var problems = false;

    /// The home collection (`<Moduli`, `@Solducci/Moduli`), or the one to
    /// create for it, [inside] an entity.
    Future<({LifeEntity? found, _NewCollection? toCreate})> homeOf(
      CaptureReading reading,
      LifeEntity? inside,
    ) async {
      if (chosenHome != null) {
        return (found: await _entities.getEntityById(chosenHome.entityId), toCreate: null);
      }
      final ref = reading.collections.firstOrNull;
      if (ref == null) return (found: null, toCreate: null);
      final owner = ref.ownerName == null ? inside : resolver.entity(ref.ownerName!);
      // The same for every part, and for every attempt
      final newId = _idFor(draft, 'col/${TagResolver.normalize(ref.name)}/${owner?.id ?? ''}');
      final match = await resolver.collection(ref, reading, owner, newId, _relations);
      if (match.kind == CollectionMatchKind.ambiguous) unresolved.add(ref.name);
      // Ours from an earlier attempt may still miss its owner
      final ours = match.kind == CollectionMatchKind.creates || match.collection?.id == newId;
      return (
        found: match.collection,
        toCreate: !ours
            ? null
            : (
                collection: CollectionService.newCollection(
                  id: newId,
                  title: ref.name,
                  userId: draft.userId,
                  groupId: draft.groupId,
                ),
                owner: owner,
              ),
      );
    }

    Future<LifeEntity> createCollection(_NewCollection wanted) async {
      final done = createdCollections.where((c) => c.id == wanted.collection.id).firstOrNull;
      if (done != null) return done;
      final collection = await ensureEntity(wanted.collection, verifyFirst: true);
      final inside = wanted.owner;
      if (inside != null) {
        await _link(collection, inside.id, RelationType.partOf,
            verifyFirst: true, livingBlock: false);
      }
      createdCollections.add(collection);
      resolver.add(collection);
      return collection;
    }

    for (var i = 0; i < plans.length; i++) {
      var plan = plans[i];
      final reading = plan.reading;
      final path = 'p$i';

      try {
        // The owner: a "figlio di" chip, else the first `@` of the header.
        final ownerLink = reading.owner;
        LifeEntity? owner;

        /// Added to what was open, not to an entity the text names.
        var toOpen = false;
        if (intoId != null) {
          toOpen = true;
          owner = await _entities.getEntityById(intoId);
          if (owner == null) throw StateError('The entity to change is not there');
        } else if (ownerChip != null) {
          owner = await _entities.getEntityById(ownerChip.entityId);
        } else if (ownerLink != null) {
          owner = resolver.entity(ownerLink.name);
          if (owner == null) unresolved.add(ownerLink.name);
        }

        if (plan.isAddition && owner == null && draft.parentId != null) {
          toOpen = true;
          owner = await _entities.getEntityById(draft.parentId!);
        }
        if (plan.isAddition && owner == null) plan = plan.withTitleFromBody(now: now);
        if (plan.title == null && plan.items.isEmpty && owner == null) continue;

        final LifeEntity target;
        if (plan.isAddition) {
          // No title: the blocks go to the owner.
          final ownerEntity = owner!;
          final lost = [
            // A line that is only a name nobody has: kept as it was written
            if (toOpen && change == null)
              for (final l in reading.links)
                if (l.scope == CaptureScope.header &&
                    !draft.isChosen(l) &&
                    resolver.entity(l.name) == null)
                  PlannedBlock(BlockKind.text, '@${l.name}'),
          ];
          final blocks =
              _blocksFor(draft, [...plan.items, ...lost], path, ownerEntity.blocks, now,
                  written: addedBlockIds);
          var updated = plan
              .applyTo(ownerEntity, templates: await _homeTemplates(ownerEntity, reading))
              .copyWith(blocks: blocks);
          if (change != null) updated = _changed(updated, change, edit!, draft.userId, now);
          target = updated == ownerEntity
              ? ownerEntity
              : await _entities.updateEntity(updated.copyWith(updatedAt: now));
          // The first time, when more parts add to the same one
          if (before?.id != ownerEntity.id) before = ownerEntity;
          appendedTo = target;
          first ??= target;
          final others = <SeedMention>[];
          for (final m in draft.mentions) {
            if (m.entityId == target.id || m.isHomeCollection) continue;
            final known = toOpen &&
                m.relationType == RelationType.relatesTo &&
                await _areLinked(target.id, m.entityId);
            if (!known) others.add(m);
          }
          final links = await linkMentions(target, others,
              verifyFirst: toOpen || isRetry, guardCycles: true);
          failedMentions.addAll(links.failed);
          updatedParents.addAll(links.updatedParents);
          final relations = _relations;
          if (toOpen && relations != null && (chosenHome != null || reading.collections.isNotEmpty)) {
            final home = await homeOf(reading, null);
            final collection =
                home.toCreate != null ? await createCollection(home.toCreate!) : home.found;
            if (collection != null) {
              final member = await CollectionService(
                entityRepository: _entities,
                relationRepository: relations,
              ).addMember(member: target, collection: collection, userId: draft.userId);
              if (member.success) {
                collectionOf[target.id] = collection;
              } else {
                unresolved.add(collection.title);
              }
            }
          }
        } else {
          // Home collection (`<Moduli`, `@Solducci/Moduli`): its schema
          // says which `#Key:value` are its fields.
          final home = await homeOf(reading, owner);
          var collection = home.found;
          final schema = collection == null ? CollectionSchema.empty : CollectionSchema.of(collection);

          final id = i == 0 ? draft.seedId : _idFor(draft, path);
          final entity = plan.applyTo(templates: [for (final f in schema.fields) f.template], LifeEntity(
            id: id,
            userId: draft.userId,
            groupId: draft.groupId,
            title: plan.title!,
            semanticRole: draft.role,
            lifecycleState: LifecycleState.active,
            currentMode:
                draft.role == SemanticRole.collection ? null : OperationMode.exploration,
            createdAt: now,
            updatedAt: now,
          ));
          target = await _ensureSeed(
            entity.copyWith(blocks: _blocksFor(draft, plan.items, path, const [], now)),
            verifyFirst: isRetry || i > 0,
          );
          created.add(target);
          first ??= target;
          final openParent = draft.parentId;
          final parentId = openParent ?? owner?.id;
          if (parentId != null) parentOf[target.id] = parentId;
          if (openParent != null) {
            final parent = await _link(target, openParent, RelationType.partOf,
                metadata: draft.parentMetadata, verifyFirst: isRetry);
            if (parent != null) updatedParents.add(parent);
          }
          final mentions = [
            for (final m in draft.mentions)
              if (m.entityId != openParent) m,
          ];
          final links = await linkMentions(target, mentions, verifyFirst: isRetry);
          failedMentions.addAll(links.failed);
          updatedParents.addAll(links.updatedParents);

          // A typed owner (`@Solducci` in the header) when there is no chip.
          if (ownerChip == null && owner != null && owner.id != openParent) {
            final parent = await _link(target, owner.id, RelationType.partOf, verifyFirst: isRetry);
            if (parent != null) updatedParents.add(parent);
          }
          if (home.toCreate != null && _relations != null) {
            collection = await createCollection(home.toCreate!);
          }
          if (collection != null && chosenHome == null) {
            await _link(target, collection.id, RelationType.memberOf,
                metadata: const {'home': true}, verifyFirst: isRetry);
          }
          if (collection != null) collectionOf[target.id] = collection;
        }

        // `@~Name`, `@!Name` and `@Name` written inside the text.
        for (final link in reading.links) {
          if (link.isOwner || draft.isChosen(link)) continue;
          final other = resolver.entity(link.name);
          if (other == null) {
            unresolved.add(link.name);
            continue;
          }
          if (other.id == target.id || draft.mentions.any((m) => m.entityId == other.id)) continue;
          final blocker = link.modifier == LinkModifier.blocker;
          if (toOpen && !blocker && await _areLinked(target.id, other.id)) continue;
          await _link(
            target,
            other.id,
            RelationType.relatesTo,
            blocker: blocker,
            verifyFirst: toOpen || isRetry,
          );
        }

        final ok = await _storeItems(
            draft, target, plan.items, path, now, created, parentOf, storedTasks);
        if (!ok) {
          problems = true;
        } else if (change != null && edit!.isGone) {
          // It is a task now: gone only once that is stored
          final stored = await _entities.getEntityById(target.id) ?? target;
          final kept = [
            for (final b in stored.blocks)
              if (b.id != change.blockId || b.linkedEntityId != null || b.answer != null) b,
          ];
          if (kept.length != stored.blocks.length) {
            appendedTo = first = await _entities.updateEntity(stored.copyWith(blocks: kept));
          }
        }
      } catch (e, stackTrace) {
        AppLogger.error('Structured capture not stored', e, stackTrace);
        if (i == 0 && created.isEmpty && appendedTo == null) return const SeedCaptureResult.failed();
        problems = true;
      }
    }

    final seed = first;
    if (seed == null) {
      // The one chosen is not there anymore
      return !problems && ownerChip != null
          ? SeedCaptureResult.refused(CaptureRefusal.unknownName(ownerChip.entityTitle))
          : const SeedCaptureResult.failed();
    }
    return SeedCaptureResult(
      status: problems || failedMentions.isNotEmpty ? SeedCaptureStatus.partial : SeedCaptureStatus.saved,
      seed: seed,
      failedMentions: failedMentions,
      updatedParents: updatedParents,
      created: created,
      parentOf: parentOf,
      appendedTo: appendedTo,
      unresolvedNames: unresolved.toList(),
      createdCollections: createdCollections,
      tasks: storedTasks,
      collectionOf: collectionOf,
      addedBlockIds: addedBlockIds,
      before: before?.id == appendedTo?.id ? before : null,
      isIncomplete: problems,
    );
  }

  /// [entity] with the saved text of [change] as it is now.
  static LifeEntity _changed(
    LifeEntity entity,
    TextChange change,
    CaptureEdit edit,
    String? userId,
    DateTime now,
  ) {
    final text = edit.text;
    switch (change.field) {
      case CaptureField.title:
        return text == null || text.isEmpty ? entity : entity.copyWith(title: text);
      case CaptureField.description:
        return entity.copyWith(description: text);
      case CaptureField.note:
        final empty = text == null || text.isEmpty;
        return entity.copyWith(
          customMetadata: ResumeNote.writeInto(
            entity.customMetadata,
            empty ? null : ResumeNote(text, now, userId),
          ),
        );
      case CaptureField.answer:
        final empty = text == null || text.isEmpty;
        return entity.copyWith(blocks: [
          for (final b in entity.blocks)
            b.id != change.blockId
                ? b
                : b.copyWith(
                    answer: () => empty ? null : text,
                    status: () => empty ? BlockStatus.open : BlockStatus.answered,
                    updatedAt: now,
                  ),
        ]);
      case CaptureField.block:
        final kind = edit.kind;
        EntityBlock changed(EntityBlock b) {
          final next = b.copyWith(
            content: text == null || text.isEmpty ? null : text,
            kind: kind,
            status: kind == BlockKind.question ? () => b.status ?? BlockStatus.open : null,
          );
          return next == b ? b : next.copyWith(updatedAt: now);
        }

        if (entity.blocks.any((b) => b.id == change.blockId)) {
          return entity.copyWith(blocks: [
            for (final b in entity.blocks) b.id == change.blockId ? changed(b) : b,
          ]);
        }
        // Removed elsewhere meanwhile: what was written is not thrown away
        if (text == null || text.isEmpty) return entity;
        return entity.copyWith(blocks: [
          ...entity.blocks,
          changed(EntityBlock(
            id: change.blockId!,
            content: text,
            position: entity.blocks.length,
            createdAt: now,
          )),
        ]);
    }
  }

  /// The fields of the collection [entity] lives in, which say what the
  /// `#Key:value` of [reading] are.
  Future<List<PropertyTemplate>> _homeTemplates(LifeEntity entity, CaptureReading reading) async {
    final relations = _relations;
    if (relations == null || reading.tags.every((t) => t.key == null)) return const [];
    final home = (await relations.getRelationsForSource(entity.id))
        .where((r) => r.relationType == RelationType.memberOf && r.metadata['home'] == true)
        .firstOrNull;
    final collection = home == null ? null : await _entities.getEntityById(home.targetId);
    if (collection == null) return const [];
    return [for (final f in CollectionSchema.of(collection).fields) f.template];
  }

  /// Whether there is any link between the two, in either direction.
  Future<bool> _areLinked(String a, String b) async {
    final relations = _relations;
    if (relations == null) return false;
    if ((await relations.getRelationsForSource(a)).any((r) => r.targetId == b)) return true;
    return (await relations.getRelationsForSource(b)).any((r) => r.targetId == a);
  }

  /// [existing] blocks followed by the planned blocks not stored yet (and,
  /// without a task gateway, the tasks as text). One stored by an earlier
  /// attempt with other words takes those confirmed now. The ids of the planned
  /// ones go in [written].
  List<EntityBlock> _blocksFor(
    SeedDraft draft,
    List<PlannedItem> items,
    String path,
    List<EntityBlock> existing,
    DateTime now, {
    Set<String>? written,
  }) {
    final blocks = [...existing];
    var k = 0;
    void add(String content, {BlockKind kind = BlockKind.text, BlockStatus? status, String? answer}) {
      final id = _idFor(draft, '$path/b${k++}');
      written?.add(id);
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
    Map<String, String> parentOf,
    Map<String, List<EntityTaskItem>> storedTasks,
  ) async {
    var ok = true;
    var c = 0;
    final store = _tasks;
    if (store != null) {
      final tasks = _tasksOf(draft, items, path);
      try {
        if (tasks.isNotEmpty) {
          await store.storeTasks(owner.id, tasks);
          storedTasks.putIfAbsent(owner.id, () => []).addAll(tasks);
        }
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
            parentOf[child.id] = owner.id;
            await _link(child, owner.id, RelationType.partOf, verifyFirst: true);
            if (!await _storeItems(
                draft, child, item.items, childPath, now, created, parentOf, storedTasks)) {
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
      final existing = stored
          .where((r) =>
              r.targetId == relation.targetId &&
              r.targetType == relation.targetType &&
              r.relationType == relation.relationType)
          .firstOrNull;
      if (existing != null) {
        if (relation.isBlocker && !existing.isBlocker) {
          await relations.updateRelation(
            existing.copyWith(contextStatus: () => ContextStatus.blocker),
          );
        }
        return;
      }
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

/// A collection to create, and the entity it goes in.
typedef _NewCollection = ({LifeEntity collection, LifeEntity? owner});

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
