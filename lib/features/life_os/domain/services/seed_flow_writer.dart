import 'package:flutter/foundation.dart';
import 'package:solducci/core/logging/app_logger.dart';
import 'package:solducci/features/life_os/data/mappers/life_entity_mapper.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/domain/repositories/repositories.dart';
import 'package:solducci/features/life_os/domain/services/flow_tree.dart';
import 'package:solducci/features/life_os/domain/services/meta_entities.dart';
import 'package:solducci/features/life_os/domain/services/project_hierarchy_service.dart';
import 'package:solducci/features/life_os/domain/services/seed_capture_service.dart';
import 'package:uuid/uuid.dart';

/// Stores what the user does in the "Flusso del Seme", one write at a time and
/// in the order it was done.
///
/// The UI updates immediately; this class tells it what could not be stored and
/// lets it retry. It outlives the overlay: writes in progress when the user
/// closes it still complete.
///
/// It keeps its own view of each entity as *stored*, separate from the
/// optimistic one on screen, so an entity never lists a child that failed to save.
///
/// With [onPersist] it also survives the process: the unfinished writes are handed
/// over as JSON before each one is sent, and [SeedFlowWriter.restore] resumes them.
class SeedFlowWriter extends ChangeNotifier {
  final LifeEntityRepository _entityRepository;
  final EntityRelationRepository? _relationRepository;
  final SeedCaptureService _service;
  final LifeEntity _root;
  final Map<String, LifeEntity> _stored = {};
  final List<_Write> _writes = [];

  /// Keeps the given snapshot on the device; null when nothing is left to write.
  final Future<void> Function(Map<String, dynamic>? snapshot)? onPersist;

  /// Told of each [capture] once stored: what it created is known only then.
  void Function(SeedCaptureResult result)? onCaptured;

  /// Entities known only from a restored snapshot. They may have changed since,
  /// so they are read again before being written.
  final Set<String> _stale = {};
  bool _running = false;
  Future<void> _queue = Future.value();

  SeedFlowWriter({
    required LifeEntity root,
    required LifeEntityRepository entityRepository,
    EntityRelationRepository? relationRepository,
    CapturedTaskStore? taskStore,
    this.onPersist,
  })  : _root = root,
        _entityRepository = entityRepository,
        _relationRepository = relationRepository,
        _service = SeedCaptureService(
          entityRepository: entityRepository,
          relationRepository: relationRepository,
          taskGateway: taskStore,
        ) {
    _stored[root.id] = root;
  }

  /// Continues from a snapshot given to [onPersist]. Everything is waiting for
  /// [retryFailed], and any write may already have reached the server.
  factory SeedFlowWriter.restore(
    Map<String, dynamic> snapshot, {
    required LifeEntityRepository entityRepository,
    EntityRelationRepository? relationRepository,
    CapturedTaskStore? taskStore,
    Future<void> Function(Map<String, dynamic>? snapshot)? onPersist,
  }) {
    final writer = SeedFlowWriter(
      root: _entityFromJson(snapshot['root']),
      entityRepository: entityRepository,
      relationRepository: relationRepository,
      taskStore: taskStore,
      onPersist: onPersist,
    );
    for (final json in snapshot['stored'] as List) {
      final entity = _entityFromJson(json);
      writer._stored[entity.id] = entity;
      writer._stale.add(entity.id);
    }
    for (final json in snapshot['writes'] as List) {
      final write = _Write.fromJson(json as Map<String, dynamic>)
        ..attempted = true
        ..failed = true;
      writer._writes.add(write);
      if (write is _AddChild) writer._stale.add(write.entityId);
    }
    return writer;
  }

  String get rootId => _root.id;
  bool get hasPending => _writes.any((w) => !w.failed);
  bool get hasFailures => _writes.any((w) => w.failed);
  int get failedCount => _writes.where((w) => w.failed).length;

  /// Whether something the user did on [entityId] is not stored.
  bool hasFailed(String entityId) => _writes.any((w) => w.failed && w.entityId == entityId);

  /// Whether something is missing on an entity that is not among [shown].
  bool hasFailedOutside(Set<String> shown) =>
      _writes.any((w) => w.failed && !shown.contains(w.entityId));

  /// Stores [child] under [parentId], with its links and its living block.
  void addChild(
    LifeEntity child, {
    required String parentId,
    required int orderIndex,
    List<SeedMention> mentions = const [],
  }) {
    _add(_AddChild(child, parentId, orderIndex, mentions));
  }

  /// Moves [childId] from [fromParentId] to [parentId] (the same one to only
  /// change its place). [siblings] are the children of [parentId] after the
  /// move, in order. What [childId] contains follows it untouched.
  void moveChild(
    String childId, {
    required String fromParentId,
    required String parentId,
    required List<String> siblings,
  }) {
    _add(_MoveChild(childId, fromParentId, parentId, siblings));
  }

