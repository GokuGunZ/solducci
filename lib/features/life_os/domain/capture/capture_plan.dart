import 'package:equatable/equatable.dart';
import 'package:solducci/features/life_os/domain/capture/capture_dates.dart';
import 'package:solducci/features/life_os/domain/capture/capture_reader.dart';
import 'package:solducci/features/life_os/domain/capture/tag_resolver.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';

/// One thing a capture will create inside an entity.
sealed class PlannedItem extends Equatable {
  const PlannedItem();
}

/// A block of the entity: text, question, decision or source.
class PlannedBlock extends PlannedItem {
  final BlockKind kind;
  final String content;
  final BlockStatus? status;
  final String? answer;

  const PlannedBlock(this.kind, this.content, {this.status, this.answer});

  @override
  List<Object?> get props => [kind, content, status, answer];

  @override
  String toString() => 'PlannedBlock(${kind.name}: $content${answer == null ? '' : ' → $answer'})';
}

/// A task of the task module, with its sub-tasks.
class PlannedTask extends PlannedItem {
  final String title;
  final bool done;
  final DateTime? dueDate;
  final List<PlannedTask> subtasks;

  const PlannedTask(this.title, {this.done = false, this.dueDate, this.subtasks = const []});

  @override
  List<Object?> get props => [title, done, dueDate, subtasks];

  @override
  String toString() => 'PlannedTask($title${done ? ', fatto' : ''})';
}

/// A child seed (`partOf` the entity), with what goes inside it.
class PlannedChild extends PlannedItem {
  final String title;
  final List<PlannedItem> items;

  const PlannedChild(this.title, [this.items = const []]);

  @override
  List<Object?> get props => [title, items];

  @override
  String toString() => 'PlannedChild($title, $items)';
}

/// What one capture will create, before any name is resolved. Pure.
///
/// Body lines become, in the entity they belong to:
/// - text → a text block; a text line with lines indented under it, or
///   indented under the title, → a child seed (its own text lines are seeds);
/// - `?` → an open question; lines under it are its answer, and close it;
/// - `=` → a decision; lines under it add to its motivation;
/// - `[ ]`, `[x]` → a task (its `^date` is the due date); lines under it are
///   sub-tasks;
/// - `"` or a bare link → a source; `$12` → a text block, as written.
class CapturePlan extends Equatable {
  /// The title of the new seed; null when the capture adds to its owner.
  final String? title;
  final CaptureReading reading;
  final List<PlannedItem> items;

  /// The `^date` of the entity, as a day.
  final DateTime? deadline;

  const CapturePlan({
    required this.title,
    required this.reading,
    this.items = const [],
    this.deadline,
  });

  static const deadlineKey = 'deadline';
  static const deadlineLabel = 'Scadenza / Orizzonte';
  static const progressKey = 'progress';
  static const progressLabel = 'Avanzamento';

  factory CapturePlan.of(CaptureReading reading, {required DateTime now}) {
    final entityDate = reading.entityDate;
    return CapturePlan(
      title: reading.title,
      reading: reading,
      items: _items(reading.tree, now: now, textIsSeed: false, root: true),
      deadline: entityDate == null ? null : CaptureDates.parse(entityDate, now),
    );
  }

  /// What changing a saved text adds to its entity, besides the text itself.
  factory CapturePlan.ofEdit(CaptureEdit edit, {required DateTime now}) {
    final entityDate = edit.reading.entityDate;
    return CapturePlan(
      title: null,
      reading: edit.reading,
      items: _items(edit.reading.tree, now: now, textIsSeed: false, root: true),
      deadline: entityDate == null ? null : CaptureDates.parse(entityDate, now),
    );
  }

  /// No title and no owner to add to: a seed called like the first line, to
  /// live in. A question, a decision, a source or a task stays one inside it.
  CapturePlan withTitleFromBody({required DateTime now}) {
    if (title != null) return this;
    final tree = reading.tree;
    if (tree.isEmpty) return this;
    final first = tree.first;
    final isTyped = !const {CaptureLineKind.text, CaptureLineKind.expense}.contains(first.line.kind);
    return CapturePlan(
      title: first.line.text,
      reading: reading,
      items: [
        if (!isTyped) ..._items(first.children, now: now, textIsSeed: false),
        ..._items(tree.skip(isTyped ? 0 : 1).toList(), now: now, textIsSeed: false, root: true),
      ],
      deadline: deadline,
    );
  }

