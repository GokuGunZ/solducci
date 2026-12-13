import 'package:flutter/foundation.dart';
import 'package:solducci/core/logging/app_logger.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/domain/repositories/repositories.dart';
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
class SeedFlowWriter extends ChangeNotifier {
  final LifeEntityRepository _entityRepository;
  final SeedCaptureService _service;
  final LifeEntity _root;
  final Map<String, LifeEntity> _stored = {};
  final List<_Write> _writes = [];
  bool _running = false;
  Future<void> _queue = Future.value();

  SeedFlowWriter({
    required LifeEntity root,
    required LifeEntityRepository entityRepository,
    EntityRelationRepository? relationRepository,
  })  : _root = root,
        _entityRepository = entityRepository,
        _service = SeedCaptureService(
          entityRepository: entityRepository,
          relationRepository: relationRepository,
        ) {
    _stored[root.id] = root;
  }

  bool get hasPending => _writes.any((w) => !w.failed);
  bool get hasFailures => _writes.any((w) => w.failed);
  int get failedCount => _writes.where((w) => w.failed).length;

  /// Whether something the user did on [entityId] is not stored.
  bool hasFailed(String entityId) => _writes.any((w) => w.failed && w.entityId == entityId);

  /// Stores [child] under [parentId], with its links and its living block.
  void addChild(
    LifeEntity child, {
    required String parentId,
    required int orderIndex,
    List<SeedMention> mentions = const [],
  }) {
    _add(_AddChild(child, parentId, orderIndex, mentions));
  }

  void updateTitle(String entityId, String title) => _add(_UpdateTitle(entityId, title));

  /// Reports links that failed while the root seed was being captured, so they
  /// can be retried from here.
  void reportFailedLinks(List<SeedMention> mentions) {
    if (mentions.isEmpty) return;
    _writes.add(_LinkMentions(_root.id, mentions)..failed = true);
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
        await _execute(write);
        _writes.remove(write);
      } catch (e, stackTrace) {
        AppLogger.error('Seed flow write not stored', e, stackTrace);
        write.failed = true;
      }
      notifyListeners();
    }
    _running = false;
  }

  Future<void> _execute(_Write write) async {
    final verifyFirst = write.attempted;
    write.attempted = true;
    switch (write) {
      case _AddChild():
        await _storeChild(write, verifyFirst);
      case _UpdateTitle():
        final updated = _stored[write.entityId]!.copyWith(
          title: write.title,
          updatedAt: DateTime.now(),
        );
        await _entityRepository.updateEntity(updated);
        _stored[write.entityId] = updated;
      case _LinkMentions():
        final links = await _service.linkMentions(_root, write.mentions, verifyFirst: true);
        write.mentions = links.failed;
        if (links.failed.isNotEmpty) throw StateError('Some links are still missing');
    }
  }

  Future<void> _storeChild(_AddChild write, bool verifyFirst) async {
    final child = write.child;
    if (!_stored.containsKey(child.id)) {
      await _service.ensureEntity(child, verifyFirst: verifyFirst);
      _stored[child.id] = child;
    }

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

    final parent = _stored[write.parentId]!;
    final extended = _service.withChildBlock(parent, child);
    if (!identical(extended, parent)) {
      await _entityRepository.updateEntity(extended);
      _stored[parent.id] = extended;
    }
  }
}

sealed class _Write {
  final String entityId;
  bool attempted = false;
  bool failed = false;
  _Write(this.entityId);

  /// Whether this write, still missing, must come before [later].
  bool blocks(_Write later) => false;
}

class _AddChild extends _Write {
  final LifeEntity child;
  final String parentId;
  final int orderIndex;
  final List<SeedMention> mentions;
  _AddChild(this.child, this.parentId, this.orderIndex, this.mentions) : super(child.id);

  @override
  bool blocks(_Write later) =>
      later.entityId == entityId || (later is _AddChild && later.parentId == entityId);
}

class _UpdateTitle extends _Write {
  final String title;
  _UpdateTitle(super.entityId, this.title);

  @override
  bool blocks(_Write later) => later is _UpdateTitle && later.entityId == entityId;
}

class _LinkMentions extends _Write {
  List<SeedMention> mentions;
  _LinkMentions(super.entityId, this.mentions);
}
