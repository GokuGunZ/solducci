import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/domain/repositories/repositories.dart';
import 'package:solducci/features/life_os/domain/services/collection_schema.dart';
import 'package:solducci/features/life_os/domain/services/collection_service.dart';
import 'package:solducci/features/life_os/domain/services/meta_entities.dart';
import 'package:solducci/features/life_os/domain/services/project_hierarchy_service.dart';
import 'package:solducci/features/life_os/domain/services/seed_capture_service.dart';
import 'package:solducci/features/life_os/domain/capture/capture_plan.dart';
import 'package:solducci/features/life_os/domain/capture/capture_refusal.dart';
import 'package:solducci/features/life_os/presentation/widgets/symbol_input.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import 'entity_vitrine_state.dart';

class EntityVitrineCubit extends Cubit<EntityVitrineState> {
  final LifeEntityRepository _entityRepository;
  final EntityRelationRepository _relationRepository;
  final UserEntityOverlayRepository _overlayRepository;
  final EntityTaskGateway? _taskGateway;
  final String entityId;
  final String? _injectedUserId;
  final _uuid = const Uuid();

  EntityVitrineCubit({
    required this.entityId,
    required LifeEntityRepository entityRepository,
    required EntityRelationRepository relationRepository,
    required UserEntityOverlayRepository overlayRepository,
    EntityTaskGateway? taskGateway,
    LifeEntity? initialEntity,
    String? currentUserId,
  })  : _entityRepository = entityRepository,
        _taskGateway = taskGateway,
        _relationRepository = relationRepository,
        _overlayRepository = overlayRepository,
        _injectedUserId = currentUserId,
        super(EntityVitrineState(
          status: initialEntity != null ? VitrineStatus.success : VitrineStatus.initial,
          entity: initialEntity,
        ));

  String? get _currentUserId {
    if (_injectedUserId != null) return _injectedUserId;
    try {
      return Supabase.instance.client.auth.currentUser?.id;
    } catch (_) {
      return 'local-user';
    }
  }

  /// Loads full entity, relations, and personal overlay in parallel for minimal latency.
  Future<void> load() async {
    emit(state.copyWith(status: VitrineStatus.loading, errorMessage: () => null));

    try {
      // Run all independent root queries in parallel (eliminates sequential round-trips)
      final entityFuture = _entityRepository.getEntityById(entityId);
      final outgoingFuture = _relationRepository
          .getRelationsForSource(entityId)
          .catchError((_) => const <EntityRelation>[]);
      final incomingFuture = _relationRepository
          .getRelationsForTarget(entityId, TargetType.entity)
          .catchError((_) => const <EntityRelation>[]);
      final overlayFuture = _overlayRepository
          .getOverlay(entityId)
          .catchError((_) => null);
      final tasksFuture = _loadTasks();

      final results = await Future.wait<dynamic>([
        entityFuture,
        outgoingFuture,
        incomingFuture,
        overlayFuture,
        tasksFuture,
      ]);

      final entity = results[0] as LifeEntity?;
      if (entity == null) {
        emit(state.copyWith(
          status: VitrineStatus.failure,
          errorMessage: () => 'Entità non trovata.',
        ));
        return;
      }

      final relations = results[1] as List<EntityRelation>;
      final incomingRelations = results[2] as List<EntityRelation>;
      final overlay = results[3] as UserEntityOverlay?;
      final tasks = results[4] as List<EntityTaskItem>;

      final connectedEntities = await _resolveConnectedEntities(
        outgoing: relations,
        incoming: incomingRelations,
      );

      final directChildIds = connectedEntities
          .where((c) => !c.isOutgoing && c.relation.relationType == RelationType.partOf)
          .map((c) => c.entity.id)
          .toList();
      final primaryParentId = connectedEntities
          .where((c) => c.isOutgoing && c.relation.relationType == RelationType.partOf)
          .map((c) => c.entity.id)
          .firstOrNull;
      final extra = await Future.wait<dynamic>([
        _resolveFirstLevelSubChildren(directChildIds),
        primaryParentId != null
            ? _resolveSiblings(primaryParentId, entity)
            : Future.value(const <LifeEntity>[]),
      ]);
      final subChildrenByChildId = extra[0] as Map<String, List<LifeEntity>>;
      final siblingEntities = extra[1] as List<LifeEntity>;

      emit(state.copyWith(
        status: VitrineStatus.success,
        entity: entity,
        relations: relations,
        incomingRelations: incomingRelations,
        connectedEntities: connectedEntities,
        siblingEntities: siblingEntities,
        subChildrenByChildId: subChildrenByChildId,
        tasks: tasks,
        overlay: overlay,
        errorMessage: () => null,
      ));
    } catch (e) {
      emit(state.copyWith(
        status: VitrineStatus.failure,
        errorMessage: () => 'Errore durante il caricamento: $e',
      ));
    }
  }

  Future<List<LifeEntity>> _resolveSiblings(
    String parentId,
    LifeEntity current,
  ) async {
    try {
      final parentIncoming = await _relationRepository.getRelationsForTarget(
        parentId,
        TargetType.entity,
      );
      final siblingIds = parentIncoming
          .where((r) => r.relationType == RelationType.partOf && r.sourceId != current.id)
          .map((r) => r.sourceId)
          .toSet();
      if (siblingIds.isEmpty) return [current];
      final fetched = await Future.wait(
        siblingIds.map((id) => _entityRepository.getEntityById(id)),
      );
      final others = fetched.whereType<LifeEntity>().where((e) => e.isActive).toList();
      return [current, ...others];
    } catch (_) {
      return [current];
    }
  }

