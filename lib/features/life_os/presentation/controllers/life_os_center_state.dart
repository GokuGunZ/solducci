import 'package:equatable/equatable.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';

enum LifeOsCenterStatus { initial, loading, success, failure }

/// Aggregated 1-level group entry for the "Semi Recenti" list.
/// Represents either a root seed with its direct nested child seeds,
/// or an existing parent entity promoted into Recent Seeds with only its new child seeds nested underneath.
class RecentSeedGroup extends Equatable {
  final LifeEntity root;
  final List<LifeEntity> children;
  final DateTime sortActivityAt;
  final bool isParentPromoted;
  final Map<String, int> grandchildCounts;

  const RecentSeedGroup({
    required this.root,
    this.children = const [],
    required this.sortActivityAt,
    this.isParentPromoted = false,
    this.grandchildCounts = const {},
  });

  @override
  List<Object?> get props => [
        root,
        children,
        sortActivityAt,
        isParentPromoted,
        grandchildCounts,
      ];
}

class LifeOsCenterState extends Equatable {
  final LifeOsCenterStatus status;
  final List<LifeEntity> seeds;

  /// Collections not archived, for `<Name` and their schemas in the capture
  /// bar. Null until they have been read.
  final List<LifeEntity>? collections;
  final List<LifeEntity> activeEntities;
  final List<LifeEntity> favoriteEntities;
  final List<RecentSeedGroup> recentSeedGroups;
  /// childId → primary parent id (the one shown when a single path is needed).
  final Map<String, String> childToParentMap;

  /// childId → every parent id, primary first.
  final Map<String, List<String>> childToParentsMap;

  /// Entities on a `partOf` loop: no view would show them as roots.
  final Set<String> cyclicEntityIds;
  final Map<String, List<LifeEntity>> directChildrenMap;
  final Map<String, int> grandchildCountsMap;
  final bool isCapturing;
  final String? captureError;
  final String? lastFailedCaptureTitle;
  final String? generalError;

  const LifeOsCenterState({
    this.status = LifeOsCenterStatus.initial,
    this.seeds = const [],
    this.collections,
    this.activeEntities = const [],
    this.favoriteEntities = const [],
    this.recentSeedGroups = const [],
    this.childToParentMap = const {},
    this.childToParentsMap = const {},
    this.cyclicEntityIds = const {},
    this.directChildrenMap = const {},
    this.grandchildCountsMap = const {},
    this.isCapturing = false,
    this.captureError,
    this.lastFailedCaptureTitle,
    this.generalError,
  });

  bool get isLoading => status == LifeOsCenterStatus.loading;
  bool get hasError => status == LifeOsCenterStatus.failure || captureError != null;

  int get seedCount => seeds.length;
  int get activeEntityCount => activeEntities.length;
  int get totalEntityCount => seedCount + activeEntityCount;

  LifeOsCenterState copyWith({
    LifeOsCenterStatus? status,
    List<LifeEntity>? seeds,
    List<LifeEntity>? collections,
    List<LifeEntity>? activeEntities,
    List<LifeEntity>? favoriteEntities,
    List<RecentSeedGroup>? recentSeedGroups,
    Map<String, String>? childToParentMap,
    Map<String, List<String>>? childToParentsMap,
    Set<String>? cyclicEntityIds,
    Map<String, List<LifeEntity>>? directChildrenMap,
    Map<String, int>? grandchildCountsMap,
    bool? isCapturing,
    String? Function()? captureError,
    String? Function()? lastFailedCaptureTitle,
    String? Function()? generalError,
  }) {
    return LifeOsCenterState(
      status: status ?? this.status,
      seeds: seeds ?? this.seeds,
      collections: collections ?? this.collections,
      activeEntities: activeEntities ?? this.activeEntities,
      favoriteEntities: favoriteEntities ?? this.favoriteEntities,
      recentSeedGroups: recentSeedGroups ?? this.recentSeedGroups,
      childToParentMap: childToParentMap ?? this.childToParentMap,
      childToParentsMap: childToParentsMap ?? this.childToParentsMap,
      cyclicEntityIds: cyclicEntityIds ?? this.cyclicEntityIds,
      directChildrenMap: directChildrenMap ?? this.directChildrenMap,
      grandchildCountsMap: grandchildCountsMap ?? this.grandchildCountsMap,
      isCapturing: isCapturing ?? this.isCapturing,
      captureError: captureError != null ? captureError() : this.captureError,
      lastFailedCaptureTitle: lastFailedCaptureTitle != null
          ? lastFailedCaptureTitle()
          : this.lastFailedCaptureTitle,
      generalError: generalError != null ? generalError() : this.generalError,
    );
  }

  @override
  List<Object?> get props => [
        status,
        seeds,
        collections,
        activeEntities,
        favoriteEntities,
        recentSeedGroups,
        childToParentMap,
        childToParentsMap,
        cyclicEntityIds,
        directChildrenMap,
        grandchildCountsMap,
        isCapturing,
        captureError,
        lastFailedCaptureTitle,
        generalError,
      ];
}
