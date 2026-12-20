import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:solducci/core/di/service_locator.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/domain/repositories/repositories.dart';
import 'package:solducci/features/life_os/presentation/widgets/graph/ego_graph_painter.dart';
import 'package:solducci/features/life_os/presentation/widgets/graph/node_inspection_card.dart';
import 'package:solducci/features/life_os/presentation/widgets/life_os_role_style.dart';
import 'package:solducci/theme/app_theme.dart';

/// Interactive Focused Ego-Graph View.
/// Renders an anti-clutter radial visualization centered on the current level,
/// maintaining ancestor cluster context, supporting pan/zoom, inline node
/// expansion, and double-tap / button drill-down.
class ProjectGraphView extends StatefulWidget {
  final LifeEntity rootProject;
  final LifeEntityRepository? entityRepository;
  final EntityRelationRepository? relationRepository;
  final VoidCallback? onNavigationStateChanged;
  final double topInset;
  final double bottomInset;

  const ProjectGraphView({
    super.key,
    required this.rootProject,
    this.entityRepository,
    this.relationRepository,
    this.onNavigationStateChanged,
    this.topInset = 0,
    this.bottomInset = 96,
  });

  @override
  State<ProjectGraphView> createState() => ProjectGraphViewState();
}

class ProjectGraphViewState extends State<ProjectGraphView> {
  late final LifeEntityRepository _entityRepo;
  late final EntityRelationRepository _relationRepo;

  late LifeEntity _currentFocalEntity;
  final List<LifeEntity> _breadcrumbs = [];
  List<LifeEntity> _immediateChildren = [];
  final Map<String, int> _childCounts = {};
  LifeEntity? _parentContextEntity;

  LifeEntity? _selectedEntity;
  bool _isLoading = true;
  String? _errorMessage;

  // Inline node expansion state
  final Set<String> _expandedNodeIds = {};
  final Map<String, List<LifeEntity>> _expandedChildrenByParent = {};
  final Set<String> _loadingExpandedIds = {};

  // Pan & zoom state
  Offset _panOffset = Offset.zero;
  double _scale = 1.0;
  double _baseScale = 1.0;
  Offset _lastScaleFocalPoint = Offset.zero;

  /// Whether pressing Back should be handled internally by the graph explorer
  /// (dismissing node inspection card or ascending one breadcrumb level).
  bool get canNavigateBack => _selectedEntity != null || _breadcrumbs.length > 1;

  /// Consumes a back gesture if possible; returns true if handled internally.
  bool handleBackPress() {
    if (_selectedEntity != null) {
      setState(() => _selectedEntity = null);
      widget.onNavigationStateChanged?.call();
      return true;
    }
    if (_breadcrumbs.length > 1) {
      _ascendToBreadcrumb(_breadcrumbs.length - 2);
      return true;
    }
    return false;
  }

  // Gesture tracking
  Offset? _lastTapPosition;
  DateTime? _lastTapTime;

  @override
  void initState() {
    super.initState();
    _entityRepo = widget.entityRepository ?? getIt<LifeEntityRepository>();
    _relationRepo = widget.relationRepository ?? getIt<EntityRelationRepository>();

    _currentFocalEntity = widget.rootProject;
    _breadcrumbs.add(widget.rootProject);
    _loadFocalLevel();
  }