  /// Sets the semantic role, leaving currentMode strictly untouched (Step 2.1 Rule)
  Future<bool> setRole(SemanticRole role) async {
    final current = state.entity;
    if (current == null) return false;

    emit(state.copyWith(isSaving: true, errorMessage: () => null));

    final updated = current.copyWith(
      semanticRole: role,
      updatedAt: DateTime.now(),
    );

    try {
      final saved = await _entityRepository.updateEntity(updated);
      emit(state.copyWith(
        isSaving: false,
        entity: saved,
        successMessage: () => 'Natura aggiornata.',
      ));
      return true;
    } catch (e) {
      emit(state.copyWith(
        isSaving: false,
        errorMessage: () => 'Impossibile aggiornare: connessione assente o errore di rete.',
      ));
      return false;
    }
  }

  /// Sets the current operational mode, leaving semanticRole strictly untouched (Step 2.1 Rule)
  Future<bool> setMode(OperationMode? mode) async {
    final current = state.entity;
    if (current == null) return false;

    emit(state.copyWith(isSaving: true, errorMessage: () => null));

    final updated = current.copyWith(
      currentMode: () => mode,
      updatedAt: DateTime.now(),
    );

    try {
      final saved = await _entityRepository.updateEntity(updated);
      emit(state.copyWith(
        isSaving: false,
        entity: saved,
        successMessage: () => mode == null
            ? 'Modalità rimossa (a riposo).'
            : 'Modalità operativa aggiornata.',
      ));
      return true;
    } catch (e) {
      emit(state.copyWith(
        isSaving: false,
        errorMessage: () => 'Impossibile aggiornare: connessione assente o errore di rete.',
      ));
      return false;
    }
  }

  /// Human intention adapter respecting strict Role / Mode orthogonality (Step 2.1)
  Future<bool> applyIntention(HumanIntention intention) async {
    switch (intention) {
      case HumanIntention.explore:
        // "Esplora" sets currentMode to exploration WITHOUT altering semanticRole
        return setMode(OperationMode.exploration);
      case HumanIntention.treatAsProject:
        // "Trattalo come progetto" sets semanticRole to project WITHOUT forcing mode
        return setRole(SemanticRole.project);
      case HumanIntention.cultivatePractice:
        // "Coltivalo come pratica" sets semanticRole to practice WITHOUT forcing mode
        return setRole(SemanticRole.practice);
      case HumanIntention.organizeKnowledge:
        // "Organizzalo come conoscenza" sets semanticRole to concept WITHOUT forcing mode
        return setRole(SemanticRole.concept);
      case HumanIntention.keepAsSeed:
        // "Lascialo come seme" sets semanticRole to seed WITHOUT forcing mode
        return setRole(SemanticRole.seed);
    }
  }

  /// Updates title or description
  Future<bool> updateDetails({required String title, String? description}) async {
    final current = state.entity;
    if (current == null) return false;

    final cleanTitle = title.trim();
    if (cleanTitle.isEmpty) {
      emit(state.copyWith(errorMessage: () => 'Il titolo non può essere vuoto.'));
      return false;
    }

    emit(state.copyWith(isSaving: true, errorMessage: () => null));

    final updated = current.copyWith(
      title: cleanTitle,
      description: description?.trim().isEmpty == true ? null : description?.trim(),
      updatedAt: DateTime.now(),
    );

    try {
      final saved = await _entityRepository.updateEntity(updated);
      emit(state.copyWith(
        isSaving: false,
        entity: saved,
        successMessage: () => 'Modifiche salvate.',
      ));
      return true;
    } catch (e) {
      emit(state.copyWith(
        isSaving: false,
        errorMessage: () => 'Impossibile salvare: connessione assente o errore di rete.',
      ));
      return false;
    }
  }

  /// Removes the note on where work stopped, once taken up again.
  Future<bool> clearResumeNote() async {
    final current = state.entity;
    if (current == null || ResumeNote.readFrom(current.customMetadata) == null) return false;
    try {
      final saved = await _entityRepository.updateEntity(current.copyWith(
        customMetadata: ResumeNote.writeInto(current.customMetadata, null),
      ));
      emit(state.copyWith(entity: saved));
      return true;
    } catch (_) {
      emit(state.copyWith(errorMessage: () => 'Impossibile togliere il segno: verifica la connessione.'));
      return false;
    }
  }

  /// Toggles personal Weekly Rail status (Amendment B)
  Future<bool> toggleWeeklyRail() async {
    final userId = _currentUserId;
    if (userId == null) return false;

    emit(state.copyWith(isSaving: true, errorMessage: () => null));

    final currentOverlay = state.overlay;
    final newRailState = !(currentOverlay?.isInWeeklyRail ?? false);

    final overlayToSave = (currentOverlay ??
            UserEntityOverlay(
              entityId: entityId,
              userId: userId,
              updatedAt: DateTime.now(),
            ))
        .copyWith(
      isInWeeklyRail: newRailState,
      updatedAt: DateTime.now(),
    );

    try {
      final saved = await _overlayRepository.saveOverlay(overlayToSave);
      emit(state.copyWith(
        isSaving: false,
        overlay: saved,
        successMessage: () => newRailState
            ? 'Aggiunto al Weekly Rail.'
            : 'Rimosso dal Weekly Rail.',
      ));
      return true;
    } catch (e) {
      emit(state.copyWith(
        isSaving: false,
        errorMessage: () => 'Impossibile aggiornare Weekly Rail: verifica la connessione.',
      ));
      return false;
    }
  }

  /// The names a field of this entity can use, in its own context.
  SymbolSource get symbolSource => SymbolSource(
        relations: _relationRepository,
        load: () => SymbolSource.of(
          _entityRepository,
          _relationRepository,
          groupId: state.entity?.groupId,
          except: entityId,
        ).load(),
      );

  SeedCaptureService get _capture => SeedCaptureService(
        entityRepository: _entityRepository,
        relationRepository: _relationRepository,
        taskGateway: _taskGateway,
      );

