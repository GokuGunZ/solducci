import 'package:solducci/features/life_os/domain/capture/capture_refusal.dart';
import 'package:solducci/features/life_os/domain/services/meta_entities.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/domain/repositories/repositories.dart';
import 'package:solducci/features/life_os/domain/services/hierarchy_index.dart';
import 'package:solducci/features/life_os/domain/services/project_hierarchy_service.dart';
import 'package:solducci/service/context_manager.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:solducci/features/life_os/domain/services/seed_capture_service.dart';
import 'package:uuid/uuid.dart';
import 'life_os_center_state.dart';

class LifeOsCenterCubit extends Cubit<LifeOsCenterState> {
  final LifeEntityRepository _entityRepository;
  final EntityRelationRepository? _relationRepository;
  final ContextManager? _contextManager;
  final EntityTaskGateway? _taskGateway;
  final String? _injectedUserId;
  final _uuid = const Uuid();
  SeedDraft? _lastFailedDraft;

  /// Every `partOf` edge among the loaded entities; the source of the parent
  /// maps in the state.
  HierarchyIndex _hierarchy = HierarchyIndex.empty;

  LifeOsCenterCubit({
    required LifeEntityRepository entityRepository,
    EntityRelationRepository? relationRepository,
    ContextManager? contextManager,
    EntityTaskGateway? taskGateway,
    String? currentUserId,
  })  : _entityRepository = entityRepository,
        _relationRepository = relationRepository,
        _taskGateway = taskGateway,
        _contextManager = contextManager ?? _tryGetContextManager(),
        _injectedUserId = currentUserId,
        super(const LifeOsCenterState()) {
    _contextManager?.addListener(_onContextChanged);
  }

  static ContextManager? _tryGetContextManager() {
    try {
      return ContextManager();
    } catch (_) {
      return null;
    }
  }

  String? get _currentUserId {
    if (_injectedUserId != null) return _injectedUserId;
    try {
      return Supabase.instance.client.auth.currentUser?.id;
    } catch (_) {
      return 'local-user';
    }
  }

  void _onContextChanged() {
    loadEntities();
  }

  @override
  Future<void> close() {
    _contextManager?.removeListener(_onContextChanged);
    return super.close();
  }

