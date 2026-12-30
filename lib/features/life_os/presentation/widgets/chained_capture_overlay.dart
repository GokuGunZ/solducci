import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:solducci/features/life_os/domain/capture/capture_preview.dart';
import 'package:solducci/features/life_os/domain/capture/capture_reader.dart';
import 'package:solducci/features/life_os/domain/capture/tag_resolver.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/domain/repositories/repositories.dart';
import 'package:solducci/features/life_os/domain/services/flow_tree.dart';
import 'package:solducci/features/life_os/domain/services/meta_entities.dart';
import 'package:solducci/features/life_os/domain/services/seed_capture_service.dart';
import 'package:solducci/features/life_os/domain/services/seed_flow_writer.dart';
import 'package:solducci/features/life_os/external_capture/captured_route.dart';
import 'package:solducci/features/life_os/presentation/widgets/dynamic_capture_bar.dart';
import 'package:solducci/features/life_os/presentation/widgets/entity_contents.dart';
import 'package:solducci/features/life_os/presentation/widgets/flow_drag.dart';
import 'package:solducci/features/life_os/presentation/widgets/life_os_role_style.dart';
import 'package:solducci/features/life_os/presentation/widgets/life_os_symbol.dart';
import 'package:solducci/features/life_os/presentation/widgets/meta_entity_access_row.dart';
import 'package:solducci/features/life_os/presentation/widgets/meta_item.dart';
import 'package:solducci/features/life_os/presentation/widgets/open_captured_button.dart';
import 'package:solducci/features/life_os/presentation/widgets/symbol_input.dart';
import 'package:solducci/theme/app_theme.dart';
import 'package:uuid/uuid.dart';

/// Opens [entity] or, given one, its [item].
typedef OpenEntityCallback = void Function(LifeEntity entity, {MetaEntityItem? item});

/// Modal overlay that dims the background and presents the main seed fixed at the top
/// while allowing continuous addition of thoughts and sub-thoughts to its evolutionary flow.
///
/// Direct additions are created at the same level under the main seed (partOf).
/// Nested sub-thoughts can be added inside any secondary item via its "Aggiungi dentro" action.
/// A long press picks a thought up, with everything inside it, to move it in the tree.
class ChainedCaptureOverlay extends StatefulWidget {
  final LifeEntity initialSeed;
  final List<SeedMention> initialMentions;

  /// What storing [initialSeed] gave: its tasks and children, and the links
  /// that could not be stored, offered here for retry.
  final SeedCaptureResult? captured;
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

  /// Leaves the capture to show an entity. By default its page opens over this
  /// one, which closes unless something in it is not stored yet.
  final OpenEntityCallback? onOpenEntity;

  /// Keeps what is in the composer, told at every change of it so that no way
  /// out can lose it; empty once sent. False when it cannot: then the flow is
  /// not left before the user sends or deletes it.
  final bool Function(CaptureDraft unsent)? keepUnsent;

  /// The page opened from here was left: what it shows may have changed.
  final VoidCallback? onReturned;

  /// Provides the writer when somebody else owns it: whoever does also reports
  /// the failed links to it and tells the user about writes missing after closing.
  final SeedFlowWriter Function(LifeEntity root)? writerFor;
  final String? mentionStatus;

  /// Room left at the sides of the composer for the floating icon, which also
  /// brings its own dimmed background.
  final EdgeInsets? composerInset;

  /// [initialSeed] was not just written but opened again: its existing children
  /// are shown, and new ones go under it like in a freshly written seed.
  final bool continuing;

  static const unkeptMessage =
      'Prima invia o cancella il testo che hai scritto: nella barra ce n\'è già un altro.';