  /// Stores what was written in a field of this entity: an addition, or a change
  /// to one of its texts. The one way in for both. When false, the same
  /// [submission] can be sent again: only what is missing is added.
  Future<bool> write(SeedSubmission submission) async {
    final current = state.entity;
    if (current == null) return false;
    if ((submission.change?.written.isUnchanged ?? false) && submission.mentions.isEmpty) {
      return true;
    }
    if (!isClosed) emit(state.copyWith(isSaving: true, errorMessage: () => null));
    final draft = submission.draftInto(current, userId: _currentUserId);
    final result = await _capture.capture(draft, isRetry: submission.isRetry);
    if (isClosed) return result.isDone && result.failedMentions.isEmpty;

    final saved = result.appendedTo;
    if (saved == null) {
      emit(state.copyWith(
        isSaving: false,
        errorMessage: () => 'Impossibile salvare: verifica la connessione. Il testo è ancora qui.',
      ));
      return false;
    }
    emit(state.copyWith(entity: saved));
    final onlyBlocks = submission.mentions.isEmpty &&
        draft.plans(now: DateTime.now()).every((p) =>
            p.reading.links.isEmpty &&
            p.reading.collections.isEmpty &&
            p.items.every((i) => i is PlannedBlock));
    if (!onlyBlocks) await load();
    if (isClosed) return true;
    final done = result.isDone && result.failedMentions.isEmpty;
    emit(state.copyWith(
      isSaving: false,
      errorMessage: () => done ? null : SeedCaptureResult.incompleteMessage,
      successMessage: () => !done || result.unresolvedNames.isEmpty
          ? null
          : 'Non collegato: ${result.unresolvedNames.join(', ')}. Il nome non è di una sola entità.',
    ));
    return done;
  }

  /// Appends a new living content block to the entity (INT-D015)
  Future<bool> addBlock(String content) async {
    final current = state.entity;
    if (current == null) return false;

    final cleanText = content.trim();
    if (cleanText.isEmpty) return false;

    emit(state.copyWith(isSaving: true, errorMessage: () => null));

    final newBlock = EntityBlock(
      id: _uuid.v4(),
      content: cleanText,
      position: current.blocks.length,
      createdAt: DateTime.now(),
    );

    final updated = current.copyWith(
      blocks: [...current.blocks, newBlock],
      updatedAt: DateTime.now(),
    );

    try {
      final saved = await _entityRepository.updateEntity(updated);
      emit(state.copyWith(
        isSaving: false,
        entity: saved,
      ));
      return true;
    } catch (e) {
      emit(state.copyWith(
        isSaving: false,
        errorMessage: () => 'Impossibile aggiungere pensiero: verifica la connessione.',
      ));
      return false;
    }
  }

  /// Updates the text of an existing content block
  Future<bool> updateBlock(String blockId, String content) async {
    final current = state.entity;
    if (current == null) return false;

    final cleanText = content.trim();
    if (cleanText.isEmpty) return deleteBlock(blockId);

    final updatedBlocks = current.blocks.map((b) {
      if (b.id == blockId) {
        return b.copyWith(content: cleanText, updatedAt: DateTime.now());
      }
      return b;
    }).toList();

    final updated = current.copyWith(
      blocks: updatedBlocks,
      updatedAt: DateTime.now(),
    );

    try {
      final saved = await _entityRepository.updateEntity(updated);
      emit(state.copyWith(entity: saved));
      return true;
    } catch (e) {
      emit(state.copyWith(
        errorMessage: () => 'Impossibile aggiornare il blocco.',
      ));
      return false;
    }
  }

  /// Deletes a content block
  Future<bool> deleteBlock(String blockId) async {
    final current = state.entity;
    if (current == null) return false;

    final updatedBlocks = current.blocks.where((b) => b.id != blockId).toList();
    final updated = current.copyWith(
      blocks: updatedBlocks,
      updatedAt: DateTime.now(),
    );

    try {
      final saved = await _entityRepository.updateEntity(updated);
      emit(state.copyWith(entity: saved));
      return true;
    } catch (e) {
      emit(state.copyWith(
        errorMessage: () => 'Impossibile eliminare il blocco.',
      ));
      return false;
    }
  }

  /// Adds or updates a progressive property (INT-D016)
  /// Reuses existing key if present; preserves all other properties.
  Future<bool> addOrUpdateProperty(EntityProperty property) async {
    final current = state.entity;
    if (current == null) return false;

    emit(state.copyWith(isSaving: true, errorMessage: () => null));

    final updated = current.upsertProperty(property);

    try {
      final saved = await _entityRepository.updateEntity(updated);
      emit(state.copyWith(
        isSaving: false,
        entity: saved,
      ));
      return true;
    } catch (e) {
      emit(state.copyWith(
        isSaving: false,
        errorMessage: () => 'Impossibile salvare la proprietà.',
      ));
      return false;
    }
  }

  /// Removes a progressive property by key
  Future<bool> removeProperty(String key) async {
    final current = state.entity;
    if (current == null) return false;

    final updated = current.removeProperty(key);

    try {
      final saved = await _entityRepository.updateEntity(updated);
      emit(state.copyWith(entity: saved));
      return true;
    } catch (e) {
      emit(state.copyWith(
        errorMessage: () => 'Impossibile rimuovere la proprietà.',
      ));
      return false;
    }
  }