  /// Pure helper that aggregates recent seeds into 1-level parent-child tiles:
  /// - If seed X has direct child seeds C1, C2 → 1 tile for X with [C1, C2] nested inside.
  /// - If a new seed N1 is linked (part_of) to an existing/older parent P → P is promoted
  ///   into Recent Seeds with ONLY the new recent child(ren) nested underneath.
  /// - Multiple recent seeds with the same parent P are aggregated in P's tile as separate child rows.
  /// - Strictly 1 level of children is displayed; deeper grandchildren (level 2+) are counted on
  ///   their level-1 parent badge instead of cluttering the top-level list.
  static List<RecentSeedGroup> buildRecentSeedGroups({
    required List<LifeEntity> seeds,
    required List<LifeEntity> activeEntities,
    required Map<String, String> childToParentMap,
    int recentWindowLimit = 25,
  }) {
    if (seeds.isEmpty) return const [];

    final Map<String, LifeEntity> entityById = {
      for (final e in activeEntities) e.id: e,
      for (final s in seeds) s.id: s,
    };

    final sortedSeeds = List<LifeEntity>.from(seeds)
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

    final recentPool = sortedSeeds.take(recentWindowLimit).toList();
    final recentPoolIds = recentPool.map((s) => s.id).toSet();

    // Group builders: rootId -> list of direct level-1 children
    final Map<String, List<LifeEntity>> childrenByRoot = {};
    final Map<String, int> grandchildCounts = {};
    final Set<String> rootIds = {};
    final Set<String> promotedRootIds = {};

    for (final seed in recentPool) {
      final parentId = childToParentMap[seed.id];
      final parentEntity = parentId != null ? entityById[parentId] : null;

      if (parentEntity == null || parentId == seed.id) {
        // Standalone root seed
        rootIds.add(seed.id);
        continue;
      }

      // Check if parent itself is a child in the recent pool (meaning `seed` is level 2+)
      final grandParentId = childToParentMap[parentId];
      final parentHasValidParent =
          grandParentId != null && grandParentId != parentId && entityById.containsKey(grandParentId);

      if (recentPoolIds.contains(parentId) && parentHasValidParent) {
        // Level 2+ node inside an active recent chain: do not duplicate as top-level or 2nd-level row
        grandchildCounts[parentId!] = (grandchildCounts[parentId] ?? 0) + 1;
        continue;
      }

      // Attach as direct level-1 child under `parentEntity`
      rootIds.add(parentEntity.id);
      if (!recentPoolIds.contains(parentEntity.id)) {
        promotedRootIds.add(parentEntity.id);
      }
      childrenByRoot.putIfAbsent(parentEntity.id, () => []).add(seed);
    }

    final groups = <RecentSeedGroup>[];
    for (final rootId in rootIds) {
      final root = entityById[rootId];
      if (root == null) continue;

      final children = List<LifeEntity>.from(childrenByRoot[rootId] ?? const [])
        ..sort((a, b) => a.createdAt.compareTo(b.createdAt));

      DateTime latestActivity = root.createdAt;
      for (final child in children) {
        if (child.createdAt.isAfter(latestActivity)) {
          latestActivity = child.createdAt;
        }
      }

      final localGrandCounts = <String, int>{};
      for (final child in children) {
        final gc = grandchildCounts[child.id];
        if (gc != null && gc > 0) {
          localGrandCounts[child.id] = gc;
        }
      }

      groups.add(RecentSeedGroup(
        root: root,
        children: children,
        sortActivityAt: latestActivity,
        isParentPromoted: promotedRootIds.contains(rootId),
        grandchildCounts: localGrandCounts,
      ));
    }

    groups.sort((a, b) => b.sortActivityAt.compareTo(a.sortActivityAt));
    return groups;
  }

  /// A child with several parents is listed under each of them.
  static ({Map<String, List<LifeEntity>> directChildren, Map<String, int> grandchildCounts})
      buildChildrenMaps(
    List<LifeEntity> seeds,
    List<LifeEntity> activeEntities,
    HierarchyIndex hierarchy,
  ) {
    final all = <LifeEntity>[...activeEntities, ...seeds];
    final byId = {for (final e in all) e.id: e};
    final direct = <String, List<LifeEntity>>{};
    for (final entry in hierarchy.allParents.entries) {
      final child = byId[entry.key];
      if (child == null) continue;
      for (final parentId in entry.value) {
        if (parentId != child.id && byId.containsKey(parentId)) {
          direct.putIfAbsent(parentId, () => []).add(child);
        }
      }
    }
    for (final list in direct.values) {
      list.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    }
    final grandCounts = <String, int>{
      for (final entry in direct.entries) entry.key: entry.value.length,
    };
    return (directChildren: direct, grandchildCounts: grandCounts);
  }

  /// The state fields that follow from [hierarchy] and the given lists.
  LifeOsCenterState _withHierarchy(
    LifeOsCenterState base,
    HierarchyIndex hierarchy,
    List<LifeEntity> seeds,
    List<LifeEntity> activeEntities,
  ) {
    _hierarchy = hierarchy;
    final primary = hierarchy.primaryParents;
    final childrenMaps = buildChildrenMaps(seeds, activeEntities, hierarchy);
    return base.copyWith(
      seeds: seeds,
      activeEntities: activeEntities,
      favoriteEntities: _extractFavorites(seeds, activeEntities),
      recentSeedGroups: buildRecentSeedGroups(
        seeds: seeds,
        activeEntities: activeEntities,
        childToParentMap: primary,
      ),
      childToParentMap: primary,
      childToParentsMap: hierarchy.allParents,
      cyclicEntityIds: hierarchy.cyclicIds,
      directChildrenMap: childrenMaps.directChildren,
      grandchildCountsMap: childrenMaps.grandchildCounts,
    );
  }

