import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:solducci/features/life_os/domain/capture/capture_preview.dart';
import 'package:solducci/features/life_os/domain/capture/capture_reader.dart';
import 'package:solducci/features/life_os/domain/capture/tag_resolver.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/domain/repositories/repositories.dart';
import 'package:solducci/features/life_os/domain/services/flow_tree.dart';
import 'package:solducci/features/life_os/domain/services/meta_entities.dart';
import 'package:solducci/features/life_os/domain/services/seed_capture_service.dart';
import 'package:solducci/features/life_os/domain/services/seed_flow_writer.dart';
import 'package:solducci/features/life_os/presentation/widgets/dynamic_capture_bar.dart';
import 'package:solducci/features/life_os/presentation/widgets/life_os_role_style.dart';
import 'package:solducci/features/life_os/presentation/widgets/symbol_input.dart';
import 'package:solducci/theme/app_theme.dart';
import 'package:uuid/uuid.dart';

/// Modal overlay that dims the background and presents the main seed fixed at the top
/// while allowing continuous addition of thoughts and sub-thoughts to its evolutionary flow.
///
/// Direct additions are created at the same level under the main seed (partOf).
/// Nested sub-thoughts can be added inside any secondary item via its "Aggiungi dentro" action.
/// A long press picks a thought up, with everything inside it, to move it in the tree.
class ChainedCaptureOverlay extends StatefulWidget {
  final LifeEntity initialSeed;
  final List<SeedMention> initialMentions;

  /// Links of [initialSeed] that could not be stored, offered here for retry.
  final List<SeedMention> failedMentions;
  final List<LifeEntity> availableEntities;

  /// The collections for `<Name`, null while they are not known.
  final List<LifeEntity>? collections;

  /// Stores the `[ ]` lines as tasks. Not used with [writerFor].
  final CapturedTaskStore? taskStore;
  final LifeEntityRepository entityRepository;
  final EntityRelationRepository relationRepository;
  final VoidCallback onDismiss;
  /// Any entity of this flow changed: the main seed or a thought in it.
  final void Function(LifeEntity updatedSeed)? onSeedUpdated;
  final void Function(LifeEntity newSeed)? onSeedAdded;
  final void Function(LifeEntity newSeed, String parentId)? onChildSeedAdded;

  /// A thought of this flow went from one parent to another.
  final void Function(String childId, String fromParentId, String parentId)? onChildSeedMoved;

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
    this.collections,
    this.taskStore,
    required this.entityRepository,
    required this.relationRepository,
    required this.onDismiss,
    this.onSeedUpdated,
    this.onSeedAdded,
    this.onChildSeedAdded,
    this.onChildSeedMoved,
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
    List<LifeEntity>? collections,
    CapturedTaskStore? taskStore,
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
                collections: collections,
                taskStore: taskStore,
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

  /// Further parents given to a thought with a "figlio di" mention.
  final Map<String, List<String>> _mentionedParents = {};

  // Drag state: what is moving, and where it would land (null: nowhere new)
  static const double _indent = 24;

  /// Deeper thoughts stop moving right, or no room would be left for the text.
  static const int _maxIndentedDepth = 5;

  /// Sideways travel that changes the depth by one level.
  static const double _levelStep = 32;
  static const double _autoScrollEdge = 56;
  String? _draggedId;
  Offset? _dragStart;
  Offset? _dragPosition;
  Timer? _autoScroll;
  final ValueNotifier<FlowPlace?> _place = ValueNotifier(null);
  final _listKey = GlobalKey();
  final _rootCardKey = GlobalKey();
  final Map<String, GlobalKey> _rowKeys = {};

  // Genealogy state: ancestor/parent entity if initialSeed was created as a child
  LifeEntity? _parentEntity;

  // Nesting target state (null means adding directly under _rootSeed)
  String? _targetParentId;
  String? _targetParentTitle;

  // Editing state for any item
  String? _editingEntityId;
  SymbolInput? _edit;