  /// Resolves bilateral connected LifeEntity items from outgoing and incoming relations.
  Future<List<ConnectedEntityItem>> _resolveConnectedEntities({
    required List<EntityRelation> outgoing,
    required List<EntityRelation> incoming,
  }) async {
    final Map<String, ({EntityRelation relation, bool isOutgoing})> edgeByOtherId = {};

    for (final rel in outgoing) {
      if (rel.targetType == TargetType.entity && rel.targetId != entityId) {
        final existing = edgeByOtherId[rel.targetId];
        if (existing == null ||
            (rel.relationType == RelationType.partOf &&
                existing.relation.relationType != RelationType.partOf)) {
          edgeByOtherId[rel.targetId] = (relation: rel, isOutgoing: true);
        }
      }
    }
    for (final rel in incoming) {
      if (rel.sourceType == TargetType.entity && rel.sourceId != entityId) {
        final existing = edgeByOtherId[rel.sourceId];
        if (existing == null ||
            (rel.relationType == RelationType.partOf &&
                existing.relation.relationType != RelationType.partOf)) {
          edgeByOtherId[rel.sourceId] = (relation: rel, isOutgoing: false);
        }
      }
    }

    if (edgeByOtherId.isEmpty) return const [];

    final items = <ConnectedEntityItem>[];
    final futures = edgeByOtherId.entries.map((entry) async {
      try {
        final other = await _entityRepository.getEntityById(entry.key);
        if (other != null) {
          return ConnectedEntityItem(
            entity: other,
            relation: entry.value.relation,
            isOutgoing: entry.value.isOutgoing,
          );
        }
      } catch (_) {}
      return null;
    });

    final resolved = await Future.wait(futures);
    for (final item in resolved) {
      if (item != null) items.add(item);
    }
    items.sort((a, b) => b.relation.createdAt.compareTo(a.relation.createdAt));
    return items;
  }

  /// Batch-resolves 1st-level children for each direct child node (used in Flusso Evolutivo).
  Future<Map<String, List<LifeEntity>>> _resolveFirstLevelSubChildren(
    List<String> directChildIds,
  ) async {
    if (directChildIds.isEmpty) return const {};

    final result = <String, List<LifeEntity>>{};
    await Future.wait(directChildIds.map((childId) async {
      try {
        final rels = await _relationRepository.getRelationsForTarget(childId, TargetType.entity);
        final subIds = rels
            .where((r) => r.relationType == RelationType.partOf && r.sourceId != entityId)
            .map((r) => r.sourceId)
            .toSet()
            .toList();
        if (subIds.isEmpty) return;

        final entities = await Future.wait(subIds.map((id) async {
          try {
            return await _entityRepository.getEntityById(id);
          } catch (_) {
            return null;
          }
        }));
        final resolved = entities.whereType<LifeEntity>().toList()
          ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
        if (resolved.isNotEmpty) {
          result[childId] = resolved;
        }
      } catch (_) {}
    }));
    return result;
  }

  /// Resolves the child entity associated with a content block (if it represents a sub-node).
  ConnectedEntityItem? findLinkedSubNodeForBlock(EntityBlock block) {
    // 1. Direct linkedEntityId match
    if (block.linkedEntityId != null && block.linkedEntityId!.isNotEmpty) {
      for (final item in state.connectedEntities) {
        if (item.entity.id == block.linkedEntityId) {
          return item;
        }
      }
    }

    // 2. Fallback for legacy blocks without linkedEntityId: match incoming part_of children by title
    final cleanContent = block.content.trim().toLowerCase();
    for (final item in state.connectedEntities) {
      if (!item.isOutgoing &&
          item.relation.relationType == RelationType.partOf &&
          item.entity.title.trim().toLowerCase() == cleanContent) {
        return item;
      }
    }
    return null;
  }

  /// Toggles favorite status on this entity
  Future<bool> toggleFavorite() async {
    final current = state.entity;
    if (current == null) return false;

    final nextFav = !current.isFavorite;
    emit(state.copyWith(isSaving: true, errorMessage: () => null));

    final updated = current.copyWith(
      isFavorite: nextFav,
      updatedAt: DateTime.now(),
    );

    try {
      final saved = await _entityRepository.updateEntity(updated);
      emit(state.copyWith(
        isSaving: false,
        entity: saved,
        successMessage: () => nextFav ? 'Aggiunto ai Preferiti.' : 'Rimosso dai Preferiti.',
      ));
      return true;
    } catch (e) {
      emit(state.copyWith(
        isSaving: false,
        errorMessage: () => 'Impossibile aggiornare i preferiti.',
      ));
      return false;
    }
  }

  /// Creates a connection between this entity and [targetEntity].
  ///
  /// When [relationType] is [RelationType.partOf], [targetEntity] becomes a
  /// child (`sourceId: targetEntity.id -> targetId: entityId`) so genealogy and
  /// graph views stay consistent. Otherwise the edge goes from `entityId` to
  /// `targetEntity.id` with optional [metadata] (e.g. property/collection info).
  Future<bool> addConnection(
    LifeEntity targetEntity, {
    RelationType relationType = RelationType.relatesTo,
    ContextStatus? contextStatus,
    Map<String, dynamic> metadata = const {},
  }) async {
    if (targetEntity.id == entityId) return false;
    final userId = _currentUserId ?? '';

    emit(state.copyWith(isSaving: true, errorMessage: () => null));
    try {
      final isChild = relationType == RelationType.partOf;
      if (isChild) {
        final cycle = await ProjectHierarchyService(
          entityRepository: _entityRepository,
          relationRepository: _relationRepository,
        ).wouldCreateCycle(childId: targetEntity.id, parentId: entityId);
        if (cycle) {
          emit(state.copyWith(
            isSaving: false,
            errorMessage: () =>
                '"${targetEntity.title}" contiene già questa entità: non può diventarne figlio.',
          ));
          return false;
        }
      }
      final rel = EntityRelation(
        id: _uuid.v4(),
        userId: userId,
        sourceId: isChild ? targetEntity.id : entityId,
        targetType: TargetType.entity,
        targetId: isChild ? entityId : targetEntity.id,
        relationType: relationType,
        contextStatus: contextStatus,
        metadata: metadata,
        createdAt: DateTime.now(),
      );
      await _relationRepository.createRelation(rel);
      await load();
      final label = metadata['property_label'] as String?;
      emit(state.copyWith(
        isSaving: false,
        successMessage: () => label != null && label.isNotEmpty
            ? 'Collegato "${targetEntity.title}" come $label.'
            : 'Connessione aggiunta con "${targetEntity.title}".',
      ));
      return true;
    } catch (e) {
      emit(state.copyWith(
        isSaving: false,
        errorMessage: () => 'Impossibile creare la connessione.',
      ));
      return false;
    }
  }