  bool get isAddition => title == null;

  /// Only of symbols that say something of an entity, with none to say it of
  /// but, if any, the one it names.
  bool get isNameless => isAddition && items.isEmpty;

  /// A single line with at most `#tags` and inline `@`: stored the old way.
  bool get isPlain =>
      title != null &&
      reading.body.isEmpty &&
      reading.nature == null &&
      reading.posture == null &&
      reading.progress == null &&
      reading.dates.isEmpty &&
      reading.collections.isEmpty &&
      reading.links.every((l) => l.scope != CaptureScope.header && l.modifier == LinkModifier.none) &&
      reading.tags.every((t) => t.scope == CaptureScope.title);

  /// [entity] with the header applied: tags, nature, posture, progress and
  /// deadline. The title is not touched.
  LifeEntity applyTo(LifeEntity entity, {List<PropertyTemplate> templates = const []}) {
    var out = TagResolver(templates: templates).resolve(reading.tags).applyTo(entity);
    final nature = reading.nature;
    final posture = reading.posture;
    if (nature != null) out = out.copyWith(semanticRole: nature);
    if (posture != null) out = out.copyWith(currentMode: () => posture);
    final progress = reading.progress;
    if (progress != null) {
      out = out.upsertProperty(EntityProperty(
        key: progressKey,
        label: progressLabel,
        value: progress,
        type: PropertyType.number,
      ));
    }
    final day = deadline;
    if (day != null) {
      out = out.upsertProperty(EntityProperty(
        key: deadlineKey,
        label: deadlineLabel,
        value: CaptureDates.format(day),
        type: PropertyType.date,
      ));
    }
    return out;
  }

  static List<PlannedItem> _items(
    List<CaptureNode> nodes, {
    required DateTime now,
    required bool textIsSeed,
    bool root = false,
  }) {
    final out = <PlannedItem>[];
    for (final node in nodes) {
      final line = node.line;
      switch (line.kind) {
        case CaptureLineKind.text:
          final isSeed = textIsSeed || node.children.isNotEmpty || (root && line.indent > 0);
          out.add(isSeed
              ? PlannedChild(line.text, _items(node.children, now: now, textIsSeed: true))
              : PlannedBlock(BlockKind.text, line.text));
        case CaptureLineKind.question:
          final answer = _flatText(node.children);
          out.add(PlannedBlock(
            BlockKind.question,
            line.text,
            status: answer == null ? BlockStatus.open : BlockStatus.answered,
            answer: answer,
          ));
        case CaptureLineKind.decision:
          out.add(PlannedBlock(BlockKind.decision, _withChildren(line.text, node.children)));
        case CaptureLineKind.source:
          out.add(PlannedBlock(BlockKind.source, _withChildren(line.text, node.children)));
        case CaptureLineKind.expense:
          out.add(PlannedBlock(BlockKind.text, _withChildren(line.text, node.children)));
        case CaptureLineKind.task:
        case CaptureLineKind.doneTask:
          out.add(_task(node, now));
      }
    }
    return out;
  }

  static PlannedTask _task(CaptureNode node, DateTime now) {
    final line = node.line;
    final date = line.dates.isEmpty ? null : CaptureDates.parse(line.dates.first, now);
    return PlannedTask(
      line.text,
      done: line.kind == CaptureLineKind.doneTask,
      dueDate: date,
      subtasks: [for (final child in node.children) _task(child, now)],
    );
  }

  static String _withChildren(String text, List<CaptureNode> children) {
    final more = _flatText(children);
    return more == null ? text : '$text\n$more';
  }

  /// The text of [nodes] and everything under them, one line each.
  static String? _flatText(List<CaptureNode> nodes) {
    final lines = <String>[];
    void walk(List<CaptureNode> level) {
      for (final n in level) {
        if (n.line.text.isNotEmpty) lines.add(n.line.text);
        walk(n.children);
      }
    }

    walk(nodes);
    return lines.isEmpty ? null : lines.join('\n');
  }

  @override
  List<Object?> get props => [title, reading, items, deadline];
}