  /// What was last added to an entity of the flow without a thought of its own,
  /// by its id: nothing else on the screen would tell.
  final Map<String, String> _additions = {};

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
          taskStore: widget.taskStore,
        )..reportFailedLinks(widget.failedMentions));
    _writer.addListener(_onWriterChanged);
    _writer.onCaptured = _onCaptured;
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
    if (_writer.onCaptured == _onCaptured) _writer.onCaptured = null;
    _autoScroll?.cancel();
    _place.dispose();
    _edit?.dispose();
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
    final before = _edit;
    setState(() {
      _editingEntityId = entity.id;
      _edit = SymbolInput.edit(
        SymbolSource.of(
          widget.entityRepository,
          widget.relationRepository,
          groupId: entity.groupId,
          except: entity.id,
        ),
        CaptureField.title,
        entity.title,
      );
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => before?.dispose());
  }

  Future<void> _saveEdit(LifeEntity entity) async {
    final input = _edit;
    if (input == null || input.text.text.trim().isEmpty) return;
    HapticFeedback.lightImpact();
    if (!input.isUnchanged) {
      final sent = await input.send((submission) async {
        _changeTitle(entity.id, submission);
        return true;
      });
      if (!sent) return;
    }
    if (mounted && _edit == input) setState(() => _editingEntityId = null);
  }

  void _changeTitle(String id, SeedSubmission submission) {
    final entity = _entityOf(id);
    final edit = submission.change!.edit;
    final title = edit.text ?? entity.title;
    final updated = entity.copyWith(title: title, updatedAt: DateTime.now());
    setState(() => _replaceEntity(updated));
    widget.onSeedUpdated?.call(updated);
    if (edit.hasSymbols || submission.mentions.isNotEmpty) {
      _writer.capture(submission.draftInto(entity));
    } else {
      _writer.updateTitle(id, title);
    }
  }

  LifeEntity _entityOf(String id) =>
      id == _rootSeed.id ? _rootSeed : _childSeeds.firstWhere((c) => c.id == id);

  void _replaceEntity(LifeEntity updated) {
    if (updated.id == _rootSeed.id) {
      _rootSeed = updated;
      return;
    }
    final index = _childSeeds.indexWhere((c) => c.id == updated.id);
    if (index != -1) _childSeeds[index] = updated;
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
    SeedDraft draftFor({String? into}) => SeedDraft(
          seedId: newChildId,
          userId: _rootSeed.userId,
          groupId: _rootSeed.groupId,
          title: clean.isNotEmpty ? clean : 'Seme collegato',
          mentions: mentions,
          into: into,
          parentId: into == null ? activeTargetId : null,
          parentMetadata: into == null
              ? {'chain_root_id': _rootSeed.id, 'order_index': _childSeeds.length + 1}
              : const {},
        );
    final plans = draftFor().plans(now: now);
    final first = plans.firstOrNull;
    if (first != null && plans.every((p) => p.isAddition)) {
      // No thought of its own: it is something of the target, or of whom it names
      final chip = SeedMention.ownerAmong(mentions)?.entityTitle;
      final names = chip != null || plans.any((p) => p.reading.owner != null);
      final summary = CapturePreview.describe(
        clean,
        ownerName: chip ?? (names ? null : _titleOf(activeTargetId)),
        now: now,
      );
      setState(() {
        if (summary != null) _additions[activeTargetId] = summary;
        _targetParentId = null;
        _targetParentTitle = null;
      });
      HapticFeedback.lightImpact();
      _writer.capture(draftFor(into: names ? null : activeTargetId));
      return;
    }
    final isPlain = (first == null || (plans.length == 1 && first.isPlain)) &&
        !mentions.any((m) => m.isHomeCollection);

    // 1. Create child entity object locally
    final bare = LifeEntity(
      id: newChildId,
      userId: _rootSeed.userId,
      groupId: _rootSeed.groupId,
      title: clean.isNotEmpty ? clean : 'Seme collegato',
      semanticRole: SemanticRole.seed,
      lifecycleState: LifecycleState.active,
      createdAt: now,
      updatedAt: now,
    );
    final titled = plans.where((p) => !p.isAddition).firstOrNull;
    if (!isPlain && (titled == null || first!.isAddition)) {
      // Shown once stored: its parts are not all thoughts
      setState(() {
        _targetParentId = null;
        _targetParentTitle = null;
      });
      _writer.capture(draftFor());
      return;
    }
    final newChild = isPlain
        ? SeedCaptureService.withTags(bare)
        : titled!.applyTo(bare.copyWith(title: titled.title));

    // 2. Create block for the parent's evolution stream (linked to the child entity ID)
    final parent = _entityOf(activeTargetId);
    final updatedParent = parent.copyWith(
      blocks: [
        ...parent.blocks,
        EntityBlock(
          id: _uuid.v4(),
          content: newChild.title,
          position: parent.blocks.length,
          createdAt: now,
          linkedEntityId: newChild.id,
        ),
      ],
      updatedAt: now,
    );

    // 3. OPTIMISTIC UPDATE: Instantaneous 0ms local update, UI reacts without latency
    setState(() {
      _replaceEntity(updatedParent);
      _childSeeds.add(newChild);
      _parentMap[newChild.id] = activeTargetId;
      _mentionedParents[newChild.id] = [
        for (final m in mentions)
          if (m.relationType == RelationType.partOf) m.entityId,
        ..._idsNamed(first?.reading.owner?.name),
      ];
      _targetParentId = null;
      _targetParentTitle = null;
    });

    HapticFeedback.lightImpact();
    widget.onSeedUpdated?.call(updatedParent);
    widget.onSeedAdded?.call(newChild);
    widget.onChildSeedAdded?.call(newChild, activeTargetId);

    // 4. Ordered background persistence, without blocking the UI
    if (!isPlain) {
      _writer.capture(draftFor());
      return;
    }
    _writer.addChild(
      newChild,
      parentId: activeTargetId,
      orderIndex: _childSeeds.length,
      mentions: mentions,
    );
  }

  /// The entities a typed `@Name` can stand for.
  List<String> _idsNamed(String? name) {
    if (name == null) return const [];
    final key = TagResolver.normalize(name);
    return [
      for (final e in [_rootSeed, ..._childSeeds, ...widget.availableEntities])
        if (TagResolver.normalize(e.title) == key) e.id,
    ];
  }

  /// Something with symbols was stored: what it created or changed is known now.
  void _onCaptured(SeedCaptureResult result) {
    if (!mounted) return;
    final changed = <LifeEntity>[];
    final added = <(LifeEntity, String)>[];
    setState(() {
      for (final entity in result.created) {
        if (_childSeeds.any((c) => c.id == entity.id)) {
          changed.add(entity);
          continue;
        }
        final parent = result.parentOf[entity.id];
        if (parent == null || !_isShown(parent)) continue;
        _childSeeds.add(entity);
        _parentMap[entity.id] = parent;
        added.add((entity, parent));
      }
      changed.addAll([...result.updatedParents, if (result.appendedTo case final e?) e]);
      final latest = {for (final e in changed) if (_isShown(e.id)) e.id: _merged(e)};
      latest.values.forEach(_replaceEntity);
      changed
        ..clear()
        ..addAll(latest.values);
      if (result.unresolvedNames.isNotEmpty) {
        final id = [result.appendedTo?.id, result.seed?.id, _rootSeed.id]
            .nonNulls
            .firstWhere(_isShown);
        _additions[id] = 'Non collegato: ${result.unresolvedNames.join(', ')}. '
            'Il nome non è di una sola entità.';
      }
    });
    for (final (entity, parent) in added) {
      widget.onSeedAdded?.call(entity);
      widget.onChildSeedAdded?.call(entity, parent);
    }
    for (final entity in changed) {
      widget.onSeedUpdated?.call(entity);
    }
  }

  bool _isShown(String id) => id == _rootSeed.id || _childSeeds.any((c) => c.id == id);

  /// [stored] with what was done here meanwhile, which is still to be written:
  /// its title and the thoughts added to it.
  LifeEntity _merged(LifeEntity stored) {
    final shown = _entityOf(stored.id);
    final ids = {for (final b in shown.blocks) b.id};
    final children = {for (final b in shown.blocks) b.linkedEntityId}.nonNulls.toSet();
    return stored.copyWith(
      title: shown.title,
      blocks: [
        ...shown.blocks,
        for (final b in stored.blocks)
          if (!ids.contains(b.id) && !children.contains(b.linkedEntityId)) b,
      ],
    );
  }

  FlowTree get _tree => FlowTree(
        rootId: _rootSeed.id,
        order: [for (final c in _childSeeds) c.id],
        parents: _parentMap,
      );

  String _titleOf(String id) => _entityOf(id).title;

  /// [place] when it changes something and creates no loop, else null.
  FlowPlace? _allowed(FlowTree tree, String dragged, FlowPlace? place) {
    if (place == null || tree.isAt(dragged, place)) return null;
    return tree.wouldLoop(dragged, place.parentId, _mentionedParents) ? null : place;
  }

  void _moveThought(String id, FlowPlace? wanted) {
    final tree = _tree;
    if (!tree.order.contains(id)) return;
    final place = _allowed(tree, id, wanted);
    if (place == null) return;

    final from = tree.parentOf(id);
    final moved = tree.move(id, place);
    final siblings = moved.childrenOf(place.parentId);
    final byId = {for (final c in _childSeeds) c.id: c};

    // The living blocks of both parents, as the writer will store them.
    final oldParent = _entityOf(from);
    final newParent = _entityOf(place.parentId);
    final block = newParent.childBlock(id) ??
        oldParent.childBlock(id) ??
        EntityBlock(
          id: _uuid.v4(),
          content: byId[id]!.title,
          createdAt: DateTime.now(),
          linkedEntityId: id,
        );
    final updated = [
      if (from != place.parentId) oldParent.withoutChildBlock(id),
      newParent.withChildBlockPlaced(block, siblings),
    ];

    setState(() {
      _childSeeds.setAll(0, [for (final childId in moved.order) byId[childId]!]);
      _parentMap[id] = place.parentId;
      // The writer removes that link, also when it came from a mention
      _mentionedParents[id]?.remove(from);
      updated.forEach(_replaceEntity);
    });
    HapticFeedback.lightImpact();
    for (final parent in updated) {
      widget.onSeedUpdated?.call(parent);
    }
    if (from != place.parentId) widget.onChildSeedMoved?.call(id, from, place.parentId);
    _writer.moveChild(id, fromParentId: from, parentId: place.parentId, siblings: siblings);
  }

  void _onDragStarted(String id) {
    setState(() => _draggedId = id);
    _autoScroll = Timer.periodic(const Duration(milliseconds: 16), (_) => _autoScrollTick());
  }

  void _onDragUpdate(DragUpdateDetails details) {
    _dragPosition = details.globalPosition;
    _dragStart ??= details.globalPosition - details.delta;
    _updatePlace();
  }

  void _onDragEnd() {
    _autoScroll?.cancel();
    _autoScroll = null;
    _dragStart = null;
    _dragPosition = null;
    _place.value = null;
    setState(() => _draggedId = null);
  }

  /// Keeps scrolling while the finger rests near the top or bottom edge.
  void _autoScrollTick() {
    final position = _dragPosition;
    final area = _rectOf(_listKey);
    if (position == null || area == null || !_scrollController.hasClients) return;
    final above = area.top + _autoScrollEdge - position.dy;
    final below = position.dy - (area.bottom - _autoScrollEdge);
    final speed = above > 0 ? -above : (below > 0 ? below : 0.0);
    if (speed == 0) return;
    final scroll = _scrollController.position;
    final target = (scroll.pixels + (speed / 6).clamp(-10.0, 10.0))
        .clamp(scroll.minScrollExtent, scroll.maxScrollExtent);
    if (target == scroll.pixels) return;
    _scrollController.jumpTo(target);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _updatePlace();
    });
  }

  Rect? _rectOf(GlobalKey? key) {
    final box = key?.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  void _updatePlace() {
    final id = _draggedId;
    final position = _dragPosition;
    if (id == null || position == null) return;
    final tree = _tree;
    final next = _allowed(tree, id, _placeAt(tree, id, position));
    if (next == _place.value) return;
    if (next != null) HapticFeedback.selectionClick();
    setState(() => _place.value = next);
  }

  /// The middle of a card means inside it, its edges mean before or after it;
  /// moving sideways makes the level deeper or shallower.
  FlowPlace? _placeAt(FlowTree tree, String id, Offset position) {
    final area = _rectOf(_listKey);
    if (area == null || !area.contains(position)) return null;
    final rootCard = _rectOf(_rootCardKey);
    if (rootCard != null && position.dy < rootCard.top) return null;
    if (rootCard != null && position.dy <= rootCard.bottom) return tree.inside(id, _rootSeed.id);

    final levels = ((position.dx - _dragStart!.dx) / _levelStep).truncate();
    final moving = tree.subtreeOf(id);
    final rows = tree.rows;
    for (final (i, row) in rows.indexed) {
      final rect = _rectOf(_rowKeys[row.id]);
      if (rect == null || position.dy > rect.bottom) continue;
      if (moving.contains(row.id)) return tree.shift(id, tree.depthOf(id) + levels);

      final along = (position.dy - rect.top) / rect.height;
      if (along < 0.28) return tree.gap(id, row.id, row.depth + levels);
      if (along <= 0.72) return tree.inside(id, row.id);
      final after = rows.skip(i + 1).where((r) => !moving.contains(r.id)).firstOrNull;
      return tree.gap(id, after?.id, row.depth + levels);
    }
    return tree.gap(id, null, levels);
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
                  // Accepts anywhere: [_place] says where. A drag the system cancels
                  // never gets here, so it moves nothing.
                  child: DragTarget<_DraggedThought>(
                    key: _listKey,
                    onAcceptWithDetails: (details) => _moveThought(details.data.id, _place.value),
                    builder: (context, _, __) => SingleChildScrollView(
                    controller: _scrollController,
                    physics: const BouncingScrollPhysics(),
                    // Not lazy: a card scrolled away while dragged must stay alive.
                    child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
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
                    collections: widget.collections,
                    taskStore: widget.taskStore,
                    parentName: _targetParentTitle ?? _rootSeed.title,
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
      key: _rootCardKey,
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: const Color(0xFF18181B),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: const Color(0xFF8B5CF6).withOpacity(_isDropParent(_rootSeed.id) ? 1 : 0.4),
          width: _isDropParent(_rootSeed.id) ? 2 : 1.2,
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
            SymbolField(
              input: _edit!,
              targetName: _rootSeed.title,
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
          _buildAddition(_rootSeed.id),
          if (_writer.hasFailed(_rootSeed.id) ||
              _writer.hasFailedOutside({_rootSeed.id, for (final c in _childSeeds) c.id}))
            _buildUnsavedNotice('Seme salvato, ma una modifica o un collegamento manca.'),
        ],
      ),
    );
  }

  Widget _buildAddition(String entityId) {
    final text = _additions[entityId];
    if (text == null) return const SizedBox.shrink();
    return Padding(
      key: Key('flow_addition_$entityId'),
      padding: const EdgeInsets.only(top: 6),
      child: Text(text, style: const TextStyle(color: Color(0xFFA78BFA), fontSize: 11.5)),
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

  bool _isDropParent(String id) {
    final place = _place.value;
    return place != null && place.inside && place.parentId == id;
  }

  double _indentOf(int depth) => _indent * (depth < _maxIndentedDepth ? depth : _maxIndentedDepth);

  /// Every thought at any depth, each one ready to be picked up and moved.
  List<Widget> _buildTreeItems() {
    final tree = _tree;
    final byId = {for (final c in _childSeeds) c.id: c};
    final rows = tree.rows;
    final dragged = _draggedId;
    final moving = dragged == null ? const <String>{} : tree.subtreeOf(dragged);
    final place = _place.value;
    final showLine = place != null && !place.inside;

    return [
      if (rows.length > 1)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            'Tieni premuto un pensiero per spostarlo',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white.withOpacity(0.5), fontSize: 11),
          ),
        ),
      for (final (i, row) in rows.indexed)
        Stack(
          key: ValueKey('thought_${row.id}'),
          clipBehavior: Clip.none,
          children: [
            Opacity(
              opacity: moving.contains(row.id) ? 0.35 : 1,
              child: _buildDraggableThought(tree, byId[row.id]!, row.depth),
            ),
            if (showLine && place.lineBeforeId == row.id)
              Positioned(top: -6, left: _indentOf(place.depth), right: 0, child: const _DropLine()),
            if (showLine && place.lineBeforeId == null && i == rows.length - 1)
              Positioned(bottom: 2, left: _indentOf(place.depth), right: 0, child: const _DropLine()),
          ],
        ),
    ];
  }

  Widget _buildDraggableThought(FlowTree tree, LifeEntity entity, int depth) {
    final contained = tree.subtreeOf(entity.id).length - 1;
    return Padding(
      padding: EdgeInsets.only(left: _indentOf(depth), bottom: 8),
      child: LongPressDraggable<_DraggedThought>(
        data: _DraggedThought(entity.id),
        delay: const Duration(milliseconds: 300),
        // One at a time, and never the card whose text is being edited
        maxSimultaneousDrags: _editingEntityId == entity.id ||
                (_draggedId != null && _draggedId != entity.id)
            ? 0
            : 1,
        dragAnchorStrategy: pointerDragAnchorStrategy,
        feedback: _buildDragFeedback(entity, contained),
        onDragStarted: () => _onDragStarted(entity.id),
        onDragUpdate: _onDragUpdate,
        onDragEnd: (_) => _onDragEnd(),
        child: Semantics(
          container: true,
          customSemanticsActions: _moveActions(tree, entity.id, depth),
          child: KeyedSubtree(
            key: _rowKeys.putIfAbsent(entity.id, GlobalKey.new),
            child: _buildThoughtCard(
              entity,
              isNested: depth > 0,
              parentTitle: depth > 0 ? _titleOf(tree.parentOf(entity.id)) : null,
            ),
          ),
        ),
      ),
    );
  }

  /// The same moves without dragging, for screen readers.
  Map<CustomSemanticsAction, VoidCallback> _moveActions(FlowTree tree, String id, int depth) {
    final parent = tree.parentOf(id);
    final siblings = tree.childrenOf(parent);
    final index = siblings.indexOf(id);
    FlowPlace before(String? sibling) =>
        FlowPlace(parentId: parent, beforeId: sibling, depth: depth);
    final moves = {
      if (index > 0) 'Sposta su': before(siblings[index - 1]),
      if (index < siblings.length - 1) 'Sposta giù': before(siblings.elementAtOrNull(index + 2)),
      if (index > 0) 'Sposta dentro il pensiero precedente': tree.inside(id, siblings[index - 1]),
      if (depth > 0) 'Porta fuori di un livello': tree.shift(id, depth - 1),
    };
    return {
      for (final MapEntry(key: label, value: place) in moves.entries)
        if (_allowed(tree, id, place) != null)
          CustomSemanticsAction(label: label): () => _moveThought(id, place),
    };
  }

  /// What follows the finger: the thought, and where it would go.
  Widget _buildDragFeedback(LifeEntity entity, int contained) {
    return Transform.translate(
      offset: const Offset(-28, -76), // above the finger, not under it
      child: Material(
        type: MaterialType.transparency,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 260),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            color: const Color(0xFF27272F),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFF8B5CF6), width: 1.2),
            boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.5), blurRadius: 14)],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                contained == 0 ? entity.title : '${entity.title}  (+$contained)',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 3),
              ValueListenableBuilder<FlowPlace?>(
                valueListenable: _place,
                builder: (context, place, _) => Text(
                  place == null
                      ? 'Resta dov\'è'
                      : place.parentId == _rootSeed.id
                          ? 'Nel seme principale'
                          : 'Dentro "${_titleOf(place.parentId)}"',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: place == null ? Colors.white54 : const Color(0xFFA78BFA),
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildThoughtCard(LifeEntity entity, {required bool isNested, String? parentTitle}) {
    final isEditing = _editingEntityId == entity.id;
    final isTargeted = _targetParentId == entity.id || _isDropParent(entity.id);
    final isAddTarget = _targetParentId == entity.id;

    return Container(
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
                Expanded(
                  child: Text(
                    'dentro "$parentTitle"',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white.withOpacity(0.4),
                      fontSize: 10,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ] else ...[
                Icon(Icons.bubble_chart_outlined, color: Colors.white.withOpacity(0.4), size: 14),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    entity.isSeed ? 'Pensiero' : LifeOsRoleStyle.roleLabel(entity.semanticRole),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white.withOpacity(0.4),
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
              const SizedBox(width: 6),

              // "Aggiungi dentro" action button
              if (!isEditing)
                InkWell(
                  onTap: () => _setTargetParent(entity),
                  borderRadius: BorderRadius.circular(6),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
                    decoration: BoxDecoration(
                      color: isAddTarget ? const Color(0xFF8B5CF6) : Colors.white.withOpacity(0.06),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.subdirectory_arrow_right_rounded,
                          size: 11,
                          color: isAddTarget ? Colors.white : const Color(0xFF8B5CF6),
                        ),
                        const SizedBox(width: 3),
                        Text(
                          isAddTarget ? 'Selezionato' : 'Aggiungi dentro',
                          style: TextStyle(
                            color: isAddTarget ? Colors.white : const Color(0xFF8B5CF6),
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
            SymbolField(
              input: _edit!,
              targetName: entity.title,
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
          _buildAddition(entity.id),
          if (_writer.hasFailed(entity.id)) _buildUnsavedNotice('Non salvato.'),
        ],
      ),
    );
  }
}

class _DraggedThought {
  final String id;
  const _DraggedThought(this.id);
}

/// Shows between two thoughts, at the depth the dragged one would have.
class _DropLine extends StatelessWidget {
  const _DropLine();

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Row(
        children: [
          Container(
            width: 8,
            height: 4,
            decoration: BoxDecoration(
              color: const Color(0xFFA78BFA),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Expanded(child: Container(height: 2, color: const Color(0xFFA78BFA))),
        ],
      ),
    );
  }
}