  /// An `@Name` picked while editing a text: links it unless it already is.
  /// `@!Name` ([blocker]) also marks an existing link as a blocker.
  Future<bool> connectMention(LifeEntity target, {bool blocker = false}) async {
    if (target.id == entityId) return false;
    if (!blocker) {
      if (state.connectedEntities.any((c) => c.entity.id == target.id)) return true;
      return addConnection(target);
    }
    try {
      final existing = (await _relationRepository.getRelationsForSource(entityId))
          .where((r) =>
              r.targetType == TargetType.entity &&
              r.targetId == target.id &&
              r.relationType == RelationType.relatesTo)
          .firstOrNull;
      if (existing == null) return addConnection(target, contextStatus: ContextStatus.blocker);
      if (!existing.isBlocker) {
        await _relationRepository
            .updateRelation(existing.copyWith(contextStatus: () => ContextStatus.blocker));
        await load();
      }
      return true;
    } catch (_) {
      emit(state.copyWith(errorMessage: () => 'Impossibile creare la connessione.'));
      return false;
    }
  }

  // ---------------------------------------------------------------------------
  // MetaEntità: typed blocks and tasks
  // ---------------------------------------------------------------------------

  Future<List<EntityTaskItem>> _loadTasks() async {
    final gateway = _taskGateway;
    if (gateway == null) return const [];
    try {
      return await gateway.tasksFor(entityId);
    } catch (_) {
      return const [];
    }
  }

  /// Tasks of other entities (this one's children), by entity.
  Future<Map<String, List<EntityTaskItem>>> loadTasksOf(Iterable<LifeEntity> entities) async {
    final gateway = _taskGateway;
    if (gateway == null) return const {};
    return gateway.tasksForAll([for (final e in entities) e.id]);
  }

  /// Whether tasks can be read and created here.
  bool get supportsTasks => _taskGateway != null;

  Future<bool> _saveBlocks(List<EntityBlock> blocks, String failure) async {
    final current = state.entity;
    if (current == null) return false;
    emit(state.copyWith(isSaving: true, errorMessage: () => null));
    try {
      final saved = await _entityRepository.updateEntity(
        current.copyWith(blocks: blocks, updatedAt: DateTime.now()),
      );
      emit(state.copyWith(isSaving: false, entity: saved));
      return true;
    } catch (e) {
      emit(state.copyWith(isSaving: false, errorMessage: () => failure));
      return false;
    }
  }

  List<EntityBlock> _mapBlock(String blockId, EntityBlock Function(EntityBlock) change) => [
        for (final b in state.entity?.blocks ?? const <EntityBlock>[])
          b.id == blockId ? change(b) : b,
      ];

  /// Appends a typed block: a question starts open.
  Future<bool> addTypedBlock(BlockKind kind, String content) async {
    final current = state.entity;
    final text = content.trim();
    if (current == null || text.isEmpty) return false;
    final now = DateTime.now();
    return _saveBlocks([
      ...current.blocks,
      EntityBlock(
        id: _uuid.v4(),
        content: text,
        position: current.blocks.length,
        createdAt: now,
        kind: kind,
        status: kind == BlockKind.question ? BlockStatus.open : null,
      ),
    ], 'Impossibile aggiungere il blocco.');
  }

  /// Turns an existing block into [kind] (questions start open).
  Future<bool> setBlockKind(String blockId, BlockKind kind) => _saveBlocks(
        _mapBlock(
          blockId,
          (b) => b.copyWith(
            kind: kind,
            status: () => kind == BlockKind.question ? (b.status ?? BlockStatus.open) : null,
            updatedAt: DateTime.now(),
          ),
        ),
        'Impossibile cambiare il tipo del blocco.',
      );

  /// Answers a question inline and closes it; an empty answer reopens it.
  Future<bool> answerQuestion(String blockId, String answer) {
    final text = answer.trim();
    return _saveBlocks(
      _mapBlock(
        blockId,
        (b) => b.copyWith(
          answer: () => text.isEmpty ? null : text,
          status: () => text.isEmpty ? BlockStatus.open : BlockStatus.answered,
          updatedAt: DateTime.now(),
        ),
      ),
      'Impossibile salvare la risposta.',
    );
  }

  /// Marks a question answered or open again, keeping any answer text.
  Future<bool> setQuestionOpen(String blockId, bool open) => _saveBlocks(
        _mapBlock(
          blockId,
          (b) => b.copyWith(
            status: () => open ? BlockStatus.open : BlockStatus.answered,
            updatedAt: DateTime.now(),
          ),
        ),
        'Impossibile aggiornare la domanda.',
      );

