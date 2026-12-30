import 'package:flutter/material.dart';
import 'package:solducci/core/di/service_locator.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/domain/models/project_scope_context.dart';
import 'package:solducci/features/life_os/domain/services/project_hierarchy_service.dart';
import 'package:solducci/features/life_os/presentation/controllers/entity_vitrine_state.dart';
import 'package:solducci/features/life_os/presentation/widgets/entity_lists_section.dart';
import 'package:solducci/features/life_os/presentation/widgets/entity_connections_section.dart';
import 'package:solducci/features/life_os/presentation/widgets/entity_genealogy_hero.dart';
import 'package:solducci/features/life_os/domain/services/seed_capture_service.dart';
import 'package:solducci/features/life_os/presentation/widgets/symbol_input.dart';
import 'package:solducci/features/life_os/presentation/widgets/living_block_card.dart';
import 'package:solducci/theme/app_theme.dart';

/// Progressive Modular Dashboard for a Project.
/// Dynamically self-assembles its modules based on structural depth
/// computed by [ProjectScopeContext].
class ProjectDashboardView extends StatefulWidget {
  final LifeEntity rootProject;
  final List<ConnectedEntityItem> parents;
  final List<ConnectedEntityItem> children;
  final List<LifeEntity> siblings;
  final bool isSiblingCarouselActive;
  final VoidCallback? onToggleSiblingCarousel;
  final List<ConnectedEntityItem> connections;
  final List<PropertyTemplate> roleTemplates;

  /// Where this project is catalogued (see EntityMembershipPanel).
  final Widget? collectionsPanel;
  final VoidCallback? onTapCurrentEntity;
  final VoidCallback? onAddConnection;
  final void Function(String optionId)? onAddToCollection;
  final VoidCallback? onConnectionReturned;
  final VoidCallback onSwitchToFolders;
  final VoidCallback onSwitchToGraph;

  /// Stores what is written here: a new thought or a change to one.
  final Future<bool> Function(SeedSubmission submission)? onWrite;
  final SymbolSource? symbolSource;
  final void Function(String blockId)? onDeleteThought;
  final void Function(EntityBlock block)? onDeleteBlock;
  final LifeEntity? Function(EntityBlock block)? linkedEntityResolver;
  final Map<String, List<LifeEntity>> subChildrenByChildId;
  final double topHeaderHeight;
  final double bottomInset;

  /// Where work on the project stopped, shown first.
  final Widget? resumeNote;

  const ProjectDashboardView({
    super.key,
    required this.rootProject,
    this.parents = const [],
    this.children = const [],
    this.siblings = const [],
    this.isSiblingCarouselActive = false,
    this.onToggleSiblingCarousel,
    this.connections = const [],
    this.roleTemplates = const [],
    this.collectionsPanel,
    this.onTapCurrentEntity,
    this.onAddConnection,
    this.onAddToCollection,
    this.onConnectionReturned,
    required this.onSwitchToFolders,
    required this.onSwitchToGraph,
    this.onWrite,
    this.symbolSource,
    this.onDeleteThought,
    this.onDeleteBlock,
    this.linkedEntityResolver,
    this.subChildrenByChildId = const {},
    this.topHeaderHeight = 80,
    this.bottomInset = 96,
    this.resumeNote,
  });

  @override
  State<ProjectDashboardView> createState() => _ProjectDashboardViewState();
}

class _ProjectDashboardViewState extends State<ProjectDashboardView> {
  ProjectHierarchyService? _hierarchyService;
  late final SymbolInput _thought = SymbolInput.add(widget.symbolSource);

  ProjectScopeContext? _context;

  @override
  void initState() {
    super.initState();
    _hierarchyService = getIt.isRegistered<ProjectHierarchyService>()
        ? getIt<ProjectHierarchyService>()
        : null;
    _evaluateContext();
  }

  @override
  void dispose() {
    _thought.dispose();
    super.dispose();
  }

  Future<void> _evaluateContext() async {
    try {
      List<ProjectHierarchyNode> tree = [];
      final descendants = <LifeEntity>[];
      if (_hierarchyService != null) {
        tree = await _hierarchyService!.buildHierarchyTree(widget.rootProject.id);
        void collect(ProjectHierarchyNode node) {
          descendants.add(node.entity);
          for (final child in node.children) {
            collect(child);
          }
        }
        for (final node in tree) {
          collect(node);
        }
      }

      final modules = ProjectScopeContext.evaluateModules(
        directChildrenCount: tree.length,
        totalDescendantCount: descendants.length,
        blockCount: widget.rootProject.blocks.length,
      );

      if (mounted) {
        setState(() {
          _context = ProjectScopeContext(
            rootEntity: widget.rootProject,
            hierarchyTree: tree,
            descendants: descendants,
            activeModules: modules,
          );
        });
      }
    } catch (_) {}
  }

  void _submitThought() {
    final write = widget.onWrite;
    if (write != null) _thought.send(write);
  }

