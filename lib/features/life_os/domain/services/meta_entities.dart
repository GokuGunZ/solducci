import 'package:equatable/equatable.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';

/// The MetaEntità: lists of the typed parts of an entity. Computed, never
/// stored: one appears with its first item and disappears with the last.
enum MetaEntityKind {
  questions('?', 'Domande'),
  decisions('=', 'Decisioni'),
  tasks('[ ]', 'Task'),
  sources('"', 'Fonti');

  final String symbol;
  final String label;
  const MetaEntityKind(this.symbol, this.label);

  /// The block kind behind it; null for [tasks], which are real tasks.
  BlockKind? get blockKind => switch (this) {
        MetaEntityKind.questions => BlockKind.question,
        MetaEntityKind.decisions => BlockKind.decision,
        MetaEntityKind.sources => BlockKind.source,
        MetaEntityKind.tasks => null,
      };
}

/// One item of a MetaEntità: where a question or a task of an entity is shown.
typedef MetaEntityItem = ({MetaEntityKind kind, String id});

/// A task of the task module that belongs to an entity.
class EntityTaskItem extends Equatable {
  final String id;
  final String title;
  final bool isDone;
  final DateTime? dueDate;

  /// The task this one is a sub-task of.
  final String? parentId;

  const EntityTaskItem({
    required this.id,
    required this.title,
    this.isDone = false,
    this.dueDate,
    this.parentId,
  });

  EntityTaskItem withDone(bool done) =>
      EntityTaskItem(id: id, title: title, isDone: done, dueDate: dueDate, parentId: parentId);

  /// [tasks] as shown: each one followed by its sub-tasks, with its depth;
  /// open ones first among siblings. A sub-task whose parent is missing shows
  /// at the top level: nothing is ever left out.
  static List<({EntityTaskItem task, int depth})> asTree(List<EntityTaskItem> tasks) {
    final ids = {for (final t in tasks) t.id};
    final children = <String?, List<EntityTaskItem>>{};
    for (final t in tasks) {
      children.putIfAbsent(ids.contains(t.parentId) ? t.parentId : null, () => []).add(t);
    }
    final out = <({EntityTaskItem task, int depth})>[];
    final seen = <String>{};
    void add(EntityTaskItem task, int depth) {
      if (!seen.add(task.id)) return;
      out.add((task: task, depth: depth));
      final own = children[task.id] ?? const <EntityTaskItem>[];
      for (final t in [...own.where((t) => !t.isDone), ...own.where((t) => t.isDone)]) {
        add(t, depth + 1);
      }
    }

    final roots = children[null] ?? const <EntityTaskItem>[];
    for (final t in [...roots.where((t) => !t.isDone), ...roots.where((t) => t.isDone)]) {
      add(t, 0);
    }
    for (final t in tasks) {
      add(t, 0); // in a loop of parents
    }
    return out;
  }

  @override
  List<Object?> get props => [id, title, isDone, dueDate, parentId];
}

/// Stores the `[ ]` lines of a capture as tasks of the task module.
abstract interface class CapturedTaskStore {
  /// Stores [tasks], parents before their sub-tasks, with the ids they have:
  /// all of them or none. Safe to repeat: what is already there stays one.
  Future<void> storeTasks(String entityId, List<EntityTaskItem> tasks);
}

/// Reads the tasks of entities.
abstract interface class EntityTaskReader {
  /// Every task, sub-tasks included, of [entityIds], by entity. Throws when
  /// they cannot be read.
  Future<Map<String, List<EntityTaskItem>>> tasksForAll(List<String> entityIds);
}

/// Reads and writes the tasks of an entity. Tasks live in the task module and
/// belong to the entity's document (`tasks.document_id` = entity id).
abstract class EntityTaskGateway implements CapturedTaskStore, EntityTaskReader {
  /// Every task of [entityId], sub-tasks included (see [EntityTaskItem.parentId]).
  Future<List<EntityTaskItem>> tasksFor(String entityId);
  Future<EntityTaskItem> create(
    String entityId,
    String title, {
    String? parentTaskId,
    DateTime? dueDate,
  });
  Future<void> setDone(String taskId, bool done);
}