  /// A question (or decision) that grew: becomes a child seed; the block
  /// stays as the link to it.
  Future<bool> promoteBlock(String blockId) async {
    final current = state.entity;
    final block = current?.blocks.where((b) => b.id == blockId).firstOrNull;
    if (current == null || block == null || block.linkedEntityId != null) return false;
    final now = DateTime.now();
    try {
      final child = await _entityRepository.createEntity(LifeEntity(
        id: _uuid.v4(),
        userId: _currentUserId,
        groupId: current.groupId,
        title: block.content,
        semanticRole: SemanticRole.seed,
        lifecycleState: LifecycleState.active,
        currentMode: OperationMode.exploration,
        createdAt: now,
        updatedAt: now,
      ));
      await _relationRepository.createRelation(EntityRelation(
        id: _uuid.v4(),
        userId: _currentUserId ?? '',
        sourceId: child.id,
        targetType: TargetType.entity,
        targetId: current.id,
        relationType: RelationType.partOf,
        createdAt: now,
      ));
      final ok = await _saveBlocks(
        _mapBlock(blockId, (b) => b.copyWith(linkedEntityId: child.id, updatedAt: now)),
        'Seme creato, ma il blocco non è stato collegato.',
      );
      await load();
      return ok;
    } catch (e) {
      emit(state.copyWith(errorMessage: () => 'Impossibile creare il seme figlio.'));
      return false;
    }
  }

  Future<bool> addTask(String title) async {
    final gateway = _taskGateway;
    final text = title.trim();
    if (gateway == null || text.isEmpty) return false;
    try {
      final created = await gateway.create(entityId, text);
      emit(state.copyWith(tasks: [...state.tasks, created]));
      return true;
    } catch (e) {
      emit(state.copyWith(errorMessage: () => 'Impossibile creare il task.'));
      return false;
    }
  }

  Future<bool> setTaskDone(String taskId, bool done) async {
    final gateway = _taskGateway;
    if (gateway == null) return false;
    final before = state.tasks;
    if (done && before.any((t) => t.parentId == taskId && !t.isDone)) {
      emit(state.copyWith(errorMessage: () => 'Completa prima i sotto-task.'));
      return false;
    }
    emit(state.copyWith(
      tasks: [for (final t in before) t.id == taskId ? t.withDone(done) : t],
      errorMessage: () => null,
    ));
    try {
      await gateway.setDone(taskId, done);
      if (before.any((t) => t.id == taskId && t.parentId != null)) {
        // The task module completes or reopens the parent with it
        final after = await _loadTasks();
        if (!isClosed && after.any((t) => t.id == taskId)) emit(state.copyWith(tasks: after));
      }
      return true;
    } catch (e) {
      emit(state.copyWith(tasks: before, errorMessage: () => 'Impossibile aggiornare il task.'));
      return false;
    }
  }

  /// This entity followed by everything inside it: children (`partOf`) and
  /// members of collections (`memberOf`), at any depth.
  Future<List<LifeEntity>> loadSubtree() async {
    final current = state.entity;
    if (current == null) return const [];
    final out = <LifeEntity>[current];
    final seen = <String>{current.id};
    final queue = <String>[current.id];
    while (queue.isNotEmpty) {
      final id = queue.removeAt(0);
      List<EntityRelation> incoming;
      try {
        incoming = await _relationRepository.getRelationsForTarget(id, TargetType.entity);
      } catch (_) {
        continue;
      }
      for (final rel in incoming) {
        final contains = rel.relationType == RelationType.partOf ||
            rel.relationType == RelationType.memberOf;
        if (!contains || !seen.add(rel.sourceId)) continue;
        final entity = await _entityRepository.getEntityById(rel.sourceId);
        if (entity == null) continue;
        out.add(entity);
        queue.add(entity.id);
      }
    }
    return out;
  }

  // ---------------------------------------------------------------------------
  // Collection schemas
  // ---------------------------------------------------------------------------

  /// The schema of this entity, when it is a collection.
  CollectionSchema get schema {
    final entity = state.entity;
    return entity == null || !entity.isCollection ? CollectionSchema.empty : CollectionSchema.of(entity);
  }

  /// Fields the members share and the schema does not have yet.
  List<SchemaField> get suggestedFields => CollectionSchema.suggest(
        [for (final m in state.collectionMembers) m.entity],
        existing: schema,
      );

  /// The home collection of this entity, if it has a schema.
  LifeEntity? get homeWithSchema {
    for (final item in state.collectionMemberships) {
      if (item.relation.metadata['home'] != true) continue;
      return CollectionSchema.of(item.entity).fields.isEmpty ? null : item.entity;
    }
    return null;
  }

  Future<bool> saveSchema(CollectionSchema schema) async {
    final current = state.entity;
    if (current == null || !current.isCollection) return false;
    emit(state.copyWith(isSaving: true, errorMessage: () => null));
    try {
      final saved = await _entityRepository.updateEntity(
        schema.applyTo(current).copyWith(updatedAt: DateTime.now()),
      );
      emit(state.copyWith(isSaving: false, entity: saved));
      return true;
    } catch (e) {
      emit(state.copyWith(isSaving: false, errorMessage: () => 'Impossibile salvare lo schema.'));
      return false;
    }
  }

  /// Fills a field of the home collection's schema on this entity.
  Future<bool> fillField(SchemaField field, String value) {
    final text = value.trim();
    if (text.isEmpty) return Future.value(false);
    final number = num.tryParse(text.replaceAll(',', '.'));
    final asNumber = field.type == PropertyType.number && number != null;
    return addOrUpdateProperty(EntityProperty(
      key: field.key,
      label: field.label,
      value: asNumber ? number : text,
      type: field.type == PropertyType.number && !asNumber ? PropertyType.text : field.type,
    ));
  }

  CollectionService get _collections => CollectionService(
        entityRepository: _entityRepository,
        relationRepository: _relationRepository,
      );

  static String _membershipErrorText(MembershipError? error, String collectionTitle) {
    switch (error) {
      case MembershipError.notACollection:
        return '"$collectionTitle" non è una collezione.';
      case MembershipError.self:
        return 'Una collezione non può contenere sé stessa.';
      case MembershipError.cycle:
        return '"$collectionTitle" è già dentro questa entità: si creerebbe un anello.';
      case null:
        return 'Impossibile aggiornare la collezione.';
    }
  }