  @override
  Widget build(BuildContext context) {
    final scope = _context;
    final modules = scope?.activeModules ?? {
      ProjectModuleType.heroHeader,
      ProjectModuleType.thoughtStream,
    };

    final centerKey = const ValueKey<String>('project_dashboard_center_sliver');
    final hasParents = widget.parents.isNotEmpty;

    return LayoutBuilder(
      builder: (context, constraints) {
        final viewportH = constraints.maxHeight > 0 ? constraints.maxHeight : 600.0;
        final anchorY = (widget.topHeaderHeight - 28.0).clamp(16.0, viewportH * 0.35);
        final anchorFraction = (anchorY / viewportH).clamp(0.0, 0.35);

        return CustomScrollView(
          center: centerKey,
          anchor: anchorFraction,
          physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
          slivers: [
            if (hasParents)
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(16, widget.topHeaderHeight + 14, 16, 0),
                  child: EntityParentsHeroSection(
                    parents: widget.parents,
                    onEntityReturned: widget.onConnectionReturned,
                    onLongPressParent: widget.onToggleSiblingCarousel,
                  ),
                ),
              ),
            SliverPadding(
              key: centerKey,
              padding: EdgeInsets.fromLTRB(16, 0, 16, widget.bottomInset),
          sliver: SliverList(
            delegate: SliverChildListDelegate([
              if (widget.resumeNote case final note?) ...[note, const SizedBox(height: 14)],
              // 1. Vertical Genealogy Hero (Current Project pinned at top + Children below)
              if (modules.contains(ProjectModuleType.heroHeader)) ...[
                EntityCurrentAndChildrenHeroSection(
                  currentEntity: widget.rootProject,
                  parents: widget.parents,
                  children: widget.children,
                  reserveParentArrowSlot: true,
                  siblings: widget.siblings,
                  isSiblingCarouselActive: widget.isSiblingCarouselActive,
                  onToggleSiblingCarousel: widget.onToggleSiblingCarousel,
                  onTapCurrentEntity: widget.onTapCurrentEntity ?? () {},
                  onAddConnection: widget.onAddConnection,
                  onEntityReturned: widget.onConnectionReturned,
                ),
                if (widget.rootProject.description != null &&
                    widget.rootProject.description!.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Text(
                    widget.rootProject.description!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white70, fontSize: 13.5, height: 1.45),
                  ),
                ],
                const SizedBox(height: 16),
              ],

              // 1b. Special Collections (e.g. "Idee") & non-hierarchical Connections
              if (widget.collectionsPanel != null) widget.collectionsPanel!,
              EntityListsSection(
                connections: widget.connections,
                roleTemplates: widget.roleTemplates,
                onAddToCollection: widget.onAddToCollection,
                onEntityReturned: widget.onConnectionReturned,
              ),
              EntityConnectionsPropertyRow(
                connections: widget.connections
                    .where((c) => !EntityListsSection.isListConnection(
                          c,
                          {for (final t in widget.roleTemplates) if (t.isList) t.key},
                        ))
                    .toList(),
                onAddConnection: widget.onAddConnection,
                onConnectionReturned: widget.onConnectionReturned,
              ),
              const SizedBox(height: 6),

              // 2. Continuity Pulse
              if (modules.contains(ProjectModuleType.continuityPulse)) ...[
                _buildContinuityPulse(),
                const SizedBox(height: 16),
              ],

              // 3. Thought Stream & Quick Add Composer
              if (modules.contains(ProjectModuleType.thoughtStream)) ...[
                _buildThoughtStream(),
              ],
            ]),
          ),
        ),
          ],
        );
      },
    );
  }

  Widget _buildContinuityPulse() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFF1E1B4B).withOpacity(0.4),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.primary.withOpacity(0.25)),
      ),
      child: const Row(
        children: [
          Icon(Icons.bolt_rounded, color: AppTheme.primary, size: 20),
          SizedBox(width: 10),
          Expanded(
            child: Text(
              'Flusso attivo: aggiungi pensieri in coda per approfondire il contesto senza perdere il filo.',
              style: TextStyle(color: Colors.white70, fontSize: 12, height: 1.3),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildThoughtStream() {
    final blocks = widget.rootProject.blocks;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF18181B),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withOpacity(0.06)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.notes_rounded, color: AppTheme.primary, size: 18),
              SizedBox(width: 8),
              Text(
                'Filo dei Pensieri & Note',
                style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.bold),
              ),
            ],
          ),
          const SizedBox(height: 12),

          if (blocks.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Text(
                'Ancora nessun pensiero aggiunto. Inizia a scrivere qui sotto.',
                style: TextStyle(color: Colors.white38, fontSize: 12),
              ),
            )
          else
            for (final block in blocks) ...[
              Builder(builder: (context) {
                final linked = widget.linkedEntityResolver?.call(block);
                final subChildren = linked != null
                    ? (widget.subChildrenByChildId[linked.id] ?? const <LifeEntity>[])
                    : const <LifeEntity>[];
                return LivingBlockCard(
                  block: block,
                  linkedEntity: linked,
                  children: subChildren,
                  onSave: (submission) async => await widget.onWrite?.call(submission) ?? false,
                  source: widget.symbolSource,
                  ownerName: widget.rootProject.title,
                  onDelete: () {
                    if (widget.onDeleteBlock != null) {
                      widget.onDeleteBlock!(block);
                    } else {
                      widget.onDeleteThought?.call(block.id);
                    }
                  },
                  onEntityReturned: widget.onConnectionReturned,
                );
              }),
            ],

          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: SymbolField(
                  input: _thought,
                  targetName: widget.rootProject.title,
                  helpAbove: true,
                  minLines: 1,
                  maxLines: 4,
                  keyboardType: TextInputType.text,
                  textInputAction: TextInputAction.send,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  onSubmitted: (_) => _submitThought(),
                  decoration: InputDecoration(
                    hintText: 'Aggiungi pensiero in coda al progetto...',
                    hintStyle: const TextStyle(color: Colors.white30, fontSize: 13),
                    filled: true,
                    fillColor: const Color(0xFF202024),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                icon: const Icon(Icons.arrow_upward_rounded, size: 18),
                style: IconButton.styleFrom(
                  backgroundColor: AppTheme.primary,
                  foregroundColor: Colors.black,
                ),
                onPressed: _submitThought,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