  const ChainedCaptureOverlay({
    super.key,
    required this.initialSeed,
    this.initialMentions = const [],
    this.captured,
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
    this.keepUnsent,
    this.onReturned,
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
    SeedCaptureResult? captured,
    List<SeedMention> initialMentions = const [],
    List<LifeEntity> availableEntities = const [],
    List<LifeEntity>? collections,
    CapturedTaskStore? taskStore,
    required LifeEntityRepository entityRepository,
    required EntityRelationRepository relationRepository,
    bool Function(CaptureDraft unsent)? keepUnsent,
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
                captured: captured,
                initialMentions: initialMentions,
                availableEntities: availableEntities,
                collections: collections,
                taskStore: taskStore,
                entityRepository: entityRepository,
                relationRepository: relationRepository,
                keepUnsent: keepUnsent,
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

class _ChainedCaptureOverlayState extends State<ChainedCaptureOverlay>
    with FlowDrag<ChainedCaptureOverlay> {
  final _uuid = const Uuid();
  late LifeEntity _rootSeed;
  final List<LifeEntity> _childSeeds = [];
  final Map<String, String> _parentMap = {}; // childId -> parentId

  /// Further parents given to a thought with a "figlio di" mention.
  final Map<String, List<String>> _mentionedParents = {};

  static const double _indent = 24;

  /// Deeper thoughts stop moving right, or no room would be left for the text.
  static const int _maxIndentedDepth = 5;

  final _rootCardKey = GlobalKey();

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

  /// The tasks of the entities shown, and the collection each lives in.
  final Map<String, List<EntityTaskItem>> _tasks = {};
  final Map<String, LifeEntity> _collectionOf = {};

  /// The blocks and tasks added from here to an entity shown, by its id. Not
  /// what an entity created here was created with.
  final Map<String, Set<String>> _added = {};

  /// The entities that were there before this flow; as they were, for those
  /// something was added to, and which of them changed collection.
  final Set<String> _wereThere = {};
  final Map<String, LifeEntity> _before = {};
  final Set<String> _movedHome = {};

  /// What is in the composer and was not sent.
  CaptureDraft _unsent = const CaptureDraft();
  bool _isKept = true;
  bool _closing = false;

  bool _opening = false;

  /// Why nothing was opened, with what was asked for.
  ({String reason, LifeEntity entity, MetaEntityItem? item})? _notOpened;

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
        )..reportFailedLinks(widget.captured?.failedMentions ?? const []));
    _writer.addListener(_onWriterChanged);
    _writer.onCaptured = _onCaptured;
    _loadGenealogy();
    final captured = widget.captured;
    if (widget.continuing || captured?.appendedTo != null) _wereThere.add(_rootSeed.id);
    if (captured != null) _showCaptured(captured);
    if (widget.continuing) {
      _writer.adopt([widget.initialSeed]);
      _loadExisting();
    } else if (captured?.appendedTo != null) {
      _loadDetails([_rootSeed.id]);
    }
  }

  /// What was written together with the first seed.
  void _showCaptured(SeedCaptureResult captured) {
    _keepDetails(captured);
    for (final entity in captured.created) {
      final parent = captured.parentOf[entity.id];
      if (parent == null || _isShown(entity.id) || !_isShown(parent)) continue;
      _childSeeds.add(entity);
      _parentMap[entity.id] = parent;
    }
    // Their parents list them only as stored
    if (_childSeeds.isNotEmpty) _writer.adopt([_rootSeed, ..._childSeeds]);
  }

  void _keepDetails(SeedCaptureResult result) {
    for (final MapEntry(key: id, value: tasks) in result.tasks.entries) {
      _tasks[id] = _withTasks(_tasks[id] ?? const [], tasks);
    }
    if (result.appendedTo?.id case final id?) {
      (_added[id] ??= {})
        ..addAll(result.addedBlockIds)
        ..addAll([for (final t in result.tasks[id] ?? const <EntityTaskItem>[]) t.id]);
      if (result.before case final before?) _before.putIfAbsent(id, () => before);
      final home = result.collectionOf[id];
      if (home != null && home.id != _collectionOf[id]?.id) _movedHome.add(id);
    }
    _collectionOf.addAll(result.collectionOf);
  }

  static List<EntityTaskItem> _withTasks(List<EntityTaskItem> known, List<EntityTaskItem> more) {
    final ids = {for (final t in more) t.id};
    return [for (final t in known) if (!ids.contains(t.id)) t, ...more];
  }