  Future<void> _loadFocalLevel() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _selectedEntity = null;
      _expandedNodeIds.clear();
      _expandedChildrenByParent.clear();
      _loadingExpandedIds.clear();
      _panOffset = Offset.zero;
      _scale = 1.0;
    });

    try {
      // 1. Fetch children of _currentFocalEntity
      final loaded = await _fetchChildrenWithGrandCounts(_currentFocalEntity.id);
      final children = <LifeEntity>[];
      for (final item in loaded) {
        children.add(item.entity);
        _childCounts[item.entity.id] = item.grandCount;
      }

      // 2. Fetch parent context if not at root
      LifeEntity? parent;
      if (_breadcrumbs.length > 1) {
        parent = _breadcrumbs[_breadcrumbs.length - 2];
      }

      if (mounted) {
        setState(() {
          _immediateChildren = children;
          _parentContextEntity = parent;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = 'Errore durante il caricamento del grafo: $e';
        });
      }
    }
  }

  Future<List<({LifeEntity entity, int grandCount})>> _fetchChildrenWithGrandCounts(
    String parentId,
  ) async {
    final relations = await _relationRepo.getRelationsForTarget(
      parentId,
      TargetType.entity,
    );

    final childIds = relations
        .where((r) => r.relationType == RelationType.partOf)
        .map((r) => r.sourceId)
        .toList();

    final results = await Future.wait(childIds.map((cid) async {
      final pair = await Future.wait<dynamic>([
        _entityRepo.getEntityById(cid),
        _relationRepo.getRelationsForTarget(cid, TargetType.entity),
      ]);
      final ent = pair[0] as LifeEntity?;
      if (ent == null) return null;
      final grandRel = pair[1] as List<EntityRelation>;
      final gCount =
          grandRel.where((r) => r.relationType == RelationType.partOf).length;
      return (entity: ent, grandCount: gCount);
    }));

    return results.whereType<({LifeEntity entity, int grandCount})>().toList();
  }

  Future<void> _toggleNodeExpansion(LifeEntity nodeEntity) async {
    if (nodeEntity.id == _currentFocalEntity.id) return;

    if (_expandedNodeIds.contains(nodeEntity.id)) {
      setState(() => _expandedNodeIds.remove(nodeEntity.id));
      return;
    }

    if (_expandedChildrenByParent.containsKey(nodeEntity.id)) {
      setState(() => _expandedNodeIds.add(nodeEntity.id));
      return;
    }

    if (_loadingExpandedIds.contains(nodeEntity.id)) return;
    setState(() => _loadingExpandedIds.add(nodeEntity.id));

    try {
      final loaded = await _fetchChildrenWithGrandCounts(nodeEntity.id);
      if (!mounted) return;
      final children = <LifeEntity>[];
      for (final item in loaded) {
        children.add(item.entity);
        _childCounts[item.entity.id] = item.grandCount;
      }
      setState(() {
        _expandedChildrenByParent[nodeEntity.id] = children;
        _expandedNodeIds.add(nodeEntity.id);
        _loadingExpandedIds.remove(nodeEntity.id);
      });
    } catch (_) {
      if (mounted) {
        setState(() => _loadingExpandedIds.remove(nodeEntity.id));
      }
    }
  }

  void _descendIntoNode(LifeEntity child) {
    HapticFeedback.mediumImpact();
    setState(() {
      _currentFocalEntity = child;
      _breadcrumbs.add(child);
    });
    widget.onNavigationStateChanged?.call();
    _loadFocalLevel();
  }

  void _ascendToBreadcrumb(int index) {
    if (index >= _breadcrumbs.length - 1) return;
    HapticFeedback.lightImpact();
    setState(() {
      final target = _breadcrumbs[index];
      _breadcrumbs.removeRange(index + 1, _breadcrumbs.length);
      _currentFocalEntity = target;
    });
    widget.onNavigationStateChanged?.call();
    _loadFocalLevel();
  }

  void _handleTapDown(TapDownDetails details, Size canvasSize) {
    final localPos = details.localPosition;
    final graph = _buildGraphData(canvasSize);

    for (final node in graph.nodes.reversed) {
      final hitRadius =
          (node.isClusterPill ? 50.0 : (node.radius + 12.0));
      if ((node.position - localPos).distance <= hitRadius) {
        if (node.isClusterPill) {
          // Tapping parent cluster pill ascends
          _ascendToBreadcrumb(_breadcrumbs.length - 2);
          return;
        }

        // Check for double-tap detection
        final now = DateTime.now();
        if (_lastTapTime != null &&
            now.difference(_lastTapTime!).inMilliseconds < 350 &&
            _lastTapPosition != null &&
            (_lastTapPosition! - localPos).distance < 30) {
          // Double-tap confirmed!
          if (!node.isFocalRoot) {
            _descendIntoNode(node.entity);
          }
          _lastTapTime = null;
          return;
        }

        _lastTapTime = now;
        _lastTapPosition = localPos;

        HapticFeedback.selectionClick();
        setState(() {
          _selectedEntity = node.entity;
        });
        widget.onNavigationStateChanged?.call();
        return;
      }
    }

    // Tap outside nodes dismisses selection
    if (_selectedEntity != null) {
      setState(() {
        _selectedEntity = null;
      });
      widget.onNavigationStateChanged?.call();
    }
  }

  void _handleLongPressStart(LongPressStartDetails details, Size canvasSize) {
    final localPos = details.localPosition;
    final graph = _buildGraphData(canvasSize);

    for (final node in graph.nodes.reversed) {
      if (node.isClusterPill || node.isFocalRoot) continue;
      final hitRadius = node.radius + 12.0;
      if ((node.position - localPos).distance <= hitRadius) {
        final childCount = _childCounts[node.entity.id] ?? 0;
        if (childCount == 0 && !_expandedNodeIds.contains(node.entity.id)) {
          return;
        }
        HapticFeedback.mediumImpact();
        setState(() {
          _selectedEntity = node.entity;
        });
        widget.onNavigationStateChanged?.call();
        _toggleNodeExpansion(node.entity);
        return;
      }
    }
  }

  void _handleScaleStart(ScaleStartDetails details) {
    _baseScale = _scale;
    _lastScaleFocalPoint = details.localFocalPoint;
  }

  void _handleScaleUpdate(ScaleUpdateDetails details) {
    setState(() {
      final delta = details.localFocalPoint - _lastScaleFocalPoint;
      _lastScaleFocalPoint = details.localFocalPoint;
      _panOffset += delta;
      if (details.scale != 1.0) {
        _scale = (_baseScale * details.scale).clamp(0.55, 2.2);
      }
    });
  }

  Offset _applyTransform(Offset graphPos, Offset baseCenter) {
    return baseCenter + _panOffset + (graphPos - baseCenter) * _scale;
  }

  ({List<VisualGraphNode> nodes, List<VisualGraphEdge> edges, Offset center})
      _buildGraphData(Size size) {
    final baseCenter = Offset(size.width / 2, size.height / 2);
    final transformedCenter = _applyTransform(baseCenter, baseCenter);
    final nodes = <VisualGraphNode>[];
    final edges = <VisualGraphEdge>[];

    // 1. Focal Root Node
    nodes.add(VisualGraphNode(
      entity: _currentFocalEntity,
      position: transformedCenter,
      radius: 36 * _scale,
      isFocalRoot: true,
      isSelected: _selectedEntity?.id == _currentFocalEntity.id,
      childCount: _immediateChildren.length,
    ));

    // 2. Parent Cluster Pill (if applicable)
    if (_parentContextEntity != null) {
      final pillPos = _applyTransform(
        Offset(baseCenter.dx, baseCenter.dy - 180),
        baseCenter,
      );
      nodes.add(VisualGraphNode(
        entity: _parentContextEntity!,
        position: pillPos,
        radius: 20 * _scale,
        isClusterPill: true,
      ));
      edges.add(VisualGraphEdge(
        from: transformedCenter,
        to: pillPos,
        isHighlighted: false,
      ));
    }

    // 3. Immediate Children arranged orbitally + recursive expanded descendants
    final childCount = _immediateChildren.length;
    final orbitRadius = childCount > 5 ? 160.0 : 130.0;
    final visited = <String>{
      _currentFocalEntity.id,
      ..._immediateChildren.map((c) => c.id),
    };

    for (int i = 0; i < childCount; i++) {
      final child = _immediateChildren[i];
      final angle = (2 * math.pi / childCount) * i - (math.pi / 2);
      final childGraphPos = Offset(
        baseCenter.dx + orbitRadius * math.cos(angle),
        baseCenter.dy + orbitRadius * math.sin(angle),
      );
      final childPos = _applyTransform(childGraphPos, baseCenter);
      final isChildSelected = _selectedEntity?.id == child.id;

      nodes.add(VisualGraphNode(
        entity: child,
        position: childPos,
        radius: 24 * _scale,
        childCount: _childCounts[child.id] ?? 0,
        isSelected: isChildSelected,
      ));
      edges.add(VisualGraphEdge(
        from: transformedCenter,
        to: childPos,
        isHighlighted: isChildSelected,
      ));

      if (_expandedNodeIds.contains(child.id)) {
        _appendExpandedDescendants(
          parent: child,
          parentGraphPos: childGraphPos,
          parentScreenPos: childPos,
          baseAngle: angle,
          depth: 2,
          baseCenter: baseCenter,
          isParentSelected: isChildSelected,
          visited: visited,
          nodes: nodes,
          edges: edges,
        );
      }
    }

    return (nodes: nodes, edges: edges, center: transformedCenter);
  }

  void _appendExpandedDescendants({
    required LifeEntity parent,
    required Offset parentGraphPos,
    required Offset parentScreenPos,
    required double baseAngle,
    required int depth,
    required Offset baseCenter,
    required bool isParentSelected,
    required Set<String> visited,
    required List<VisualGraphNode> nodes,
    required List<VisualGraphEdge> edges,
  }) {
    final subChildren =
        _expandedChildrenByParent[parent.id] ?? const <LifeEntity>[];
    final subCount = subChildren.length;
    if (subCount == 0) return;

    final maxSpread = math.max(0.55, math.pi * 0.85 - (depth - 2) * 0.14);
    final spread = math.min(maxSpread, subCount * 0.48);
    final decay = math.max(0.62, 1.0 - (depth - 2) * 0.08);
    final subRadius = (subCount > 4 ? 105.0 : 88.0) * decay;
    final nodeRadius = math.max(14.0, 19.0 - (depth - 2) * 1.8) * _scale;

    for (int j = 0; j < subCount; j++) {
      final sub = subChildren[j];
      if (!visited.add(sub.id)) continue;

      final offsetAngle = subCount == 1
          ? 0.0
          : -spread / 2 + (spread / (subCount - 1)) * j;
      final subAngle = baseAngle + offsetAngle;
      final subGraphPos = Offset(
        parentGraphPos.dx + subRadius * math.cos(subAngle),
        parentGraphPos.dy + subRadius * math.sin(subAngle),
      );
      final subPos = _applyTransform(subGraphPos, baseCenter);
      final isSubSelected = _selectedEntity?.id == sub.id;

      nodes.add(VisualGraphNode(
        entity: sub,
        position: subPos,
        radius: nodeRadius,
        childCount: _childCounts[sub.id] ?? 0,
        isSelected: isSubSelected,
      ));
      edges.add(VisualGraphEdge(
        from: parentScreenPos,
        to: subPos,
        isHighlighted: isParentSelected || isSubSelected,
      ));

      if (_expandedNodeIds.contains(sub.id)) {
        _appendExpandedDescendants(
          parent: sub,
          parentGraphPos: subGraphPos,
          parentScreenPos: subPos,
          baseAngle: subAngle,
          depth: depth + 1,
          baseCenter: baseCenter,
          isParentSelected: isSubSelected,
          visited: visited,
          nodes: nodes,
          edges: edges,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isTransformed =
        _panOffset != Offset.zero || (_scale - 1.0).abs() > 0.05;

    return Stack(
      children: [
        // 1. Full-bleed Interactive Graph Canvas
        Positioned.fill(
          child: _isLoading
              ? const Center(
                  child: CircularProgressIndicator(color: AppTheme.primary),
                )
              : _errorMessage != null
                  ? Center(
                      child: Text(
                        _errorMessage!,
                        style: const TextStyle(color: AppTheme.error),
                      ),
                    )
                  : LayoutBuilder(
                      builder: (context, constraints) {
                        final size = Size(
                          constraints.maxWidth,
                          constraints.maxHeight,
                        );
                        final graph = _buildGraphData(size);

                        return GestureDetector(
                          onTapDown: (details) => _handleTapDown(details, size),
                          onLongPressStart: (details) =>
                              _handleLongPressStart(details, size),
                          onScaleStart: _handleScaleStart,
                          onScaleUpdate: _handleScaleUpdate,
                          child: Container(
                            color: const Color(0xFF09090B),
                            width: size.width,
                            height: size.height,
                            child: CustomPaint(
                              painter: EgoGraphPainter(
                                nodes: graph.nodes,
                                edges: graph.edges,
                                center: graph.center,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
        ),

        // 2. Mini-informative Header Card (below transparent top header)
        Positioned(
          top: widget.topInset + 8,
          left: 16,
          right: 16,
          child: _buildMiniInfoCard(),
        ),

        // 3. Recenter button (when panned or zoomed)
        if (isTransformed && !_isLoading)
          Positioned(
            right: 16,
            bottom: (_selectedEntity != null
                    ? widget.bottomInset + 168
                    : widget.bottomInset + 12),
            child: Material(
              color: const Color(0xFF18181B).withValues(alpha: 0.92),
              shape: const CircleBorder(),
              elevation: 4,
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: () {
                  HapticFeedback.lightImpact();
                  setState(() {
                    _panOffset = Offset.zero;
                    _scale = 1.0;
                  });
                },
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: AppTheme.primary.withValues(alpha: 0.4),
                    ),
                  ),
                  child: const Icon(
                    Icons.center_focus_strong_rounded,
                    size: 20,
                    color: AppTheme.primary,
                  ),
                ),
              ),
            ),
          ),

        // 4. Inspection Bottom Sheet Card (when a node is selected)
        if (_selectedEntity != null)
          Positioned(
            left: 0,
            right: 0,
            bottom: widget.bottomInset + 8,
            child: NodeInspectionCard(
              entity: _selectedEntity!,
              childCount: _childCounts[_selectedEntity!.id] ?? 0,
              isExpanded: _expandedNodeIds.contains(_selectedEntity!.id),
              onToggleExpand: _selectedEntity!.id == _currentFocalEntity.id
                  ? null
                  : () => _toggleNodeExpansion(_selectedEntity!),
              onDescend: () => _descendIntoNode(_selectedEntity!),
              onClose: () {
                setState(() => _selectedEntity = null);
                widget.onNavigationStateChanged?.call();
              },
            ),
          ),
      ],
    );
  }

  Widget _buildMiniInfoCard() {
    final visibleNodes = <LifeEntity>[
      _currentFocalEntity,
      ..._immediateChildren,
      for (final id in _expandedNodeIds)
        ...(_expandedChildrenByParent[id] ?? const <LifeEntity>[]),
    ];

    final roleCounts = <SemanticRole, int>{};
    for (final entity in visibleNodes) {
      roleCounts[entity.semanticRole] =
          (roleCounts[entity.semanticRole] ?? 0) + 1;
    }

    final focalColor =
        LifeOsRoleStyle.roleColor(_currentFocalEntity.semanticRole);
    final focalIcon =
        LifeOsRoleStyle.roleIcon(_currentFocalEntity.semanticRole);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF141418).withValues(alpha: 0.90),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: focalColor.withValues(alpha: 0.28)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.45),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_breadcrumbs.length > 1) ...[
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (int i = 0; i < _breadcrumbs.length; i++) ...[
                    InkWell(
                      onTap: () => _ascendToBreadcrumb(i),
                      borderRadius: BorderRadius.circular(6),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 2,
                        ),
                        child: Text(
                          _breadcrumbs[i].title,
                          style: TextStyle(
                            color: i == _breadcrumbs.length - 1
                                ? AppTheme.primary
                                : Colors.white54,
                            fontWeight: i == _breadcrumbs.length - 1
                                ? FontWeight.w600
                                : FontWeight.normal,
                            fontSize: 11,
                          ),
                        ),
                      ),
                    ),
                    if (i < _breadcrumbs.length - 1)
                      const Icon(
                        Icons.chevron_right_rounded,
                        size: 14,
                        color: Colors.white30,
                      ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 6),
          ],
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: focalColor.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(focalIcon, size: 16, color: focalColor),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  _currentFocalEntity.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${visibleNodes.length} entità',
                style: const TextStyle(
                  color: Colors.white60,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final role in const [
                SemanticRole.seed,
                SemanticRole.concept,
                SemanticRole.idea,
                SemanticRole.practice,
                SemanticRole.project,
                SemanticRole.entity,
              ])
                if ((roleCounts[role] ?? 0) > 0)
                  _buildRoleStatChip(role, roleCounts[role]!),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            'Trascina per esplorare · Tieni premuto per estendere · 2 tap per entrare',
            style: TextStyle(color: Colors.white38, fontSize: 10),
          ),
        ],
      ),
    );
  }

  Widget _buildRoleStatChip(SemanticRole role, int count) {
    final color = LifeOsRoleStyle.roleColor(role);
    final label = switch (role) {
      SemanticRole.seed => 'Semi',
      SemanticRole.concept => 'Conoscenze',
      SemanticRole.idea => 'Idee',
      SemanticRole.practice => 'Pratiche',
      SemanticRole.project => 'Progetti',
      SemanticRole.entity => 'Entità',
      SemanticRole.collection => 'Collezioni',
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(LifeOsRoleStyle.roleIcon(role), size: 11, color: color),
          const SizedBox(width: 4),
          Text(
            '$count $label',
            style: TextStyle(
              color: color,
              fontSize: 10,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