  /// Stores a text with symbols: a thought with what it contains, an addition
  /// to an entity of the flow, or a change to its title.
  void capture(SeedDraft draft) => _add(_Capture(draft));

  void updateTitle(String entityId, String title) => _add(_UpdateTitle(entityId, title));

  /// Lets the flow write into entities it did not create, such as the root and
  /// children of an entity opened again. Each is read afresh before its first
  /// write, so that changes made elsewhere are not overwritten.
  void adopt(Iterable<LifeEntity> entities) {
    for (final entity in entities) {
      _stored.putIfAbsent(entity.id, () => entity);
      _stale.add(entity.id);
    }
  }

  /// Reports links that failed while the root seed was being captured, so they
  /// can be retried from here.
  void reportFailedLinks(List<SeedMention> mentions) {
    if (mentions.isEmpty) return;
    _writes.add(_LinkMentions(_root.id, mentions)..failed = true);
    _persist();
    notifyListeners();
  }

  /// Retries what failed, in the original order. Completes when the queue is idle.
  Future<void> retryFailed() {
    for (final write in _writes) {
      write.failed = false;
    }
    notifyListeners();
    return _run();
  }

  /// Completes when nothing is being written any more, successfully or not.
  Future<void> drain() => _running ? _queue : Future.value();

  void _add(_Write write) {
    _writes.add(write);
    _persist();
    notifyListeners();
    _run();
  }

  Future<void> _run() {
    if (_running) return _queue;
    _running = true;
    return _queue = _process();
  }

  Future<void> _process() async {
    while (true) {
      final index = _writes.indexWhere((w) => !w.failed);
      if (index == -1) break;
      final write = _writes[index];
      try {
        // Writing after an earlier failed write on the same entity would apply
        // them in the wrong order.
        final blocked = _writes.take(index).any((w) => w.blocks(write));
        if (blocked) throw StateError('An earlier write on this entity is missing');
        if (onPersist != null) await _persist();
        await _execute(write);
        _writes.remove(write);
      } catch (e, stackTrace) {
        AppLogger.error('Seed flow write not stored', e, stackTrace);
        write.failed = true;
      }
      if (onPersist != null) await _persist();
      notifyListeners();
    }
    _running = false;
  }

  /// A device that cannot keep the snapshot must not stop the writes themselves.
  Future<void> _persist() async {
    final persist = onPersist;
    if (persist == null) return;
    try {
      await persist(_writes.isEmpty
          ? null
          : {
              'root': _entityToJson(_root),
              'stored': _stored.values.map(_entityToJson).toList(),
              'writes': _writes.map((w) => w.toJson()).toList(),
            });
    } catch (e, stackTrace) {
      AppLogger.error('Seed flow not kept on the device', e, stackTrace);
    }
  }

  /// The stored view of an entity; null when it does not exist on the server.
  Future<LifeEntity?> _current(String id) async {
    if (_stale.contains(id)) {
      final entity = await _entityRepository.getEntityById(id);
      if (entity == null) {
        _stored.remove(id);
      } else {
        _stored[id] = entity;
      }
      _stale.remove(id);
    }
    return _stored[id];
  }

  Future<void> _execute(_Write write) async {
    final verifyFirst = write.attempted;
    write.attempted = true;
    switch (write) {
      case _AddChild():
        await _storeChild(write, verifyFirst);
      case _MoveChild():
        await _storeMove(write, verifyFirst);
      case _UpdateTitle():
        final entity = await _current(write.entityId);
        if (entity == null) return; // deleted since: nothing to rename
        final updated = entity.copyWith(
          title: write.title,
          updatedAt: DateTime.now(),
        );
        await _entityRepository.updateEntity(updated);
        _stored[write.entityId] = updated;
      case _Capture(:final draft):
        // Read again: it may have been written to by this very capture
        final known = [draft.into, draft.parentId].nonNulls;
        for (final id in known) {
          if (_stored.containsKey(id) && await _current(id) == null) return; // deleted since
        }
        final result = await _service.capture(draft, isRetry: verifyFirst);
        _stale.addAll([
          ...known,
          for (final p in result.updatedParents) p.id,
          if (result.appendedTo case final target?) target.id,
        ]);
        for (final entity in result.created) {
          _stored[entity.id] = entity;
          _stale.add(entity.id);
        }
        if (result.seed == null || result.isIncomplete || result.failedMentions.isNotEmpty) {
          throw StateError('Part of the text is still missing');
        }
        onCaptured?.call(result);
      case _LinkMentions():
        final links = await _service.linkMentions(
          _root,
          write.mentions,
          verifyFirst: true,
          guardCycles: true,
        );
        write.mentions = links.failed;
        if (links.failed.isNotEmpty) throw StateError('Some links are still missing');
    }
  }