  /// Tasks and collection of entities that were there before. Without them the
  /// rest is shown all the same. With [again], what was known may be gone.
  Future<void> _loadDetails(List<String> ids, {bool again = false}) async {
    final store = widget.taskStore;
    if (store is EntityTaskReader) {
      try {
        final tasks = await (store as EntityTaskReader).tasksForAll(ids);
        if (!mounted) return;
        setState(() {
          for (final id in ids) {
            final known = again ? null : _tasks[id];
            _tasks[id] = _withTasks(known ?? const [], tasks[id] ?? const []);
          }
        });
      } catch (_) {}
    }
    try {
      final known = {
        for (final e in [...widget.availableEntities, ...?widget.collections]) e.id: e,
      };
      final homes = <String, LifeEntity>{};
      for (final r in await widget.relationRepository.getRelationsForSources(ids)) {
        if (r.relationType != RelationType.memberOf || r.metadata['home'] != true) continue;
        final home = known[r.targetId] ?? await widget.entityRepository.getEntityById(r.targetId);
        if (home != null) homes[r.sourceId] = home;
      }
      if (!mounted) return;
      setState(() {
        if (again) ids.forEach(_collectionOf.remove);
        _collectionOf.addAll(homes);
      });
    } catch (_) {}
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
        if (!added.contains(child.id)) _wereThere.add(child.id);
      }
    });
    await _loadDetails([root.id, for (final child in children) child.id]);
  }

  // --- Opening ---------------------------------------------------------------

  /// Opens [entity], or one of its items, once what was written here is stored.
  /// Nothing written is lost: a title being changed is saved, a text not sent
  /// yet is kept.
  Future<void> _open(LifeEntity entity, {MetaEntityItem? item, bool anyway = false}) async {
    if (_opening) return;
    if (_editingEntityId case final editing?) {
      final hasText = _edit!.text.text.trim().isNotEmpty;
      if (hasText) await _saveEdit(_entityOf(editing));
      if (!mounted) return;
      // Something is still to be chosen in it
      if (hasText && _editingEntityId != null) return;
      setState(() => _editingEntityId = null);
    }
    if (!anyway && _writer.hasPending) {
      setState(() => _opening = true);
      await _writer.drain().timeout(const Duration(seconds: 5), onTimeout: () {});
      if (!mounted) return;
      setState(() => _opening = false);
    }
    final isStored = !_writer.hasPending && !_writer.hasFailures;
    if (!anyway && !isStored) {
      return _stay('Non è ancora tutto salvato: nella pagina mancherebbe qualcosa.', entity, item);
    }
    if (_notOpened != null) setState(() => _notOpened = null);

    final isUnsent = !_unsent.isEmpty;
    final open = widget.onOpenEntity;
    if (open != null) {
      if (isUnsent && (widget.keepUnsent == null || !_isKept)) {
        return _stay(ChainedCaptureOverlay.unkeptMessage, entity, item);
      }
      open(entity, item: item);
      return;
    }

    final router = GoRouter.of(context);
    final returned = widget.onReturned;
    final stays = isUnsent || !isStored;
    FocusManager.instance.primaryFocus?.unfocus();
    if (!stays) widget.onDismiss();
    await router.push(entityRoute(entity.id, item), extra: entity);
    returned?.call();
    if (mounted) await _reload();
  }

  void _stay(String reason, LifeEntity entity, MetaEntityItem? item) {
    setState(() => _notOpened = (reason: reason, entity: entity, item: item));
    if (_scrollController.hasClients) _scrollController.jumpTo(0); // where it is said
  }

  void _keepUnsent() {
    final keep = widget.keepUnsent;
    if (keep != null) _isKept = keep(_unsentForLater());
  }

  /// The text of the composer, still to go where sending it here would have
  /// put it. [targetIsGone]: with nowhere to go.
  CaptureDraft _unsentForLater({bool targetIsGone = false}) {
    if (_unsent.isEmpty) return const CaptureDraft();
    final groupId = _rootSeed.groupId;
    final others = _unsent.mentions;
    if (targetIsGone) {
      return CaptureDraft(
        text: _unsent.text,
        groupId: groupId,
        mentions: [for (final m in others) if (m.entityId != _rootSeed.id) m],
      );
    }
    final target = _entityOf(_targetParentId ?? _rootSeed.id);
    final plans = SeedDraft(seedId: '', title: _unsent.text).plans(now: DateTime.now());
    final typedOwner = plans.map((p) => p.reading.owner?.name).nonNulls.firstOrNull;
    final names = typedOwner != null || SeedMention.ownerAmong(others) != null;
    // Something said of whom it names is theirs, not of what is open
    if (names && plans.isNotEmpty && plans.every((p) => p.isAddition)) {
      return CaptureDraft(text: _unsent.text, groupId: groupId, mentions: others);
    }
    SeedMention under(LifeEntity entity, {bool leading = false}) => SeedMention(
          entityId: entity.id,
          entityTitle: entity.title,
          role: entity.semanticRole,
          relationType: RelationType.partOf,
          isLeadingTag: leading,
        );
    // A chip takes the place of a typed owner, which becomes one too
    final owners = _named(typedOwner);
    final chips = [
      under(target, leading: true),
      if (owners.length == 1 && owners.single.id != target.id) under(owners.single),
    ];
    return CaptureDraft(
      text: _unsent.text,
      groupId: groupId,
      mentions: [
        ...chips,
        for (final m in others)
          if (!chips.any((c) => c.entityId == m.entityId)) m,
      ],
    );
  }

  /// Back from a page where anything of this may have been changed.
  Future<void> _reload() async {
    final shown = [_rootSeed, ..._childSeeds];
    _writer.adopt(shown);
    final List<LifeEntity?> found;
    try {
      found = await Future.wait([
        for (final e in shown) widget.entityRepository.getEntityById(e.id),
      ]);
    } catch (_) {
      return; // as it was
    }
    if (!mounted) return;
    if (found.first == null) {
      // Deleted there
      widget.keepUnsent?.call(_unsentForLater(targetIsGone: true));
      return widget.onDismiss();
    }
    setState(() {
      for (final (i, entity) in found.indexed) {
        final id = shown[i].id;
        final isMissing = _writer.hasFailed(id);
        if (entity != null) {
          _replaceEntity(isMissing ? _merged(entity) : entity);
        } else if (!isMissing) {
          final gone = flowTree.subtreeOf(id);
          _childSeeds.removeWhere((c) => gone.contains(c.id));
          gone.forEach(_parentMap.remove);
        }
      }
    });
    await _loadDetails([for (final e in found.nonNulls) e.id], again: true);
  }

  @override
  void dispose() {
    // Not disposed: it may still be writing. It is collected once idle.
    _writer.removeListener(_onWriterChanged);
    if (_writer.onCaptured == _onCaptured) _writer.onCaptured = null;
    _edit?.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadGenealogy() async {
    String? parentId;

    // 1. Look for partOf mention in initialMentions
    for (final m in widget.initialMentions) {
      // Chosen to be added to, the parent is the entity itself
      if (m.relationType == RelationType.partOf && m.entityId != _rootSeed.id) {
        parentId = m.entityId;
        break;
      }
    }

    // 2. If not found in mentions, query relations for source
    if (parentId == null) {
      try {
        final rels = await widget.relationRepository.getRelationsForSource(widget.initialSeed.id);
        for (final r in rels) {
          if (r.relationType == RelationType.partOf && r.targetId != _rootSeed.id) {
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
    _keepUnsent();
  }

  Future<void> _handleThoughtCapture(String text, List<SeedMention> mentions) async {
    final clean = text.trim();
    if (clean.isEmpty && mentions.isEmpty) return;
    if (_notOpened != null) setState(() => _notOpened = null);
    final isHomeOnly = clean.isEmpty && mentions.every((m) => m.isHomeCollection);

    final now = DateTime.now();
    final activeTargetId = _targetParentId ?? _rootSeed.id;
    final newChildId = _uuid.v4();
    SeedDraft draftFor({String? into}) => SeedDraft(
          seedId: newChildId,
          userId: _rootSeed.userId,
          groupId: _rootSeed.groupId,
          title: clean.isNotEmpty ? clean : (isHomeOnly ? '' : 'Seme collegato'),
          mentions: mentions,
          into: into,
          parentId: into == null ? activeTargetId : null,
          parentMetadata: into == null
              ? {'chain_root_id': _rootSeed.id, 'order_index': _childSeeds.length + 1}
              : const {},
        );
    final plans = draftFor().plans(now: now);
    final first = plans.firstOrNull;
    if (isHomeOnly || (first != null && plans.every((p) => p.isAddition))) {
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
    _bringIntoView(newChild.id);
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
  List<String> _idsNamed(String? name) => [for (final e in _named(name)) e.id];

  List<LifeEntity> _named(String? name) {
    if (name == null) return const [];
    final key = TagResolver.normalize(name);
    return {
      for (final e in [...widget.availableEntities, ..._childSeeds, _rootSeed])
        if (TagResolver.normalize(e.title) == key) e.id: e,
    }.values.toList();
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
      _keepDetails(result);
      if (result.appendedTo?.id case final id?) {
        // Now shown there, item by item
        if (_isShown(id)) _additions.remove(id);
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
    _bringIntoView([result.appendedTo?.id, result.seed?.id].nonNulls.where(_isShown).firstOrNull);
  }

  /// The end of the card of [id], where what was just added is.
  void _bringIntoView(String? id) {
    if (id == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final card = (id == _rootSeed.id ? _rootCardKey : flowRowKeys[id])?.currentContext;
      if (!mounted || card == null) return;
      Scrollable.ensureVisible(
        card,
        duration: const Duration(milliseconds: 250),
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
    });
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

  @override
  ScrollController get flowScroll => _scrollController;

  @override
  FlowTree get flowTree => FlowTree(
        rootId: _rootSeed.id,
        order: [for (final c in _childSeeds) c.id],
        parents: _parentMap,
      );

  String _titleOf(String id) => _entityOf(id).title;

  /// Not where it is already, nor where it would create a loop.
  @override
  FlowPlace? allowedPlace(FlowTree tree, String dragged, FlowPlace? place) {
    final allowed = super.allowedPlace(tree, dragged, place);
    if (allowed == null) return null;
    return tree.wouldLoop(dragged, allowed.parentId, _mentionedParents) ? null : allowed;
  }

  void _moveThought(String id, FlowPlace? wanted) {
    final tree = flowTree;
    if (!tree.order.contains(id)) return;
    final place = allowedPlace(tree, id, wanted);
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

  @override
  ({FlowPlace? place})? placeAboveRows(FlowTree tree, String dragged, Offset position) {
    final rootCard = rectOf(_rootCardKey);
    if (rootCard == null || position.dy > rootCard.bottom) return null;
    return (
      place: position.dy < rootCard.top ? null : tree.inside(dragged, _rootSeed.id),
    );
  }

  /// Closes at once. What is still being written completes on its own; if
  /// something cannot be stored the user is told, wherever they are by then.
  /// Nothing written is lost: a title being changed is saved, a text not sent
  /// yet is kept, or the flow stays.
  Future<void> _close() async {
    if (_closing) return;
    if (_editingEntityId case final editing?) {
      _closing = true;
      if (_edit!.text.text.trim().isNotEmpty) await _saveEdit(_entityOf(editing));
      _closing = false;
      if (!mounted) return;
      // Something is still to be chosen in it
      if (_edit!.needsUser) return;
    }
    if (!_unsent.isEmpty && !_isKept) {
      return _stay(ChainedCaptureOverlay.unkeptMessage, _rootSeed, null);
    }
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
          _keepUnsent();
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
                  children: [
                    Expanded(
                      child: Align(
                      alignment: Alignment.centerLeft,
                      child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: const Color(0xFF8B5CF6).withOpacity(0.18),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.all_inclusive_rounded, color: AppTheme.primary, size: 14),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              _rootSeed.isSeed
                                  ? 'Flusso del Seme'
                                  : 'Flusso · ${LifeOsRoleStyle.roleLabel(_rootSeed.semanticRole)}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    ),
                    ),
                    OpenCapturedButton(
                      key: const Key('flow_open'),
                      isBusy: _opening,
                      onPressed: () => _open(_rootSeed),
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

                // Unified Scrollable Flow: where the seed is -> Main Seed -> Evolutionary Children
                Expanded(
                  // Accepts anywhere: [dropPlace] says where. A drag the system cancels
                  // never gets here, so it moves nothing.
                  child: DragTarget<DraggedFlowRow>(
                    key: flowAreaKey,
                    onAcceptWithDetails: (details) => _moveThought(details.data.id, dropPlace.value),
                    builder: (context, _, __) => SingleChildScrollView(
                    controller: _scrollController,
                    physics: const BouncingScrollPhysics(),
                    // Not lazy: a card scrolled away while dragged must stay alive.
                    child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_notOpened case final wanted?) _buildNotOpened(wanted),

                      // Where a new seed is. One that was there says it in its own card
                      if (_parentEntity case final parent? when !_wereThere.contains(_rootSeed.id))
                        _buildContext(parent),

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
                                  : _wereThere.contains(_rootSeed.id)
                                      ? 'Scrivi sotto per aggiungere altro a "${_rootSeed.title}".'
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
                    onDraftChanged: (draft) {
                      _unsent = draft;
                      _keepUnsent();
                    },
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

  /// Why "Apri" stayed here, and how to go on.
  Widget _buildNotOpened(({String reason, LifeEntity entity, MetaEntityItem? item}) wanted) {
    final isMissing = _writer.hasPending || _writer.hasFailures;
    final style = TextButton.styleFrom(
      foregroundColor: Colors.white,
      padding: const EdgeInsets.symmetric(horizontal: 8),
    );
    return Container(
      key: const Key('flow_not_opened'),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 2),
      decoration: BoxDecoration(
        color: const Color(0xFF27272A),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            liveRegion: true,
            child: Text(wanted.reason, style: const TextStyle(color: Colors.white, fontSize: 12.5)),
          ),
          Wrap(
            alignment: WrapAlignment.end,
            children: [
              TextButton(
                style: style,
                onPressed: () => setState(() => _notOpened = null),
                child: const Text('Resta qui', style: TextStyle(fontSize: 12.5)),
              ),
              if (isMissing) ...[
                TextButton(
                  style: style,
                  onPressed: () => _open(wanted.entity, item: wanted.item, anyway: true),
                  child: const Text('Apri lo stesso', style: TextStyle(fontSize: 12.5)),
                ),
                TextButton(
                  style: style,
                  onPressed: () {
                    unawaited(_writer.retryFailed());
                    _open(wanted.entity, item: wanted.item);
                  },
                  child: const Text(
                    'Riprova',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildContents(LifeEntity entity, {required int maxItems}) => EntityContents(
        entity: entity,
        tasks: _tasks[entity.id] ?? const [],
        collection: _collectionOf[entity.id],
        added: _added[entity.id] ?? const {},
        before: _before[entity.id],
        isNewCollection: _movedHome.contains(entity.id),
        wasThere: _wereThere.contains(entity.id),
        shownChildren: {for (final c in _childSeeds) c.id},
        maxItems: maxItems,
        onOpen: (item) => _open(entity, item: item),
      );

  /// What [entity] is, in the look its nature has everywhere.
  Widget _buildNature(LifeEntity entity) => SymbolChip(
        symbol: LifeOsSymbol.nature,
        glyph: '',
        leading: Icon(
          LifeOsRoleStyle.roleIcon(entity.semanticRole),
          size: 12,
          color: LifeOsRoleStyle.roleColor(entity.semanticRole),
        ),
        text: LifeOsRoleStyle.roleLabel(entity.semanticRole),
      );

  /// What the seed was put in, once and above it: less than the seed itself.
  Widget _buildContext(LifeEntity parent) {
    return Column(
      key: const Key('flow_context'),
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(
            color: const Color(0xFF131318),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.white.withOpacity(0.12)),
          ),
          child: Row(
            children: [
              const Text('Dentro', style: TextStyle(color: Colors.white60, fontSize: 11.5)),
              const SizedBox(width: 8),
              Flexible(child: _buildNature(parent)),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: Text(
                  parent.title,
                  style: const TextStyle(color: Colors.white70, fontSize: 13),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
        Icon(Icons.arrow_drop_down_rounded, size: 18, color: Colors.white.withOpacity(0.4)),
      ],
    );
  }

  /// Builds section divider for evolutionary flow
  Widget _buildFlussoEvolutivoDivider() {
    final added = _childSeeds.where((c) => !_wereThere.contains(c.id)).length;
    return Row(
      children: [
        Expanded(child: Divider(color: Colors.white.withOpacity(0.12), thickness: 1)),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(
            children: [
              const Icon(Icons.hub_outlined, color: Color(0xFF8B5CF6), size: 14),
              const SizedBox(width: 6),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width - 110),
                child: Text(
                  added == 0
                      ? 'FLUSSO EVOLUTIVO'
                      : 'FLUSSO EVOLUTIVO ($added ${added == 1 ? 'aggiunto' : 'aggiunti'})',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white.withOpacity(0.7),
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.8,
                  ),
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
              Expanded(
                child: Row(
                  children: [
                    if (_rootSeed.isSeed && !_wereThere.contains(_rootSeed.id))
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                        decoration: BoxDecoration(
                          color: const Color(0xFF8B5CF6).withOpacity(0.2),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          // Written without a name, it is only that
                          switch (_onlyItem(_rootSeed)) {
                            final kind? => MetaEntityStyle.symbol(kind).label.toUpperCase(),
                            null => 'SEME PRINCIPALE',
                          },
                          style: const TextStyle(
                            color: Color(0xFF8B5CF6),
                            fontSize: 9.5,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 0.6,
                          ),
                        ),
                      )
                    else
                      Flexible(child: _buildNature(_rootSeed)),
                  ],
                ),
              ),
              const SizedBox(width: 6),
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
          else if (_onlyItem(_rootSeed) == null)
            Text(
              _rootSeed.title,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
                height: 1.35,
              ),
            ),
          if (_parentEntity case final parent? when _wereThere.contains(_rootSeed.id))
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(
                'Dentro ${parent.title}',
                key: const Key('flow_inside'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: Colors.white.withOpacity(0.6), fontSize: 11.5),
              ),
            ),
          _buildContents(_rootSeed, maxItems: 8),
          _buildAddition(_rootSeed.id),
          if (_writer.hasFailed(_rootSeed.id) ||
              _writer.hasFailedOutside({_rootSeed.id, for (final c in _childSeeds) c.id}))
            _buildUnsavedNotice('Seme salvato, ma una modifica o un collegamento manca.'),
        ],
      ),
    );
  }

  /// Written as a question or a task, without a name: the name it was given is
  /// that text, which is shown once, as what it is.
  MetaEntityKind? _onlyItem(LifeEntity entity) {
    if (_wereThere.contains(entity.id)) return null;
    for (final b in entity.blocks) {
      if (b.content == entity.title && b.kind != BlockKind.text) return metaKindOf(b);
    }
    final isTask = _tasks[entity.id]?.any((t) => t.title == entity.title) ?? false;
    return isTask ? MetaEntityKind.tasks : null;
  }

  /// On a thought just added, among others that were there.
  Widget _buildNewMark() => Container(
        margin: const EdgeInsets.only(left: 6),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
        decoration: BoxDecoration(
          color: const Color(0xFFA78BFA).withOpacity(0.15),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: const Color(0xFFA78BFA).withOpacity(0.7)),
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.add_circle_rounded, size: 10, color: Color(0xFFA78BFA)),
            SizedBox(width: 3),
            Text(
              'Nuovo',
              style: TextStyle(color: Color(0xFFA78BFA), fontSize: 10, fontWeight: FontWeight.bold),
            ),
          ],
        ),
      );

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
    final place = dropPlace.value;
    return place != null && place.inside && place.parentId == id;
  }

  double _indentOf(int depth) => _indent * (depth < _maxIndentedDepth ? depth : _maxIndentedDepth);

  /// Every thought at any depth, each one ready to be picked up and moved.
  List<Widget> _buildTreeItems() {
    final tree = flowTree;
    final byId = {for (final c in _childSeeds) c.id: c};
    final rows = tree.rows;
    final dragged = draggedId;
    final moving = dragged == null ? const <String>{} : tree.subtreeOf(dragged);
    final place = dropPlace.value;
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
              Positioned(top: -6, left: _indentOf(place.depth), right: 0, child: const FlowDropLine(color: Color(0xFFA78BFA))),
            if (showLine && place.lineBeforeId == null && i == rows.length - 1)
              Positioned(bottom: 2, left: _indentOf(place.depth), right: 0, child: const FlowDropLine(color: Color(0xFFA78BFA))),
          ],
        ),
    ];
  }

  Widget _buildDraggableThought(FlowTree tree, LifeEntity entity, int depth) {
    final contained = tree.subtreeOf(entity.id).length - 1;
    return Padding(
      padding: EdgeInsets.only(left: _indentOf(depth), bottom: 8),
      child: LongPressDraggable<DraggedFlowRow>(
        data: DraggedFlowRow(entity.id),
        delay: const Duration(milliseconds: 300),
        // One at a time, and never the card whose text is being edited
        maxSimultaneousDrags: _editingEntityId == entity.id ||
                (draggedId != null && draggedId != entity.id)
            ? 0
            : 1,
        dragAnchorStrategy: pointerDragAnchorStrategy,
        feedback: FlowDragFeedback(
          title: contained == 0 ? entity.title : '${entity.title}  (+$contained)',
          color: const Color(0xFF8B5CF6),
          place: dropPlace,
          describe: (place) => place.parentId == _rootSeed.id
              ? 'Nel seme principale'
              : 'Dentro "${_titleOf(place.parentId)}"',
        ),
        onDragStarted: () => flowDragStarted(entity.id),
        onDragUpdate: flowDragUpdate,
        onDragEnd: (_) => flowDragEnd(),
        child: Semantics(
          container: true,
          customSemanticsActions: flowMoveActions(
            entity.id,
            (place) => _moveThought(entity.id, place),
            insidePrevious: 'Sposta dentro il pensiero precedente',
          ),
          child: KeyedSubtree(
            key: flowRowKeys.putIfAbsent(entity.id, GlobalKey.new),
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

  Widget _buildThoughtCard(LifeEntity entity, {required bool isNested, String? parentTitle}) {
    final isEditing = _editingEntityId == entity.id;
    final isTargeted = _targetParentId == entity.id || _isDropParent(entity.id);
    final isAddTarget = _targetParentId == entity.id;
    final isNew = _wereThere.isNotEmpty && !_wereThere.contains(entity.id);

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
              if (!entity.isSeed && !isNested)
                Expanded(
                  child: Row(children: [
                    Flexible(child: _buildNature(entity)),
                    if (isNew) _buildNewMark(),
                  ]),
                )
              else if (isNested) ...[
                if (!entity.isSeed) ...[
                  Flexible(child: _buildNature(entity)),
                  const SizedBox(width: 6),
                ],
                const Icon(Icons.subdirectory_arrow_right_rounded, color: Color(0xFF8B5CF6), size: 14),
                const SizedBox(width: 4),
                Expanded(
                  child: Row(children: [
                    Flexible(
                      child: Text(
                        'dentro "$parentTitle"',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white.withOpacity(0.6),
                          fontSize: 10,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    if (isNew) _buildNewMark(),
                  ]),
                ),
              ] else ...[
                Icon(Icons.bubble_chart_outlined, color: Colors.white.withOpacity(0.4), size: 14),
                const SizedBox(width: 4),
                Expanded(
                  child: Row(children: [
                    Flexible(
                      child: Text(
                        'Pensiero',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white.withOpacity(0.4),
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    if (isNew) _buildNewMark(),
                  ]),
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
          _buildContents(entity, maxItems: 5),
          _buildAddition(entity.id),
          if (_writer.hasFailed(entity.id)) _buildUnsavedNotice('Non salvato.'),
        ],
      ),
    );
  }
}