  /// Entities of the same destination as this one, for the pickers:
  /// collections when [collections] is true, everything else otherwise.
  Future<List<LifeEntity>> loadPickerCandidates({required bool collections}) async {
    final current = state.entity;
    if (current == null) return const [];
    try {
      final all = await _entityRepository.getEntities(
        groupId: current.groupId,
        isPersonal: current.groupId == null,
      );
      return all
          .where((e) => e.id != current.id && !e.isArchived && e.isCollection == collections)
          .toList()
        ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    } catch (_) {
      return const [];
    }
  }

  /// Catalogues this entity in [collection]: as its home ([asHome]) or as a
  /// secondary membership (home anyway when it has none).
  Future<bool> catalogIn(LifeEntity collection, {bool asHome = true}) async {
    final current = state.entity;
    if (current == null) return false;
    emit(state.copyWith(isSaving: true, errorMessage: () => null));
    try {
      final result = asHome
          ? await _collections.setHome(member: current, collection: collection, userId: _currentUserId)
          : await _collections.addMember(member: current, collection: collection, userId: _currentUserId);
      if (!result.success) {
        emit(state.copyWith(
          isSaving: false,
          errorMessage: () => _membershipErrorText(result.error, collection.title),
        ));
        return false;
      }
      await load();
      emit(state.copyWith(
        isSaving: false,
        successMessage: () => asHome
            ? 'Ora "${current.title}" vive in "${collection.title}".'
            : 'Aggiunto anche a "${collection.title}".',
      ));
      return true;
    } catch (e) {
      emit(state.copyWith(isSaving: false, errorMessage: () => _membershipErrorText(null, '')));
      return false;
    }
  }

  /// Adds [member] to this entity, which must be a collection.
  Future<bool> addCollectionMember(LifeEntity member) async {
    final current = state.entity;
    if (current == null) return false;
    emit(state.copyWith(isSaving: true, errorMessage: () => null));
    try {
      final result = await _collections.addMember(
        member: member,
        collection: current,
        userId: _currentUserId,
      );
      if (!result.success) {
        emit(state.copyWith(
          isSaving: false,
          errorMessage: () => _membershipErrorText(result.error, current.title),
        ));
        return false;
      }
      await load();
      emit(state.copyWith(
        isSaving: false,
        successMessage: () => '"${member.title}" aggiunto alla collezione.',
      ));
      return true;
    } catch (e) {
      emit(state.copyWith(isSaving: false, errorMessage: () => _membershipErrorText(null, '')));
      return false;
    }
  }

  /// Removes the membership shown by [item] (from either side).
  Future<bool> removeMembership(ConnectedEntityItem item) async {
    emit(state.copyWith(isSaving: true, errorMessage: () => null));
    try {
      await _collections.removeMember(
        memberId: item.relation.sourceId,
        collectionId: item.relation.targetId,
      );
      await load();
      emit(state.copyWith(isSaving: false, successMessage: () => 'Tolto dalla collezione.'));
      return true;
    } catch (e) {
      emit(state.copyWith(isSaving: false, errorMessage: () => _membershipErrorText(null, '')));
      return false;
    }
  }

  /// Creates a collection in the same destination as this entity, inside
  /// [ownerId] when given, and makes it this entity's home.
  Future<bool> createCollectionAndCatalog(String title, {String? ownerId}) async {
    final current = state.entity;
    final trimmed = title.trim();
    if (current == null || trimmed.isEmpty) return false;
    try {
      final collection = await _collections.createCollection(
        title: trimmed,
        userId: _currentUserId,
        groupId: current.groupId,
        ownerId: ownerId,
      );
      return catalogIn(collection);
    } catch (e) {
      emit(state.copyWith(errorMessage: () => 'Impossibile creare la collezione "$trimmed".'));
      return false;
    }
  }

  /// Creates an entity from [submission] (or from a plain [title]), a [role]
  /// unless the text says another, and connects it to this one with
  /// [relationType] and [metadata]. Safe to repeat with the same submission.
  Future<bool> createAndConnectEntity({
    required String title,
    required SemanticRole role,
    SeedSubmission? submission,
    RelationType relationType = RelationType.relatesTo,
    Map<String, dynamic> metadata = const {},
  }) async {
    final trimmed = title.trim();
    if (trimmed.isEmpty) {
      if (submission != null) throw const CaptureRefused(CaptureRefusal.noTitle);
      return false;
    }
    final userId = _currentUserId ?? '';
    final isChild = relationType == RelationType.partOf;

    emit(state.copyWith(isSaving: true, errorMessage: () => null));
    try {
      final result = await _capture.capture(
        SeedDraft(
          seedId: submission?.seedId ?? _uuid.v4(),
          userId: userId,
          groupId: state.entity?.groupId,
          title: trimmed,
          mentions: submission?.mentions ?? const [],
          role: role,
          parentId: isChild ? entityId : null,
          parentMetadata: isChild ? metadata : const {},
        ),
        isRetry: submission?.isRetry ?? false,
      );
      result.throwIfRefused();
      final created = result.seed;
      if (created == null) throw StateError('Not created');
      if (!isChild && created.id != entityId) {
        await _capture.ensureRelation(
          EntityRelation(
            id: _uuid.v4(),
            userId: userId,
            sourceId: entityId,
            targetType: TargetType.entity,
            targetId: created.id,
            relationType: relationType,
            metadata: metadata,
            createdAt: DateTime.now(),
          ),
          verifyFirst: true,
        );
      }
      await load();
      final done = result.isDone && result.failedMentions.isEmpty;
      emit(state.copyWith(
        isSaving: false,
        errorMessage: () => done ? null : SeedCaptureResult.incompleteMessage,
        successMessage: () => done ? 'Connessione aggiunta con "${created.title}".' : null,
      ));
      return done;
    } on CaptureRefused {
      emit(state.copyWith(isSaving: false));
      rethrow;
    } catch (e) {
      emit(state.copyWith(
        isSaving: false,
        errorMessage: () => 'Impossibile creare e collegare "$trimmed".',
      ));
      return false;
    }
  }