  List<LifeEntity> _extractFavorites(List<LifeEntity> seeds, List<LifeEntity> activeEntities) {
    final favs = <LifeEntity>[
      ...seeds.where((e) => e.isFavorite && e.isActive),
      ...activeEntities.where((e) => e.isFavorite && e.isActive),
    ]..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return favs;
  }

  /// Loads all entities and parent relations for the current active context
  Future<void> loadEntities() async {
    emit(state.copyWith(status: LifeOsCenterStatus.loading, generalError: () => null));

    try {
      final context = _contextManager?.currentContext;
      final String? groupId = context != null && context.isGroup ? context.groupId : null;
      final bool isPersonal = context?.isPersonal ?? true;

      final all = await _entityRepository.getEntities(
        groupId: groupId,
        isPersonal: isPersonal,
      );

      final seeds = all
          .where((e) => e.isSeed && e.isActive)
          .toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

      final active = all
          .where((e) => !e.isSeed && !e.isCollection && e.isActive)
          .toList()
        ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

      // Parents of every loaded entity: a partial map would make an entity
      // look parentless and put it among the roots by mistake.
      var hierarchy = HierarchyIndex.empty;
      if (_relationRepository != null && (seeds.isNotEmpty || active.isNotEmpty)) {
        try {
          final sourceIds = <String>{
            ...seeds.map((s) => s.id),
            ...active.map((a) => a.id),
          }.toList();
          final rels = await _relationRepository.getRelationsForSources(sourceIds);
          hierarchy = HierarchyIndex.fromRelations(rels);
        } catch (_) {
          // Graceful fallback to flat seed view if relation query fails
        }
      }

      emit(_withHierarchy(
        state.copyWith(
          status: LifeOsCenterStatus.success,
          collections: all.where((e) => e.isCollection && !e.isArchived).toList(),
        ),
        hierarchy,
        seeds,
        active,
      ));
    } catch (e) {
      emit(state.copyWith(
        status: LifeOsCenterStatus.failure,
        generalError: () => 'Impossibile caricare le entità LifeOS: $e',
      ));
    }
  }

  /// Captures a raw thought as a Seed entity (Amendment A: currentMode = null)
  Future<bool> captureSeed(String title, {String? description}) async {
    final result = await captureSeedWithMentions(title, const [], description: description);
    return result != null;
  }

  /// Captures a seed entity and persists any associated @mentions via entity_relations.
  Future<LifeEntity?> captureSeedWithMentions(
    String title,
    List<SeedMention> mentions, {
    String? description,
  }) async {
    final result = await submitSeed(title, mentions, description: description);
    return result.seed;
  }

  /// Group that owns what is captured now; null means personal.
  String? get captureGroupId {
    final context = _contextManager?.currentContext;
    return context != null && context.isGroup ? context.groupId : null;
  }

  /// Stores a seed and its links. Pass the same [seedId] with [isRetry] to
  /// complete an earlier attempt instead of creating a second seed.
  Future<SeedCaptureResult> submitSeed(
    String title,
    List<SeedMention> mentions, {
    String? description,
    String? seedId,
    bool isRetry = false,
  }) async {
    final actualTitle = SeedDraft.resolveTitle(title, mentions);
    if (actualTitle.isEmpty) return const SeedCaptureResult.refused(CaptureRefusal.noTitle);

    return _capture(
      SeedDraft(
        seedId: seedId ?? _uuid.v4(),
        userId: _currentUserId,
        groupId: captureGroupId,
        title: actualTitle,
        description: description?.trim().isEmpty == true ? null : description?.trim(),
        mentions: mentions,
      ),
      isRetry: isRetry,
    );
  }