  Future<void> _storeChild(_AddChild write, bool verifyFirst) async {
    final child = write.child;
    if (await _current(child.id) == null) {
      await _service.ensureEntity(child, verifyFirst: verifyFirst);
      _stored[child.id] = child;
    }

    final parent = await _current(write.parentId);
    if (parent == null) return; // deleted since: the child stays on its own

    await _service.ensureRelation(
      EntityRelation(
        id: const Uuid().v4(),
        userId: child.userId ?? '',
        sourceId: child.id,
        targetType: TargetType.entity,
        targetId: write.parentId,
        relationType: RelationType.partOf,
        metadata: {'chain_root_id': _root.id, 'order_index': write.orderIndex},
        createdAt: child.createdAt,
      ),
      verifyFirst: verifyFirst,
    );
    for (final mention in write.mentions) {
      final sameAsParent =
          mention.entityId == write.parentId && mention.relationType == RelationType.partOf;
      if (sameAsParent) continue;
      await _service.ensureRelation(
        _service.relationForMention(child, mention),
        verifyFirst: verifyFirst,
      );
    }

    final extended = _service.withChildBlock(parent, child);
    if (!identical(extended, parent)) {
      await _entityRepository.updateEntity(extended);
      _stored[parent.id] = extended;
    }
  }

  /// Safe to repeat: it looks at the stored links and writes what is missing.
  /// The new link comes before the old one is removed, so that an interruption
  /// never leaves the thought without a parent.
  ///
  /// With [verifyFirst] time may have passed: when the thought was moved
  /// elsewhere meanwhile, or the move would now close a loop, what is stored wins.
  Future<void> _storeMove(_MoveChild write, bool verifyFirst) async {
    final child = await _current(write.entityId);
    final parent = await _current(write.parentId);
    if (child == null || parent == null) return; // deleted since: nothing to move

    final relations = _relationRepository;
    if (relations != null) {
      bool isPartOf(EntityRelation r, String parentId) =>
          r.relationType == RelationType.partOf &&
          r.targetType == TargetType.entity &&
          r.targetId == parentId;

      final links = await relations.getRelationsForSource(child.id);
      if (!links.any((r) => isPartOf(r, parent.id))) {
        if (verifyFirst) {
          if (!links.any((r) => isPartOf(r, write.fromParentId))) return;
          final loop = await ProjectHierarchyService(
            entityRepository: _entityRepository,
            relationRepository: relations,
          ).wouldCreateCycle(childId: child.id, parentId: parent.id);
          if (loop) return;
        }
        await relations.createRelation(EntityRelation(
          id: const Uuid().v4(),
          userId: child.userId ?? '',
          sourceId: child.id,
          targetType: TargetType.entity,
          targetId: parent.id,
          relationType: RelationType.partOf,
          metadata: {
            'chain_root_id': _root.id,
            'order_index': write.siblings.indexOf(child.id) + 1,
          },
          createdAt: DateTime.now(),
        ));
      }
      if (write.fromParentId != write.parentId) {
        for (final old in links.where((r) => isPartOf(r, write.fromParentId))) {
          await relations.deleteRelation(old.id);
        }
      }
      for (final link in await relations.getRelationsForSources(write.siblings)) {
        final order = write.siblings.indexOf(link.sourceId) + 1;
        if (!isPartOf(link, parent.id) || link.metadata['order_index'] == order) continue;
        await relations.updateRelation(
          link.copyWith(metadata: {...link.metadata, 'order_index': order}),
        );
      }
    }

    final oldParent = write.fromParentId == write.parentId
        ? parent
        : await _current(write.fromParentId);
    final block = parent.childBlock(child.id) ??
        oldParent?.childBlock(child.id) ??
        _service.withChildBlock(parent, child).childBlock(child.id)!;
    final placed = parent.withChildBlockPlaced(block, write.siblings);
    if (!listEquals(placed.blocks, parent.blocks)) {
      await _entityRepository.updateEntity(placed);
      _stored[parent.id] = placed;
    }
    if (oldParent == null || oldParent.id == parent.id) return;
    final left = oldParent.withoutChildBlock(child.id);
    if (identical(left, oldParent)) return;
    await _entityRepository.updateEntity(left);
    _stored[oldParent.id] = left;
  }
}

sealed class _Write {
  final String entityId;
  bool attempted = false;
  bool failed = false;
  _Write(this.entityId);

  /// Whether this write, still missing, must come before [later].
  bool blocks(_Write later) => false;

  Map<String, dynamic> toJson();