/// One typed block and the entity it belongs to (for subtree views).
class OwnedBlock extends Equatable {
  final LifeEntity owner;
  final EntityBlock block;

  const OwnedBlock(this.owner, this.block);

  @override
  List<Object?> get props => [owner.id, block];
}

/// Counters for the quick-access row of the vitrine.
class MetaEntitySummary extends Equatable {
  final int openQuestions;
  final int answeredQuestions;
  final int decisions;
  final int sources;
  final int openTasks;
  final int doneTasks;

  const MetaEntitySummary({
    this.openQuestions = 0,
    this.answeredQuestions = 0,
    this.decisions = 0,
    this.sources = 0,
    this.openTasks = 0,
    this.doneTasks = 0,
  });

  factory MetaEntitySummary.of(List<EntityBlock> blocks, [List<EntityTaskItem> tasks = const []]) {
    var open = 0, answered = 0, decisions = 0, sources = 0;
    for (final b in blocks) {
      switch (b.kind) {
        case BlockKind.question:
          b.isOpenQuestion ? open++ : answered++;
        case BlockKind.decision:
          decisions++;
        case BlockKind.source:
          sources++;
        case BlockKind.text:
          break;
      }
    }
    final done = tasks.where((t) => t.isDone).length;
    return MetaEntitySummary(
      openQuestions: open,
      answeredQuestions: answered,
      decisions: decisions,
      sources: sources,
      openTasks: tasks.length - done,
      doneTasks: done,
    );
  }

  int countOf(MetaEntityKind kind) => switch (kind) {
        MetaEntityKind.questions => openQuestions + answeredQuestions,
        MetaEntityKind.decisions => decisions,
        MetaEntityKind.tasks => openTasks + doneTasks,
        MetaEntityKind.sources => sources,
      };

  /// The MetaEntità that exist (at least one item), in display order.
  List<MetaEntityKind> get visible =>
      [for (final k in MetaEntityKind.values) if (countOf(k) > 0) k];

  /// "3 aperte", "5 decisioni", "2 task", "4 fonti".
  String chipLabel(MetaEntityKind kind) => switch (kind) {
        MetaEntityKind.questions => openQuestions > 0
            ? '$openQuestions ${openQuestions == 1 ? 'aperta' : 'aperte'}'
            : '$answeredQuestions ${answeredQuestions == 1 ? 'risolta' : 'risolte'}',
        MetaEntityKind.decisions => '$decisions ${decisions == 1 ? 'decisione' : 'decisioni'}',
        MetaEntityKind.tasks => openTasks > 0 ? '$openTasks task' : '$doneTasks fatti',
        MetaEntityKind.sources => '$sources ${sources == 1 ? 'fonte' : 'fonti'}',
      };

  @override
  List<Object?> get props =>
      [openQuestions, answeredQuestions, decisions, sources, openTasks, doneTasks];
}

/// Pure helpers over typed blocks.
class MetaEntities {
  const MetaEntities._();

  /// The blocks of [kind] across [entities] (the entity first, then its
  /// subtree), in each entity's block order. With [onlyOpen], questions that
  /// are answered are left out.
  static List<OwnedBlock> collect(
    Iterable<LifeEntity> entities,
    BlockKind kind, {
    bool onlyOpen = false,
  }) {
    final out = <OwnedBlock>[];
    final seen = <String>{};
    for (final entity in entities) {
      if (!seen.add(entity.id)) continue;
      final blocks = entity.blocks.where((b) => b.kind == kind).toList()
        ..sort((a, b) => a.position.compareTo(b.position));
      for (final block in blocks) {
        if (onlyOpen && kind == BlockKind.question && !block.isOpenQuestion) continue;
        out.add(OwnedBlock(entity, block));
      }
    }
    return out;
  }
}
