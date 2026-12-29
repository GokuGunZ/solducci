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

/// A task of the task module that belongs to an entity.
class EntityTaskItem extends Equatable {
  final String id;
  final String title;
  final bool isDone;
  final DateTime? dueDate;

  const EntityTaskItem({
    required this.id,
    required this.title,
    this.isDone = false,
    this.dueDate,
  });

  @override
  List<Object?> get props => [id, title, isDone, dueDate];
}

/// Reads and writes the tasks of an entity. Tasks live in the task module and
/// belong to the entity's document (`tasks.document_id` = entity id).
abstract class EntityTaskGateway {
  Future<List<EntityTaskItem>> tasksFor(String entityId);

  /// Every task, sub-tasks included, of [entityIds], by entity. Throws when
  /// they cannot be read.
  Future<Map<String, List<EntityTaskItem>>> tasksForAll(List<String> entityIds);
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
