import 'package:solducci/features/life_os/data/repositories/task_service_entity_tasks.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:solducci/core/di/service_locator.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/domain/repositories/repositories.dart';
import 'package:solducci/features/life_os/domain/services/seed_capture_service.dart';
import 'package:solducci/features/life_os/external_capture/external_seed_changes.dart';
import 'package:solducci/features/life_os/presentation/controllers/life_os_center_cubit.dart';
import 'package:solducci/features/life_os/presentation/controllers/life_os_center_state.dart';
import 'package:solducci/features/life_os/presentation/widgets/active_entities_section.dart';
import 'package:solducci/features/life_os/presentation/widgets/chained_capture_overlay.dart';
import 'package:solducci/features/life_os/presentation/widgets/dynamic_capture_bar.dart';
import 'package:solducci/features/life_os/presentation/widgets/favorites_section.dart';
import 'package:solducci/features/life_os/presentation/widgets/how_life_os_works_section.dart';
import 'package:solducci/features/life_os/presentation/widgets/recent_seeds_section.dart';
import 'package:solducci/theme/app_theme.dart';
import 'package:solducci/widgets/solducci_app_bar.dart';

class LifeOsCenterView extends StatelessWidget {
  final LifeOsCenterCubit? cubit;
  final bool showContextSwitcher;

  const LifeOsCenterView({
    super.key,
    this.cubit,
    this.showContextSwitcher = true,
  });

  @override
  Widget build(BuildContext context) {
    if (cubit != null) {
      return BlocProvider.value(
        value: cubit!..loadEntities(),
        child: _LifeOsCenterContent(showContextSwitcher: showContextSwitcher),
      );
    }
    return BlocProvider(
      create: (context) => LifeOsCenterCubit(
        entityRepository: getIt<LifeEntityRepository>(),
        relationRepository: getIt<EntityRelationRepository>(),
        taskGateway: TaskServiceEntityTasks.registered,
      )..loadEntities(),
      child: _LifeOsCenterContent(showContextSwitcher: showContextSwitcher),
    );
  }
}

class _LifeOsCenterContent extends StatefulWidget {
  final bool showContextSwitcher;

  const _LifeOsCenterContent({this.showContextSwitcher = true});

  @override
  State<_LifeOsCenterContent> createState() => _LifeOsCenterContentState();
}

class _LifeOsCenterContentState extends State<_LifeOsCenterContent> {
  LifeEntity? _activeChainRootSeed;
  List<SeedMention> _activeChainMentions = const [];
  SeedCaptureResult? _activeChainCaptured;

  /// What is in the capture bar. A new [_barId] starts it over from it.
  CaptureDraft _barDraft = const CaptureDraft();
  int _barId = 0;

  /// What is being written in the flow, for the bar when it closes.
  CaptureDraft _unsent = const CaptureDraft();

  @override
  void initState() {
    super.initState();
    ExternalSeedChanges.instance.addListener(_reload);
  }

  @override
  void dispose() {
    ExternalSeedChanges.instance.removeListener(_reload);
    super.dispose();
  }

  /// What was not sent goes on in the bar, still on its way to the same place.
  /// In another context its links would not hold: they belong to the first.
  void _closeChain(String? groupId) => setState(() {
        _activeChainRootSeed = null;
        if (_unsent.isEmpty) return;
        _barDraft = _unsent.groupId == groupId ? _unsent : _unsent.movedTo(groupId);
        _unsent = const CaptureDraft();
        _barId++;
      });