  Future<SeedCaptureResult> _capture(SeedDraft draft, {required bool isRetry}) async {
    emit(state.copyWith(
      isCapturing: true,
      captureError: () => null,
      lastFailedCaptureTitle: () => null,
    ));

    final result = await SeedCaptureService(
      entityRepository: _entityRepository,
      relationRepository: _relationRepository,
      taskGateway: _taskGateway,
    ).capture(draft, isRetry: isRetry);
    if (isClosed) return result;

    // The bar says what is missing
    if (result.refusal != null) {
      emit(state.copyWith(isCapturing: false));
      return result;
    }

    // The text stays in the bar, to be sent again with the same identity.
    if (result.isIncomplete) {
      _lastFailedDraft = draft;
      emit(state.copyWith(
        isCapturing: false,
        captureError: () => SeedCaptureResult.incompleteMessage,
        lastFailedCaptureTitle: () => draft.title,
      ));
      await loadEntities();
      return result;
    }

    // Several seeds, children or an addition to an existing entity: the
    // lists are simpler to read again than to patch.
    if (result.seed != null && result.isStructured) {
      _lastFailedDraft = null;
      emit(state.copyWith(
        isCapturing: false,
        captureError: () => null,
        lastFailedCaptureTitle: () => null,
      ));
      await loadEntities();
      return result;
    }

    final seed = result.seed;
    if (seed == null) {
      _lastFailedDraft = draft;
      emit(state.copyWith(
        isCapturing: false,
        captureError: () => 'Impossibile salvare: connessione assente o errore di rete.',
        lastFailedCaptureTitle: () => draft.title,
      ));
      return result;
    }
    _lastFailedDraft = null;

    LifeEntity latest(LifeEntity entity) =>
        result.updatedParents.where((p) => p.id == entity.id).lastOrNull ?? entity;
    final updatedSeeds = [
      seed,
      for (final s in state.seeds)
        if (s.id != seed.id) latest(s),
    ];
    final updatedActiveEntities = state.activeEntities.map(latest).toList();
    var hierarchy = _hierarchy;
    if (_relationRepository != null) {
      for (final m in draft.mentions) {
        if (m.relationType == RelationType.partOf && !result.failedMentions.contains(m)) {
          hierarchy = hierarchy.withAddedParent(seed.id, m.entityId);
        }
      }
    }

    emit(_withHierarchy(
      state.copyWith(
        isCapturing: false,
        captureError: () => null,
        lastFailedCaptureTitle: () => null,
      ),
      hierarchy,
      updatedSeeds,
      updatedActiveEntities,
    ));
    return result;
  }

  /// Updates an existing seed in state when edited via the chained overlay.
  void onSeedUpdated(LifeEntity updated) {
    final known = [...state.seeds, ...state.activeEntities].any((e) => e.id == updated.id);
    if (!known) return;
    emit(_withHierarchy(
      state,
      _hierarchy,
      _placed(state.seeds, updated, belongs: updated.isSeed),
      _placed(state.activeEntities, updated, belongs: !updated.isSeed && !updated.isCollection),
    ));
  }

  /// [list] with [entity] in its place, first when it is new there, or without
  /// it: its nature may have changed.
  static List<LifeEntity> _placed(
    List<LifeEntity> list,
    LifeEntity entity, {
    required bool belongs,
  }) {
    final isIn = list.any((e) => e.id == entity.id);
    if (!isIn) return belongs ? [entity, ...list] : list;
    return [
      for (final e in list)
        if (e.id != entity.id) e else if (belongs) entity,
    ];
  }

  /// Adds a newly created chained seed directly to the state list, optionally linking its parentId.
  void onSeedAdded(LifeEntity newSeed, {String? parentId}) {
    final hierarchy = parentId != null && parentId.isNotEmpty
        ? _hierarchy.withAddedParent(newSeed.id, parentId)
        : _hierarchy;

    emit(_withHierarchy(
      state,
      hierarchy,
      _placed(state.seeds, newSeed, belongs: newSeed.isSeed),
      _placed(state.activeEntities, newSeed,
          belongs: !newSeed.isSeed && !newSeed.isCollection),
    ));
  }