  /// Removes a block from this parent and UNLINKS the child entity (keeps child alive independently)
  Future<bool> unlinkBlockSubNode(String blockId, {String? childEntityId}) async {
    final current = state.entity;
    if (current == null) return false;

    final updatedBlocks = current.blocks.where((b) => b.id != blockId).toList();
    final updated = current.copyWith(
      blocks: updatedBlocks,
      updatedAt: DateTime.now(),
    );

    try {
      final saved = await _entityRepository.updateEntity(updated);

      if (childEntityId != null) {
        // Delete incoming part_of relation(s) from childEntityId to this entity
        final matchingRels = state.incomingRelations.where(
          (r) => r.sourceId == childEntityId && r.relationType == RelationType.partOf,
        );
        for (final rel in matchingRels) {
          try {
            await _relationRepository.deleteRelation(rel.id);
          } catch (_) {}
        }
      }

      // Reload bilateral connections
      List<EntityRelation> relations = state.relations;
      List<EntityRelation> incomingRelations = state.incomingRelations;
      try {
        final results = await Future.wait([
          _relationRepository.getRelationsForSource(entityId),
          _relationRepository.getRelationsForTarget(entityId, TargetType.entity),
        ]);
        relations = results[0];
        incomingRelations = results[1];
      } catch (_) {}

      final connectedEntities = await _resolveConnectedEntities(
        outgoing: relations,
        incoming: incomingRelations,
      );

      emit(state.copyWith(
        entity: saved,
        relations: relations,
        incomingRelations: incomingRelations,
        connectedEntities: connectedEntities,
        successMessage: () => 'Sottonodo scollegato dal padre.',
      ));
      return true;
    } catch (e) {
      emit(state.copyWith(
        errorMessage: () => 'Impossibile scollegare il blocco.',
      ));
      return false;
    }
  }

  /// Removes a block from this parent AND permanently deletes the linked child entity
  Future<bool> deleteBlockAndSubNode(String blockId, {String? childEntityId}) async {
    final current = state.entity;
    if (current == null) return false;

    final updatedBlocks = current.blocks.where((b) => b.id != blockId).toList();
    final updated = current.copyWith(
      blocks: updatedBlocks,
      updatedAt: DateTime.now(),
    );

    try {
      final saved = await _entityRepository.updateEntity(updated);

      if (childEntityId != null) {
        await _entityRepository.deleteEntity(childEntityId);
      }

      List<EntityRelation> relations = state.relations;
      List<EntityRelation> incomingRelations = state.incomingRelations;
      try {
        final results = await Future.wait([
          _relationRepository.getRelationsForSource(entityId),
          _relationRepository.getRelationsForTarget(entityId, TargetType.entity),
        ]);
        relations = results[0];
        incomingRelations = results[1];
      } catch (_) {}

      final connectedEntities = await _resolveConnectedEntities(
        outgoing: relations,
        incoming: incomingRelations,
      );

      emit(state.copyWith(
        entity: saved,
        relations: relations,
        incomingRelations: incomingRelations,
        connectedEntities: connectedEntities,
        successMessage: () => 'Blocco ed entità eliminati definitivamente.',
      ));
      return true;
    } catch (e) {
      emit(state.copyWith(
        errorMessage: () => 'Impossibile eliminare definitivamente il blocco.',
      ));
      return false;
    }
  }

  /// Archives the entity
  Future<bool> archive() async {
    final current = state.entity;
    if (current == null) return false;

    emit(state.copyWith(isSaving: true, errorMessage: () => null));

    final updated = current.copyWith(
      lifecycleState: LifecycleState.archived,
      updatedAt: DateTime.now(),
    );

    try {
      final saved = await _entityRepository.updateEntity(updated);
      emit(state.copyWith(
        isSaving: false,
        entity: saved,
        successMessage: () => 'Entità archiviata.',
      ));
      return true;
    } catch (e) {
      emit(state.copyWith(
        isSaving: false,
        errorMessage: () => 'Errore durante l\'archiviazione.',
      ));
      return false;
    }
  }

  /// Restores an archived entity back to active state
  Future<bool> unarchive() async {
    final current = state.entity;
    if (current == null) return false;

    emit(state.copyWith(isSaving: true, errorMessage: () => null));

    final updated = current.copyWith(
      lifecycleState: LifecycleState.active,
      updatedAt: DateTime.now(),
    );

    try {
      final saved = await _entityRepository.updateEntity(updated);
      emit(state.copyWith(
        isSaving: false,
        entity: saved,
        successMessage: () => 'Entità ripristinata.',
      ));
      return true;
    } catch (e) {
      emit(state.copyWith(
        isSaving: false,
        errorMessage: () => 'Errore durante il ripristino.',
      ));
      return false;
    }
  }

  /// Permanently deletes this entity from storage
  Future<bool> deleteEntity() async {
    emit(state.copyWith(isSaving: true, errorMessage: () => null));
    try {
      await _entityRepository.deleteEntity(entityId);
      emit(state.copyWith(
        isSaving: false,
        successMessage: () => 'Entità eliminata definitivamente.',
      ));
      return true;
    } catch (e) {
      emit(state.copyWith(
        isSaving: false,
        errorMessage: () => 'Errore durante l\'eliminazione.',
      ));
      return false;
    }
  }
}