  void _reload() => context.read<LifeOsCenterCubit>().loadEntities();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF09090B),
      appBar: SolducciAppBar(
        showContextSwitcher: widget.showContextSwitcher,
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'LifeOS Center',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
                fontSize: 18,
                letterSpacing: -0.3,
              ),
            ),
            Text(
              'Centro Operativo & Orientamento',
              style: TextStyle(color: Colors.white54, fontSize: 11),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Personalizza Nature e Proprietà',
            icon: const Icon(Icons.tune_rounded, color: Colors.white70),
            onPressed: () => context.push('/life_os/customize'),
          ),
          IconButton(
            icon: const Icon(Icons.refresh_rounded, color: Colors.white70),
            onPressed: () => context.read<LifeOsCenterCubit>().loadEntities(),
          ),
        ],
      ),
      body: BlocConsumer<LifeOsCenterCubit, LifeOsCenterState>(
        listener: (context, state) {
          if (state.generalError != null) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(state.generalError!),
                backgroundColor: AppTheme.error,
              ),
            );
          }
        },
        builder: (context, state) {
          final cubit = context.read<LifeOsCenterCubit>();
          final allEntities = [...state.seeds, ...state.activeEntities];

          return Stack(
            children: [
              // Main Scrollable Dashboard Content
              RefreshIndicator(
                onRefresh: () => cubit.loadEntities(),
                color: AppTheme.primary,
                backgroundColor: const Color(0xFF18181B),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
                  physics: const AlwaysScrollableScrollPhysics(
                    parent: BouncingScrollPhysics(),
                  ),
                  children: [
                    // 1. System Orientation Header
                    _buildSystemOrientationHeader(state),
                    const SizedBox(height: 16),

                    // 2. Redesigned Dynamic Capture Bar with Spatial Morphing & Mentions
                    DynamicCaptureBar(
                      key: ValueKey('capture_bar_$_barId'),
                      initialDraft: _barDraft,
                      onDraftChanged: (draft) => _barDraft = draft,
                      availableEntities: allEntities,
                      collections: state.collections,
                      isCapturing: state.isCapturing,
                      errorMessage: state.captureError,
                      groupId: cubit.captureGroupId,
                      onSubmit: (submission) async {
                        final result = await cubit.submitSeed(
                          submission.text,
                          submission.mentions,
                          seedId: submission.seedId,
                          isRetry: submission.isRetry,
                        );
                        result.throwIfRefused();
                        if (result.isDone && mounted) {
                          setState(() {
                            _unsent = const CaptureDraft();
                            _activeChainRootSeed = result.seed;
                            _activeChainMentions = submission.mentions;
                            _activeChainCaptured = result;
                          });
                        }
                        return result.isDone;
                      },
                    ),
                    const SizedBox(height: 24),

                    // 3. Favorites Section (above Recent Seeds, with 1st-level children + Drag & Drop)
                    FavoritesSection(
                      favorites: state.favoriteEntities,
                      directChildrenMap: state.directChildrenMap,
                      grandchildCountsMap: state.grandchildCountsMap,
                      onDropNode: (dragged, target) => _handleReparentDrop(context, cubit, dragged, target),
                      onToggleFavorite: (entity) => cubit.toggleFavorite(entity),
                      onArchive: (entity) => cubit.archiveEntity(entity),
                      onDelete: (entity) => cubit.deleteEntity(entity),
                      onEntityReturned: () => cubit.loadEntities(),
                    ),
                    const SizedBox(height: 24),

                    // 4. Recent Seeds Section (1-level nested grouping + Drag & Drop)
                    RecentSeedsSection(
                      seeds: state.seeds,
                      seedGroups: state.recentSeedGroups,
                      onRefresh: () => cubit.loadEntities(),
                      onDropNode: (dragged, target) => _handleReparentDrop(context, cubit, dragged, target),
                      onToggleFavorite: (entity) => cubit.toggleFavorite(entity),
                      onArchive: (entity) => cubit.archiveEntity(entity),
                      onDelete: (entity) => cubit.deleteEntity(entity),
                      onEntityReturned: () => cubit.loadEntities(),
                    ),
                    const SizedBox(height: 24),

                    // 5. Active Entities Section (unified tile UI + 1st-level children + Drag & Drop)
                    if (state.activeEntities.isNotEmpty) ...[
                      ActiveEntitiesSection(
                        entities: state.activeEntities,
                        directChildrenMap: state.directChildrenMap,
                        grandchildCountsMap: state.grandchildCountsMap,
                        onDropNode: (dragged, target) => _handleReparentDrop(context, cubit, dragged, target),
                        onToggleFavorite: (entity) => cubit.toggleFavorite(entity),
                        onArchive: (entity) => cubit.archiveEntity(entity),
                        onDelete: (entity) => cubit.deleteEntity(entity),
                        onEntityReturned: () => cubit.loadEntities(),
                      ),
                      const SizedBox(height: 24),
                    ],

                    // 6. How LifeOS Works Section
                    HowLifeOsWorksSection(
                      seedCount: state.seedCount,
                      activeCount: state.activeEntityCount,
                    ),
                  ],
                ),
              ),

              // Chained Seed Capture Modal Overlay ("Raccogli una catena di semi")
              if (_activeChainRootSeed != null)
                ChainedCaptureOverlay(
                  initialSeed: _activeChainRootSeed!,
                  initialMentions: _activeChainMentions,
                  key: ValueKey('chained_${_activeChainRootSeed!.id}'),
                  captured: _activeChainCaptured,
                  availableEntities: allEntities,
                  entityRepository: getIt<LifeEntityRepository>(),
                  relationRepository: getIt<EntityRelationRepository>(),
                  collections: state.collections,
                  taskStore: TaskServiceEntityTasks.registered,
                  keepUnsent: (unsent) {
                    _unsent = unsent;
                    return true;
                  },
                  onDismiss: () => _closeChain(cubit.captureGroupId),
                  onReturned: () {
                    if (mounted) cubit.loadEntities();
                  },
                  onSeedUpdated: (updated) => cubit.onSeedUpdated(updated),
                  onChildSeedAdded: (newSeed, parentId) =>
                      cubit.onSeedAdded(newSeed, parentId: parentId),
                  onChildSeedMoved: (childId, fromParentId, parentId) => cubit.onSeedMoved(
                    childId,
                    fromParentId: fromParentId,
                    parentId: parentId,
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _handleReparentDrop(
    BuildContext context,
    LifeOsCenterCubit cubit,
    LifeEntity dragged,
    LifeEntity target,
  ) async {
    final result = await cubit.reparentNode(dragged: dragged, targetParent: target);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          result.success
              ? 'Spostato "${dragged.title}" dentro "${target.title}"'
              : (result.errorMessage ?? 'Impossibile spostare il nodo.'),
        ),
        backgroundColor: result.success ? AppTheme.success : AppTheme.error,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Widget _buildSystemOrientationHeader(LifeOsCenterState state) {
    return Material(
      color: const Color(0xFF18181B),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        key: const Key('life_os_orientation_banner'),
        borderRadius: BorderRadius.circular(16),
        onTap: () async {
          await context.push('/life_os/explore');
          if (mounted) {
            context.read<LifeOsCenterCubit>().loadEntities();
          }
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white.withOpacity(0.06)),
          ),
          child: Row(
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: state.isLoading
                      ? const Color(0xFFF59E0B)
                      : const Color(0xFF10B981),
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  state.isLoading
                      ? 'Sincronizzazione in corso...'
                      : '${state.seedCount} ${state.seedCount == 1 ? "Seme" : "Semi"} in attesa · ${state.activeEntityCount} ${state.activeEntityCount == 1 ? "Attiva" : "Attive"}',
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              const Icon(Icons.explore_outlined, size: 18, color: Colors.white70),
            ],
          ),
        ),
      ),
    );
  }
}