  static _Write fromJson(Map<String, dynamic> json) => switch (json['type']) {
        'add' => _AddChild(
            _entityFromJson(json['child']),
            json['parent_id'] as String,
            json['order'] as int,
            _mentionsFromJson(json['mentions']),
          ),
        'move' => _MoveChild(
            json['entity_id'] as String,
            json['from_parent_id'] as String,
            json['parent_id'] as String,
            (json['siblings'] as List).cast<String>(),
          ),
        'title' => _UpdateTitle(json['entity_id'] as String, json['title'] as String),
        'capture' => _Capture(SeedDraft.fromJson(json['draft'] as Map<String, dynamic>)),
        'links' => _LinkMentions(json['entity_id'] as String, _mentionsFromJson(json['mentions'])),
        _ => throw FormatException('Unknown write ${json['type']}'),
      };
}

class _AddChild extends _Write {
  final LifeEntity child;
  final String parentId;
  final int orderIndex;
  final List<SeedMention> mentions;
  _AddChild(this.child, this.parentId, this.orderIndex, this.mentions) : super(child.id);

  @override
  bool blocks(_Write later) =>
      later.entityId == entityId || (later is _AddChild && later.parentId == entityId) ||
      // Also as a sibling: the order given by the move counts it as there
      (later is _MoveChild &&
          (later.parentId == entityId || later.siblings.contains(entityId))) ||
      (later is _Capture && later.draft.parentId == entityId);

  @override
  Map<String, dynamic> toJson() => {
        'type': 'add',
        'child': _entityToJson(child),
        'parent_id': parentId,
        'order': orderIndex,
        'mentions': mentions.map(CaptureDraft.mentionToJson).toList(),
      };
}

class _MoveChild extends _Write {
  final String fromParentId;
  final String parentId;
  final List<String> siblings;
  _MoveChild(super.entityId, this.fromParentId, this.parentId, this.siblings);

  /// Moves build on each other: "B out of A, then A into B" is a loop unless
  /// the first one is stored.
  @override
  bool blocks(_Write later) => later is _MoveChild;

  @override
  Map<String, dynamic> toJson() => {
        'type': 'move',
        'entity_id': entityId,
        'from_parent_id': fromParentId,
        'parent_id': parentId,
        'siblings': siblings,
      };
}

class _Capture extends _Write {
  final SeedDraft draft;
  _Capture(this.draft) : super(draft.into ?? draft.seedId);

  @override
  bool blocks(_Write later) {
    // A change waits for the previous one to the same text
    if (draft.into != null) {
      return later.entityId == entityId &&
          (later is _UpdateTitle || later is _Capture && later.draft.change != null);
    }
    return later.entityId == entityId ||
        (later is _AddChild && later.parentId == entityId) ||
        (later is _MoveChild &&
            (later.parentId == entityId || later.siblings.contains(entityId))) ||
        (later is _Capture && later.draft.parentId == entityId);
  }

  @override
  Map<String, dynamic> toJson() => {'type': 'capture', 'draft': draft.toJson()};
}

class _UpdateTitle extends _Write {
  final String title;
  _UpdateTitle(super.entityId, this.title);

  @override
  bool blocks(_Write later) =>
      later.entityId == entityId &&
      (later is _UpdateTitle || later is _Capture && later.draft.change != null);

  @override
  Map<String, dynamic> toJson() => {'type': 'title', 'entity_id': entityId, 'title': title};
}

class _LinkMentions extends _Write {
  List<SeedMention> mentions;
  _LinkMentions(super.entityId, this.mentions);

  @override
  Map<String, dynamic> toJson() => {
        'type': 'links',
        'entity_id': entityId,
        'mentions': mentions.map(CaptureDraft.mentionToJson).toList(),
      };
}

List<SeedMention> _mentionsFromJson(Object? json) => (json as List)
    .map((m) => CaptureDraft.mentionFromJson(m as Map<String, dynamic>))
    .toList();

Map<String, dynamic> _entityToJson(LifeEntity entity) => {
      'id': entity.id,
      'user_id': entity.userId,
      'group_id': entity.groupId,
      'title': entity.title,
      'description': entity.description,
      'created_at': entity.createdAt.toIso8601String(),
      'updated_at': entity.updatedAt.toIso8601String(),
      'metadata': LifeEntityMapper.toDocument(entity).metadata,
    };

LifeEntity _entityFromJson(Object? json) {
  final map = json as Map<String, dynamic>;
  return LifeEntityMapper.fromMap(
    id: map['id'] as String,
    userId: map['user_id'] as String?,
    groupId: map['group_id'] as String?,
    title: map['title'] as String,
    description: map['description'] as String?,
    createdAt: DateTime.parse(map['created_at'] as String),
    updatedAt: DateTime.parse(map['updated_at'] as String),
    metadata: map['metadata'] as Map<String, dynamic>,
  );
}
