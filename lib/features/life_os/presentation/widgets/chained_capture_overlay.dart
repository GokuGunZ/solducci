import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/domain/repositories/repositories.dart';
import 'package:solducci/features/life_os/domain/services/seed_flow_writer.dart';
import 'package:solducci/features/life_os/presentation/widgets/dynamic_capture_bar.dart';
import 'package:solducci/features/life_os/presentation/widgets/life_os_role_style.dart';
import 'package:solducci/theme/app_theme.dart';
import 'package:uuid/uuid.dart';

/// Modal overlay that dims the background and presents the main seed fixed at the top
/// while allowing continuous addition of thoughts and sub-thoughts to its evolutionary flow.
///
/// Direct additions are created at the same level under the main seed (partOf).
/// Nested sub-thoughts can be added inside any secondary item via its "Aggiungi dentro" action.
class ChainedCaptureOverlay extends StatefulWidget {
  final LifeEntity initialSeed;
  final List<SeedMention> initialMentions;

  /// Links of [initialSeed] that could not be stored, offered here for retry.
  final List<SeedMention> failedMentions;
  final List<LifeEntity> availableEntities;
  final LifeEntityRepository entityRepository;
  final EntityRelationRepository relationRepository;
  final VoidCallback onDismiss;
  final void Function(LifeEntity updatedSeed)? onSeedUpdated;
  final void Function(LifeEntity newSeed)? onSeedAdded;
  final void Function(LifeEntity newSeed, String parentId)? onChildSeedAdded;

  /// Opens an entity created from the bar. Defaults to the app's own route.
  final ValueChanged<LifeEntity>? onOpenEntity;

  /// Provides the writer when somebody else owns it: whoever does also reports
  /// [failedMentions] to it and tells the user about writes missing after closing.
  final SeedFlowWriter Function(LifeEntity root)? writerFor;
  final String? mentionStatus;

  /// Room left at the sides of the composer for the floating icon, which also
  /// brings its own dimmed background.
  final EdgeInsets? composerInset;

  /// [initialSeed] was not just written but opened again: its existing children
  /// are shown, and new ones go under it like in a freshly written seed.
  final bool continuing;

  const ChainedCaptureOverlay({
    super.key,
    required this.initialSeed,
    this.initialMentions = const [],
    this.failedMentions = const [],
    this.availableEntities = const [],
    required this.entityRepository,
    required this.relationRepository,
    required this.onDismiss,
    this.onSeedUpdated,
    this.onSeedAdded,
    this.onChildSeedAdded,
    this.onOpenEntity,
    this.writerFor,
    this.mentionStatus,
    this.composerInset,
    this.continuing = false,
  });

