import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/domain/repositories/repositories.dart';
import 'package:solducci/features/life_os/domain/services/project_hierarchy_service.dart';
import 'package:solducci/service/context_manager.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import 'life_os_center_state.dart';

class LifeOsCenterCubit extends Cubit<LifeOsCenterState> {
  final LifeEntityRepository _entityRepository;
  final EntityRelationRepository? _relationRepository;
  final ContextManager? _contextManager;
  final String? _injectedUserId;
  final _uuid = const Uuid();

  LifeOsCenterCubit({
    required LifeEntityRepository entityRepository,
    EntityRelationRepository? relationRepository,
    ContextManager? contextManager,
    String? currentUserId,
  })  : _entityRepository = entityRepository,
        _relationRepository = relationRepository,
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

  ({Map<String, List<LifeEntity>> directChildren, Map<String, int> grandchildCounts})
      _buildChildrenMaps(
    List<LifeEntity> seeds,
    List<LifeEntity> activeEntities,
    Map<String, String> childToParent,
  ) {
    final all = <LifeEntity>[...activeEntities, ...seeds];
    final byId = {for (final e in all) e.id: e};
    final direct = <String, List<LifeEntity>>{};
    for (final entry in childToParent.entries) {
      final child = byId[entry.key];
      final parentId = entry.value;
      if (child != null && parentId != child.id && byId.containsKey(parentId)) {
        direct.putIfAbsent(parentId, () => []).add(child);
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
          .where((e) => !e.isSeed && e.isActive)
          .toList()
        ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

      final Map<String, String> childToParent = {};
      if (_relationRepository != null && (seeds.isNotEmpty || active.isNotEmpty)) {
        try {
          final sourceIds = <String>{
            ...seeds.take(40).map((s) => s.id),
            ...active.take(40).map((a) => a.id),
          }.toList();
          final rels = await _relationRepository.getRelationsForSources(sourceIds);
          for (final rel in rels) {
            if (rel.relationType == RelationType.partOf && rel.targetType == TargetType.entity) {
              childToParent.putIfAbsent(rel.sourceId, () => rel.targetId);
            }
          }
        } catch (_) {
          // Graceful fallback to flat seed view if relation query fails
        }
      }

      final groups = buildRecentSeedGroups(
        seeds: seeds,
        activeEntities: active,
        childToParentMap: childToParent,
      );
      final favorites = _extractFavorites(seeds, active);
      final childrenMaps = _buildChildrenMaps(seeds, active, childToParent);

      emit(state.copyWith(
        status: LifeOsCenterStatus.success,
        seeds: seeds,
        activeEntities: active,
        favoriteEntities: favorites,
        recentSeedGroups: groups,
        childToParentMap: childToParent,
        directChildrenMap: childrenMaps.directChildren,
        grandchildCountsMap: childrenMaps.grandchildCounts,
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
    final cleanTitle = title.trim();
    if (cleanTitle.isEmpty && mentions.isEmpty) return null;

    final actualTitle = cleanTitle.isNotEmpty
        ? cleanTitle
        : 'Seme collegato a ${mentions.map((m) => m.entityTitle).join(', ')}';

    emit(state.copyWith(
      isCapturing: true,
      captureError: () => null,
      lastFailedCaptureTitle: () => null,
    ));

    final context = _contextManager?.currentContext;
    final String? groupId = context != null && context.isGroup ? context.groupId : null;
    final currentUserId = _currentUserId;
    final now = DateTime.now();

    final newSeed = LifeEntity(
      id: _uuid.v4(),
      userId: currentUserId,
      groupId: groupId,
      title: actualTitle,
      description: description?.trim().isEmpty == true ? null : description?.trim(),
      semanticRole: SemanticRole.seed,
      lifecycleState: LifecycleState.active,
      currentMode: OperationMode.exploration,
      createdAt: now,
      updatedAt: now,
    );

    try {
      // 1. Commit new seed document first (PostgreSQL RLS safe)
      final createdEntity = await _entityRepository.createEntity(newSeed);

      // 2. Persist any relations for mentions and sync parent living blocks
      List<LifeEntity> updatedActiveEntities = state.activeEntities;
      List<LifeEntity> updatedSeeds = [createdEntity, ...state.seeds];
      final updatedChildToParent = Map<String, String>.from(state.childToParentMap);

      if (_relationRepository != null && mentions.isNotEmpty) {
        for (final mention in mentions) {
          final rel = EntityRelation(
            id: _uuid.v4(),
            userId: currentUserId ?? '',
            sourceId: createdEntity.id,
            targetType: TargetType.entity,
            targetId: mention.entityId,
            relationType: mention.relationType,
            createdAt: now,
          );
          try {
            await _relationRepository.createRelation(rel);
          } catch (_) {
            // Non-blocking relation persistence
          }

          // If the mention is a parent relationship (partOf), append this new child
          // to the parent entity's living blocks (flusso evolutivo) so it appears in its vitrine!
          if (mention.relationType == RelationType.partOf) {
            updatedChildToParent[createdEntity.id] = mention.entityId;
            try {
              final parent = await _entityRepository.getEntityById(mention.entityId);
              if (parent != null) {
                final parentBlock = EntityBlock(
                  id: _uuid.v4(),
                  content: createdEntity.title,
                  position: parent.blocks.length,
                  createdAt: now,
                  linkedEntityId: createdEntity.id,
                );
                final updatedParent = parent.copyWith(
                  blocks: [...parent.blocks, parentBlock],
                  updatedAt: now,
                );
                await _entityRepository.updateEntity(updatedParent);

                // Reflect updated parent in cubit state lists if present
                final pEntIdx = updatedActiveEntities.indexWhere((e) => e.id == parent.id);
                if (pEntIdx != -1) {
                  updatedActiveEntities = [...updatedActiveEntities];
                  updatedActiveEntities[pEntIdx] = updatedParent;
                }
                final pSeedIdx = updatedSeeds.indexWhere((e) => e.id == parent.id);
                if (pSeedIdx != -1) {
                  updatedSeeds = [...updatedSeeds];
                  updatedSeeds[pSeedIdx] = updatedParent;
                }
              }
            } catch (_) {
              // Non-blocking parent block update
            }
          }
        }
      }

      final groups = buildRecentSeedGroups(
        seeds: updatedSeeds,
        activeEntities: updatedActiveEntities,
        childToParentMap: updatedChildToParent,
      );
      final favorites = _extractFavorites(updatedSeeds, updatedActiveEntities);
      final childrenMaps = _buildChildrenMaps(updatedSeeds, updatedActiveEntities, updatedChildToParent);

      emit(state.copyWith(
        isCapturing: false,
        seeds: updatedSeeds,
        activeEntities: updatedActiveEntities,
        favoriteEntities: favorites,
        recentSeedGroups: groups,
        childToParentMap: updatedChildToParent,
        directChildrenMap: childrenMaps.directChildren,
        grandchildCountsMap: childrenMaps.grandchildCounts,
        captureError: () => null,
        lastFailedCaptureTitle: () => null,
      ));
      return createdEntity;
    } catch (e) {
      emit(state.copyWith(
        isCapturing: false,
        captureError: () => 'Impossibile salvare: connessione assente o errore di rete.',
        lastFailedCaptureTitle: () => actualTitle,
      ));
      return null;
    }
  }

  /// Updates an existing seed in state when edited via the chained overlay.
  void onSeedUpdated(LifeEntity updated) {
    var updatedSeeds = state.seeds;
    var updatedActive = state.activeEntities;
    bool changed = false;

    final sIdx = state.seeds.indexWhere((s) => s.id == updated.id);
    if (sIdx != -1) {
      updatedSeeds = List<LifeEntity>.from(state.seeds);
      updatedSeeds[sIdx] = updated;
      changed = true;
    }
    final aIdx = state.activeEntities.indexWhere((e) => e.id == updated.id);
    if (aIdx != -1) {
      updatedActive = List<LifeEntity>.from(state.activeEntities);
      updatedActive[aIdx] = updated;
      changed = true;
    }

    if (changed) {
      final groups = buildRecentSeedGroups(
        seeds: updatedSeeds,
        activeEntities: updatedActive,
        childToParentMap: state.childToParentMap,
      );
      final favorites = _extractFavorites(updatedSeeds, updatedActive);
      final childrenMaps = _buildChildrenMaps(updatedSeeds, updatedActive, state.childToParentMap);
      emit(state.copyWith(
        seeds: updatedSeeds,
        activeEntities: updatedActive,
        favoriteEntities: favorites,
        recentSeedGroups: groups,
        directChildrenMap: childrenMaps.directChildren,
        grandchildCountsMap: childrenMaps.grandchildCounts,
      ));
    }
  }

  /// Adds a newly created chained seed directly to the state list, optionally linking its parentId.
  void onSeedAdded(LifeEntity newSeed, {String? parentId}) {
    final updatedSeeds = state.seeds.any((s) => s.id == newSeed.id)
        ? state.seeds
        : [newSeed, ...state.seeds];
    final updatedChildToParent = Map<String, String>.from(state.childToParentMap);
    if (parentId != null && parentId.isNotEmpty) {
      updatedChildToParent[newSeed.id] = parentId;
    }

    final groups = buildRecentSeedGroups(
      seeds: updatedSeeds,
      activeEntities: state.activeEntities,
      childToParentMap: updatedChildToParent,
    );
    final favorites = _extractFavorites(updatedSeeds, state.activeEntities);
    final childrenMaps = _buildChildrenMaps(updatedSeeds, state.activeEntities, updatedChildToParent);

    emit(state.copyWith(
      seeds: updatedSeeds,
      favoriteEntities: favorites,
      recentSeedGroups: groups,
      childToParentMap: updatedChildToParent,
      directChildrenMap: childrenMaps.directChildren,
      grandchildCountsMap: childrenMaps.grandchildCounts,
    ));
  }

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
    final updatedMap = Map<String, String>.from(state.childToParentMap)
      ..remove(entityId)
      ..removeWhere((_, parentId) => parentId == entityId);

    final groups = buildRecentSeedGroups(
      seeds: updatedSeeds,
      activeEntities: updatedActive,
      childToParentMap: updatedMap,
    );
    final favorites = _extractFavorites(updatedSeeds, updatedActive);
    final childrenMaps = _buildChildrenMaps(updatedSeeds, updatedActive, updatedMap);

    emit(state.copyWith(
      seeds: updatedSeeds,
      activeEntities: updatedActive,
      favoriteEntities: favorites,
      recentSeedGroups: groups,
      childToParentMap: updatedMap,
      directChildrenMap: childrenMaps.directChildren,
      grandchildCountsMap: childrenMaps.grandchildCounts,
    ));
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
      final updatedMap = Map<String, String>.from(state.childToParentMap)
        ..[dragged.id] = targetParent.id;
      final updatedGroups = buildRecentSeedGroups(
        seeds: state.seeds,
        activeEntities: state.activeEntities,
        childToParentMap: updatedMap,
      );
      final childrenMaps = _buildChildrenMaps(state.seeds, state.activeEntities, updatedMap);

      emit(state.copyWith(
        childToParentMap: updatedMap,
        recentSeedGroups: updatedGroups,
        directChildrenMap: childrenMaps.directChildren,
        grandchildCountsMap: childrenMaps.grandchildCounts,
      ));

      // Background sync to keep blocks/timestamps consistent
      await loadEntities();
      return const ReparentResult.ok();
    } catch (e) {
      return ReparentResult.error('Errore durante lo spostamento: $e');
    }
  }

  /// Retries capturing the last failed seed title
  Future<bool> retryLastCapture() async {
    final title = state.lastFailedCaptureTitle;
    if (title != null && title.isNotEmpty) {
      return captureSeed(title);
    }
    return false;
  }
}