  /// [childId] was moved while composing a flow; what it contains follows it.
  /// Only [fromParentId] is left: its other parents, if any, stay.
  void onSeedMoved(String childId, {required String fromParentId, required String parentId}) =>
      emit(_withParents(childId, [
        for (final p in _hierarchy.parentsOf(childId))
          if (p != fromParentId && p != parentId) p,
        parentId,
      ]));

  LifeOsCenterState _withParents(String childId, List<String> parents) => _withHierarchy(
        state,
        _hierarchy.withParents(childId, parents),
        state.seeds,
        state.activeEntities,
      );

  /// Toggles favorite status for an entity directly from LifeOS Center lists.
  Future<bool> toggleFavorite(LifeEntity entity) async {
    final updated = entity.copyWith(
      isFavorite: !entity.isFavorite,
      updatedAt: DateTime.now(),
    );
    onSeedUpdated(updated);
    try {
      final saved = await _entityRepository.updateEntity(updated);
      onSeedUpdated(saved);
      return true;
    } catch (e) {
      // Revert on failure
      onSeedUpdated(entity);
      emit(state.copyWith(generalError: () => 'Impossibile aggiornare i preferiti.'));
      return false;
    }
  }

  /// Archives a seed or entity directly from LifeOS Center lists.
  Future<bool> archiveEntity(LifeEntity entity) async {
    try {
      await _entityRepository.updateEntity(
        entity.copyWith(
          lifecycleState: LifecycleState.archived,
          updatedAt: DateTime.now(),
        ),
      );
      _removeFromLocalState(entity.id);
      return true;
    } catch (e) {
      emit(state.copyWith(generalError: () => 'Errore durante l\'archiviazione.'));
      return false;
    }
  }

  /// Permanently deletes a seed or entity directly from LifeOS Center lists.
  Future<bool> deleteEntity(LifeEntity entity) async {
    try {
      await _entityRepository.deleteEntity(entity.id);
      _removeFromLocalState(entity.id);
      return true;
    } catch (e) {
      emit(state.copyWith(generalError: () => 'Errore durante l\'eliminazione.'));
      return false;
    }
  }

  void _removeFromLocalState(String entityId) {
    final updatedSeeds = state.seeds.where((s) => s.id != entityId).toList();
    final updatedActive = state.activeEntities.where((e) => e.id != entityId).toList();
    emit(_withHierarchy(state, _hierarchy.without(entityId), updatedSeeds, updatedActive));
  }

  /// Moves [dragged] inside [targetParent] via drag-and-drop reparenting.
  /// Preserves any existing children under [dragged] (e.g. moving A->B into D creates D->A->B).
  Future<ReparentResult> reparentNode({
    required LifeEntity dragged,
    required LifeEntity targetParent,
  }) async {
    if (_relationRepository == null) {
      return const ReparentResult.error('Servizio relazioni non disponibile.');
    }

    if (dragged.id != targetParent.id &&
        _hierarchy.wouldCreateCycle(childId: dragged.id, parentId: targetParent.id)) {
      return const ReparentResult.error('Impossibile spostare un genitore dentro un proprio figlio.');
    }

    final hierarchyService = ProjectHierarchyService(
      entityRepository: _entityRepository,
      relationRepository: _relationRepository,
    );

    try {
      final result = await hierarchyService.reparentNodeWithBlockSync(
        dragged: dragged,
        targetParent: targetParent,
        userId: _currentUserId ?? '',
      );
      if (!result.success) return result;

      // Immediately update local parent map and rebuild recent seed groups & children maps
      // Moving here replaces every old parent (see reparentNodeWithBlockSync).
      emit(_withParents(dragged.id, [targetParent.id]));

      // Background sync to keep blocks/timestamps consistent
      await loadEntities();
      return const ReparentResult.ok();
    } catch (e) {
      return ReparentResult.error('Errore durante lo spostamento: $e');
    }
  }

  /// Retries the last failed capture exactly as it was confirmed, links included.
  Future<bool> retryLastCapture() async {
    final draft = _lastFailedDraft;
    if (draft == null) return false;
    final result = await _capture(draft, isRetry: true);
    return result.isDone;
  }
}