  /// Presents [ChainedCaptureOverlay] as a full-screen translucent modal route
  /// (used by the LifeOS Bento Widget and anywhere outside a parent Stack).
  /// Properly handles Android back gesture via the route stack.
  static Future<void> showModal(
    BuildContext context, {
    required LifeEntity initialSeed,
    List<SeedMention> initialMentions = const [],
    List<LifeEntity> availableEntities = const [],
    required LifeEntityRepository entityRepository,
    required EntityRelationRepository relationRepository,
    void Function(LifeEntity updatedSeed)? onSeedUpdated,
    void Function(LifeEntity newSeed)? onSeedAdded,
    void Function(LifeEntity newSeed, String parentId)? onChildSeedAdded,
  }) {
    return Navigator.of(context, rootNavigator: true).push<void>(
      PageRouteBuilder<void>(
        opaque: false,
        barrierDismissible: false,
        barrierColor: Colors.transparent,
        transitionDuration: const Duration(milliseconds: 220),
        reverseTransitionDuration: const Duration(milliseconds: 180),
        pageBuilder: (routeCtx, animation, secondaryAnimation) {
          return FadeTransition(
            opacity: animation,
            child: Material(
              type: MaterialType.transparency,
              child: ChainedCaptureOverlay(
                initialSeed: initialSeed,
                initialMentions: initialMentions,
                availableEntities: availableEntities,
                entityRepository: entityRepository,
                relationRepository: relationRepository,
                onDismiss: () {
                  if (Navigator.of(routeCtx).canPop()) {
                    Navigator.of(routeCtx).pop();
                  }
                },
                onSeedUpdated: onSeedUpdated,
                onSeedAdded: onSeedAdded,
                onChildSeedAdded: onChildSeedAdded,
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  State<ChainedCaptureOverlay> createState() => _ChainedCaptureOverlayState();
}

class _ChainedCaptureOverlayState extends State<ChainedCaptureOverlay> {
  final _uuid = const Uuid();
  late LifeEntity _rootSeed;
  final List<LifeEntity> _childSeeds = [];
  final Map<String, String> _parentMap = {}; // childId -> parentId

  // Genealogy state: ancestor/parent entity if initialSeed was created as a child
  LifeEntity? _parentEntity;

  // Nesting target state (null means adding directly under _rootSeed)
  String? _targetParentId;
  String? _targetParentTitle;

  // Editing state for any item
  String? _editingEntityId;
  final TextEditingController _editController = TextEditingController();

  final ScrollController _scrollController = ScrollController();
  late final SeedFlowWriter _writer;
  bool _loadingExisting = false;

  @override
  void initState() {
    super.initState();
    _rootSeed = widget.initialSeed;
    _writer = widget.writerFor?.call(widget.initialSeed) ??
        (SeedFlowWriter(
          root: widget.initialSeed,
          entityRepository: widget.entityRepository,
          relationRepository: widget.relationRepository,
        )..reportFailedLinks(widget.failedMentions));
    _writer.addListener(_onWriterChanged);
    _loadGenealogy();
    if (widget.continuing) {
      _writer.adopt([widget.initialSeed]);
      _loadExisting();
    }
  }

  /// The direct children the entity already has, in their order.
  Future<void> _loadExisting() async {
    setState(() => _loadingExisting = true);
    final root = widget.initialSeed;
    var children = <LifeEntity>[];
    try {
      final relations = (await widget.relationRepository
              .getRelationsForTarget(root.id, TargetType.entity))
          .where((r) => r.relationType == RelationType.partOf)
          .toList()
        ..sort((a, b) {
          final byOrder = ((a.metadata['order_index'] as num?) ?? 1 << 30)
              .compareTo((b.metadata['order_index'] as num?) ?? 1 << 30);
          return byOrder != 0 ? byOrder : a.createdAt.compareTo(b.createdAt);
        });
      final known = {for (final e in widget.availableEntities) e.id: e};
      final found = await Future.wait([
        for (final r in relations)
          if (known[r.sourceId] case final entity?)
            Future.value(entity)
          else
            widget.entityRepository.getEntityById(r.sourceId).catchError((_) => null),
      ]);
      final seen = <String>{};
      children = [
        for (final entity in found)
          if (entity != null && !entity.isArchived && seen.add(entity.id)) entity,
      ];
    } catch (_) {
      // Shown without them: what is added still goes in the right place
    }
    if (!mounted) return;
    _writer.adopt(children);
    setState(() {
      _loadingExisting = false;
      final added = _childSeeds.map((c) => c.id).toSet();
      _childSeeds.insertAll(0, children.where((c) => !added.contains(c.id)));
      for (final child in children) {
        _parentMap.putIfAbsent(child.id, () => root.id);
      }
    });
  }

  @override
  void dispose() {
    // Not disposed: it may still be writing. It is collected once idle.
    _writer.removeListener(_onWriterChanged);
    _editController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadGenealogy() async {
    String? parentId;

    // 1. Look for partOf mention in initialMentions
    for (final m in widget.initialMentions) {
      if (m.relationType == RelationType.partOf) {
        parentId = m.entityId;
        break;
      }
    }

    // 2. If not found in mentions, query relations for source
    if (parentId == null) {
      try {
        final rels = await widget.relationRepository.getRelationsForSource(widget.initialSeed.id);
        for (final r in rels) {
          if (r.relationType == RelationType.partOf) {
            parentId = r.targetId;
            break;
          }
        }
      } catch (_) {}
    }

    // 3. Resolve parent LifeEntity
    if (parentId != null) {
      LifeEntity? parent;
      for (final e in widget.availableEntities) {
        if (e.id == parentId) {
          parent = e;
          break;
        }
      }
      if (parent == null) {
        try {
          parent = await widget.entityRepository.getEntityById(parentId);
        } catch (_) {}
      }
      if (mounted && parent != null) {
        setState(() {
          _parentEntity = parent;
        });
      }
    }
  }

  void _startEditing(LifeEntity entity) {
    HapticFeedback.selectionClick();
    setState(() {
      _editingEntityId = entity.id;
      _editController.text = entity.title;
    });
  }

  void _saveEdit(LifeEntity entity) {
    final clean = _editController.text.trim();
    if (clean.isEmpty) return;

    HapticFeedback.lightImpact();
    final updated = entity.copyWith(
      title: clean,
      updatedAt: DateTime.now(),
    );

    setState(() {
      if (entity.id == _rootSeed.id) {
        _rootSeed = updated;
      } else {
        final idx = _childSeeds.indexWhere((s) => s.id == entity.id);
        if (idx != -1) _childSeeds[idx] = updated;
      }
      _editingEntityId = null;
    });
    if (entity.id == _rootSeed.id) widget.onSeedUpdated?.call(updated);
    _writer.updateTitle(entity.id, clean);
  }

  void _setTargetParent(LifeEntity entity) {
    HapticFeedback.selectionClick();
    setState(() {
      if (_targetParentId == entity.id) {
        // Toggle off if already targeted
        _targetParentId = null;
        _targetParentTitle = null;
      } else {
        _targetParentId = entity.id;
        _targetParentTitle = entity.title;
      }
    });
  }

  Future<void> _handleThoughtCapture(String text, List<SeedMention> mentions) async {
    final clean = text.trim();
    if (clean.isEmpty && mentions.isEmpty) return;

    final now = DateTime.now();
    final activeTargetId = _targetParentId ?? _rootSeed.id;
    final newChildId = _uuid.v4();

    // 1. Create child entity object locally
    final newChild = LifeEntity(
      id: newChildId,
      userId: _rootSeed.userId,
      groupId: _rootSeed.groupId,
      title: clean.isNotEmpty ? clean : 'Seme collegato',
      semanticRole: SemanticRole.seed,
      lifecycleState: LifecycleState.active,
      currentMode: OperationMode.exploration,
      createdAt: now,
      updatedAt: now,
    );

    // 2. Create block for evolution stream (linked to the child entity ID)
    final newBlock = EntityBlock(
      id: _uuid.v4(),
      content: clean.isNotEmpty ? clean : 'Seme collegato',
      position: _rootSeed.blocks.length,
      createdAt: now,
      linkedEntityId: newChild.id,
    );

    final updatedRoot = activeTargetId == _rootSeed.id
        ? _rootSeed.copyWith(
            blocks: [..._rootSeed.blocks, newBlock],
            updatedAt: now,
          )
        : _rootSeed;

    // 3. OPTIMISTIC UPDATE: Instantaneous 0ms local update, UI reacts without latency
    setState(() {
      _rootSeed = updatedRoot;
      _childSeeds.add(newChild);
      _parentMap[newChild.id] = activeTargetId;
      _targetParentId = null;
      _targetParentTitle = null;
    });

    HapticFeedback.lightImpact();
    widget.onSeedUpdated?.call(updatedRoot);
    widget.onSeedAdded?.call(newChild);
    widget.onChildSeedAdded?.call(newChild, activeTargetId);

    // 4. Ordered background persistence, without blocking the UI
    _writer.addChild(
      newChild,
      parentId: activeTargetId,
      orderIndex: _childSeeds.length,
      mentions: mentions,
    );
  }

  /// Closes at once. What is still being written completes on its own; if
  /// something cannot be stored the user is told, wherever they are by then.
  void _close() {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (widget.writerFor == null && (_writer.hasPending || _writer.hasFailures)) {
      unawaited(_reportUnsaved(_writer, messenger));
    }
    widget.onDismiss();
  }

  static Future<void> _reportUnsaved(
    SeedFlowWriter writer,
    ScaffoldMessengerState? messenger,
  ) async {
    await writer.drain();
    if (!writer.hasFailures || messenger == null || !messenger.mounted) return;
    final count = writer.failedCount;
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          count == 1
              ? 'Una modifica al flusso non è stata salvata.'
              : '$count modifiche al flusso non sono state salvate.',
        ),
        backgroundColor: AppTheme.error,
        duration: const Duration(seconds: 20),
        action: SnackBarAction(
          label: 'Riprova',
          textColor: Colors.white,
          onPressed: () async {
            await writer.retryFailed();
            await _reportUnsaved(writer, messenger);
          },
        ),
      ),
    );
  }

  void _onWriterChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (_editingEntityId != null) {
          setState(() => _editingEntityId = null);
          return;
        }
        if (_targetParentId != null) {
          setState(() {
            _targetParentId = null;
            _targetParentTitle = null;
          });
          return;
        }
        _close();
      },
      child: Stack(
      children: [
        // 1. Dimmed Background Scrim (80% opacity)
        Positioned.fill(
          child: GestureDetector(
            onTap: _close,
            behavior: HitTestBehavior.opaque,
            child: Container(
              color: widget.composerInset == null ? const Color(0xCC09090B) : null,
            ),
          ),
        ),

        // 2. Foreground Overlay Interface
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 8),

                // Top Navigation Row
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: const Color(0xFF8B5CF6).withOpacity(0.18),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.all_inclusive_rounded, color: AppTheme.primary, size: 14),
                          const SizedBox(width: 6),
                          Text(
                            _rootSeed.isSeed
                                ? 'Flusso del Seme'
                                : 'Flusso · ${LifeOsRoleStyle.roleLabel(_rootSeed.semanticRole)}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                    TextButton.icon(
                      onPressed: _close,
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.white70,
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      ),
                      icon: const Icon(Icons.check_rounded, color: AppTheme.primary, size: 16),
                      label: const Text('Fatto', style: TextStyle(fontWeight: FontWeight.bold)),
                    ),
                  ],
                ),
                const SizedBox(height: 10),

                // Unified Scrollable Flow: Genealogy Ancestors (scroll UP) -> Main Seed -> Evolutionary Children
                Expanded(
                  child: ListView(
                    controller: _scrollController,
                    physics: const BouncingScrollPhysics(),
                    children: [
                      // Upward Genealogy: Parent Entity card + vertical connecting thread
                      if (_parentEntity != null) ...[
                        _buildParentGenealogyCard(_parentEntity!),
                        _buildGenealogyVerticalLine(),
                      ],

                      // Main Seed Card
                      _buildMainSeedCard(),
                      const SizedBox(height: 12),

                      // Section Divider: Flusso Evolutivo
                      _buildFlussoEvolutivoDivider(),
                      const SizedBox(height: 8),

                      // Scrollable List of Thoughts and Sub-thoughts
                      if (_childSeeds.isEmpty)
                        Center(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 36),
                            child: Text(
                              _loadingExisting
                                  ? 'Carico quello che contiene…'
                                  : _rootSeed.isSeed
                                      ? 'Aggiungi pensieri o idee collegate per arricchire questo seme.'
                                      : 'Ancora niente qui dentro. Scrivi sotto il prossimo pensiero.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: Colors.white.withOpacity(0.35),
                                fontSize: 13,
                              ),
                            ),
                          ),
                        )
                      else
                        ..._buildTreeItems(),
                    ],
                  ),
                ),

                // Active Target Indicator (if nested inside a secondary item)
                if (_targetParentId != null)
                  Container(
                    margin: const EdgeInsets.only(bottom: 6),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: const Color(0xFF8B5CF6).withOpacity(0.2),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFF8B5CF6).withOpacity(0.4)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.subdirectory_arrow_right_rounded, color: AppTheme.primary, size: 15),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'Aggiungi dentro: "${_targetParentTitle ?? ''}"',
                            style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        InkWell(
                          onTap: () => setState(() {
                            _targetParentId = null;
                            _targetParentTitle = null;
                          }),
                          child: const Icon(Icons.close_rounded, color: Colors.white54, size: 16),
                        ),
                      ],
                    ),
                  ),

                // Active Input Bar Anchored Directly Above Software Keyboard
                Padding(
                  padding: EdgeInsets.only(bottom: bottomInset > 0 ? bottomInset + 8 : 12)
                      .add(widget.composerInset ?? EdgeInsets.zero),
                  child: DynamicCaptureBar(
                    borderRadius: widget.composerInset == null ? 16 : 24,
                    minHeight: widget.composerInset == null ? 0 : 48,
                    onCaptureWithMentions: _handleThoughtCapture,
                    availableEntities: widget.availableEntities,
                    groupId: _rootSeed.groupId,
                    onOpenEntity: widget.onOpenEntity,
                    mentionStatus: widget.mentionStatus,
                    entityRepository: widget.entityRepository,
                    relationRepository: widget.relationRepository,
                    userId: _rootSeed.userId,
                    hintText: _targetParentId != null
                        ? 'Aggiungi sotto a "${_targetParentTitle ?? ''}"...'
                        : 'Aggiungi un pensiero al flusso evolutivo...',
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
      ),
    );
  }

  /// Builds the parent ancestor card when this seed is a child of another entity
  Widget _buildParentGenealogyCard(LifeEntity parent) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 2),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF131318),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: const Color(0xFF6366F1).withOpacity(0.45),
          width: 1,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF6366F1).withOpacity(0.1),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(
              color: const Color(0xFF6366F1).withOpacity(0.2),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.account_tree_rounded,
              color: Color(0xFF818CF8),
              size: 15,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text(
                      'GENEALOGIA · GENITORE',
                      style: TextStyle(
                        color: Color(0xFF818CF8),
                        fontSize: 9.5,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 0.6,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.08),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        parent.semanticRole.name.toUpperCase(),
                        style: const TextStyle(color: Colors.white70, fontSize: 8.5, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  parent.title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          const Icon(
            Icons.north_rounded,
            color: Color(0xFF818CF8),
            size: 15,
          ),
        ],
      ),
    );
  }

  /// Builds the upward vertical connector thread linking parent and current seed
  Widget _buildGenealogyVerticalLine() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 2,
            height: 10,
            color: const Color(0xFF6366F1).withOpacity(0.55),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: const Color(0xFF6366F1).withOpacity(0.15),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFF6366F1).withOpacity(0.35)),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.arrow_downward_rounded, size: 10, color: Color(0xFF818CF8)),
                SizedBox(width: 4),
                Text(
                  'Filo genealogico',
                  style: TextStyle(color: Color(0xFF818CF8), fontSize: 9.5, fontWeight: FontWeight.bold),
                ),
              ],
            ),
          ),
          Container(
            width: 2,
            height: 10,
            color: const Color(0xFF6366F1).withOpacity(0.55),
          ),
        ],
      ),
    );
  }

  /// Builds section divider for evolutionary flow
  Widget _buildFlussoEvolutivoDivider() {
    return Row(
      children: [
        Expanded(child: Divider(color: Colors.white.withOpacity(0.12), thickness: 1)),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(
            children: [
              const Icon(Icons.hub_outlined, color: Color(0xFF8B5CF6), size: 14),
              const SizedBox(width: 6),
              Text(
                _childSeeds.isEmpty
                    ? 'FLUSSO EVOLUTIVO'
                    : 'FLUSSO EVOLUTIVO (${_childSeeds.length} aggiunti)',
                style: TextStyle(
                  color: Colors.white.withOpacity(0.7),
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 0.8,
                ),
              ),
            ],
          ),
        ),
        Expanded(child: Divider(color: Colors.white.withOpacity(0.12), thickness: 1)),
      ],
    );
  }

  /// Builds the card for the main / current seed
  Widget _buildMainSeedCard() {
    final isEditing = _editingEntityId == _rootSeed.id;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: const Color(0xFF18181B),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: const Color(0xFF8B5CF6).withOpacity(0.4),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.4),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header Row
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                decoration: BoxDecoration(
                  color: const Color(0xFF8B5CF6).withOpacity(0.2),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _rootSeed.isSeed
                          ? 'SEME PRINCIPALE'
                          : LifeOsRoleStyle.roleLabel(_rootSeed.semanticRole).toUpperCase(),
                      style: const TextStyle(
                        color: Color(0xFF8B5CF6),
                        fontSize: 9.5,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 0.6,
                      ),
                    ),
                    if (_parentEntity != null) ...[
                      const SizedBox(width: 5),
                      Text(
                        '· Figlio di @${_parentEntity!.title}',
                        style: TextStyle(
                          color: Colors.white.withOpacity(0.7),
                          fontSize: 9.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const Spacer(),
              if (isEditing) ...[
                TextButton(
                  onPressed: () => setState(() => _editingEntityId = null),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text('Annulla', style: TextStyle(color: Colors.white54, fontSize: 11)),
                ),
                const SizedBox(width: 6),
                ElevatedButton(
                  onPressed: () => _saveEdit(_rootSeed),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF8B5CF6),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text('Salva', style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold)),
                ),
              ] else
                InkWell(
                  onTap: () => _startEditing(_rootSeed),
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: const [
                        Icon(Icons.edit_outlined, color: Color(0xFF8B5CF6), size: 13),
                        SizedBox(width: 4),
                        Text(
                          'Modifica',
                          style: TextStyle(
                            color: Color(0xFF8B5CF6),
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),

          // Main Seed Text
          if (isEditing)
            TextField(
              controller: _editController,
              autofocus: true,
              maxLines: null,
              style: const TextStyle(color: Colors.white, fontSize: 14.5, fontWeight: FontWeight.w600),
              decoration: const InputDecoration(
                isDense: true,
                border: InputBorder.none,
                contentPadding: EdgeInsets.zero,
              ),
            )
          else
            Text(
              _rootSeed.title,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
                height: 1.35,
              ),
            ),
          if (_writer.hasFailed(_rootSeed.id))
            _buildUnsavedNotice('Seme salvato, ma una modifica o un collegamento manca.'),
        ],
      ),
    );
  }

  /// Shown on an item whose latest change is not stored.
  Widget _buildUnsavedNotice(String label) {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        children: [
          const Icon(Icons.cloud_off_rounded, color: AppTheme.error, size: 13),
          const SizedBox(width: 5),
          Expanded(
            child: Text(label, style: const TextStyle(color: AppTheme.error, fontSize: 11)),
          ),
          InkWell(
            onTap: _writer.retryFailed,
            borderRadius: BorderRadius.circular(6),
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Text(
                'Riprova',
                style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Builds a structured hierarchical list of thoughts
  List<Widget> _buildTreeItems() {
    final widgets = <Widget>[];

    // Find direct children of root
    final directChildren = _childSeeds.where((c) => _parentMap[c.id] == _rootSeed.id || !_parentMap.containsKey(c.id)).toList();

    for (final direct in directChildren) {
      widgets.add(_buildThoughtCard(direct, isNested: false));

      // Find any children nested inside this direct child
      final nestedChildren = _childSeeds.where((c) => _parentMap[c.id] == direct.id).toList();
      for (final nested in nestedChildren) {
        widgets.add(_buildThoughtCard(nested, isNested: true, parentTitle: direct.title));
      }
    }

    return widgets;
  }

  Widget _buildThoughtCard(LifeEntity entity, {required bool isNested, String? parentTitle}) {
    final isEditing = _editingEntityId == entity.id;
    final isTargeted = _targetParentId == entity.id;

    return Container(
      margin: EdgeInsets.only(left: isNested ? 24 : 0, bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 9, 12, 10),
      decoration: BoxDecoration(
        color: isTargeted
            ? const Color(0xFF8B5CF6).withOpacity(0.12)
            : const Color(0xFF141418),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isTargeted
              ? const Color(0xFF8B5CF6).withOpacity(0.6)
              : Colors.white.withOpacity(0.08),
          width: isTargeted ? 1.2 : 0.9,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Card Header with Nested indicator and Action buttons
          Row(
            children: [
              if (isNested) ...[
                const Icon(Icons.subdirectory_arrow_right_rounded, color: Color(0xFF8B5CF6), size: 14),
                const SizedBox(width: 4),
                Text(
                  'dentro "$parentTitle"',
                  style: TextStyle(
                    color: Colors.white.withOpacity(0.4),
                    fontSize: 10,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ] else ...[
                Icon(Icons.bubble_chart_outlined, color: Colors.white.withOpacity(0.4), size: 14),
                const SizedBox(width: 4),
                Text(
                  entity.isSeed ? 'Pensiero' : LifeOsRoleStyle.roleLabel(entity.semanticRole),
                  style: TextStyle(
                    color: Colors.white.withOpacity(0.4),
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
              const Spacer(),

              // "Aggiungi dentro" action button
              if (!isEditing)
                InkWell(
                  onTap: () => _setTargetParent(entity),
                  borderRadius: BorderRadius.circular(6),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
                    decoration: BoxDecoration(
                      color: isTargeted ? const Color(0xFF8B5CF6) : Colors.white.withOpacity(0.06),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.subdirectory_arrow_right_rounded,
                          size: 11,
                          color: isTargeted ? Colors.white : const Color(0xFF8B5CF6),
                        ),
                        const SizedBox(width: 3),
                        Text(
                          isTargeted ? 'Selezionato' : 'Aggiungi dentro',
                          style: TextStyle(
                            color: isTargeted ? Colors.white : const Color(0xFF8B5CF6),
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              const SizedBox(width: 6),

              // Edit action button
              if (isEditing) ...[
                TextButton(
                  onPressed: () => setState(() => _editingEntityId = null),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text('Annulla', style: TextStyle(color: Colors.white54, fontSize: 11)),
                ),
                const SizedBox(width: 4),
                ElevatedButton(
                  onPressed: () => _saveEdit(entity),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF8B5CF6),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text('Salva', style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold)),
                ),
              ] else
                InkWell(
                  onTap: () => _startEditing(entity),
                  borderRadius: BorderRadius.circular(6),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                    child: Icon(Icons.edit_outlined, color: Colors.white.withOpacity(0.35), size: 13),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),

          // Thought content
          if (isEditing)
            TextField(
              controller: _editController,
              autofocus: true,
              maxLines: null,
              style: const TextStyle(color: Colors.white, fontSize: 13.5),
              decoration: const InputDecoration(
                isDense: true,
                border: InputBorder.none,
                contentPadding: EdgeInsets.zero,
              ),
            )
          else
            Text(
              entity.title,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 13.5,
                height: 1.35,
              ),
            ),
          if (_writer.hasFailed(entity.id)) _buildUnsavedNotice('Non salvato.'),
        ],
      ),
    );
  }
}
