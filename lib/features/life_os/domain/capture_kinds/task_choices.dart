import 'package:equatable/equatable.dart';
import 'package:solducci/features/life_os/domain/capture/capture_dates.dart';
import 'package:solducci/models/task.dart';

/// The task the next ones go inside.
class TaskParent extends Equatable {
  final String id;
  final String title;
  const TaskParent({required this.id, required this.title});

  @override
  List<Object?> get props => [id, title];
}

/// What was chosen by hand about the tasks being written.
class TaskChoices extends Equatable {
  /// For the tasks without a day of their own in the text.
  final DateTime? due;
  final TaskPriority? priority;
  final TaskParent? parent;

  const TaskChoices({this.due, this.priority, this.parent});

  TaskChoices copyWith({
    DateTime? Function()? due,
    TaskPriority? Function()? priority,
    TaskParent? Function()? parent,
  }) =>
      TaskChoices(
        due: due == null ? this.due : due(),
        priority: priority == null ? this.priority : priority(),
        parent: parent == null ? this.parent : parent(),
      );

  /// What holds in another list too.
  TaskChoices get elsewhere => TaskChoices(due: due, priority: priority);

  Map<String, dynamic> toJson() => {
        'due': due == null ? null : CaptureDates.format(due!),
        'priority': priority?.value,
        'parent_id': parent?.id,
        'parent_title': parent?.title,
      };

  factory TaskChoices.fromJson(Map<String, dynamic> json) {
    final due = json['due'] as String?;
    final priority = json['priority'] as String?;
    final parentId = json['parent_id'] as String?;
    return TaskChoices(
      due: due == null ? null : DateTime.parse(due),
      priority: priority == null ? null : TaskPriority.fromValue(priority),
      parent: parentId == null
          ? null
          : TaskParent(id: parentId, title: json['parent_title'] as String? ?? ''),
    );
  }

  @override
  List<Object?> get props => [due, priority, parent];
}

/// A task written since the bar was opened, to see the chain grow and to add
/// inside it.
class CapturedTask extends Equatable {
  final String id;

  /// Null when it is not inside another one of the chain.
  final String? parentId;
  final String title;
  final DateTime? due;
  final TaskPriority? priority;

  /// Among its siblings, as stored.
  final int position;

  const CapturedTask({
    required this.id,
    this.parentId,
    required this.title,
    this.due,
    this.priority,
    this.position = 0,
  });

  factory CapturedTask.fromRow(Map<String, dynamic> row) {
    final due = row['due_date'] as String?;
    final priority = row['priority'] as String?;
    return CapturedTask(
      id: row['id'] as String,
      parentId: row['parent_task_id'] as String?,
      title: row['title'] as String,
      due: due == null ? null : DateTime.parse(due),
      priority: priority == null ? null : TaskPriority.fromValue(priority),
      position: row['position'] as int? ?? 0,
    );
  }

  CapturedTask renamed(String title) => _with(title, parentId, position);

  CapturedTask placed({required String? parentId, required int position}) =>
      _with(title, parentId, position);

  CapturedTask _with(String title, String? parentId, int position) => CapturedTask(
        id: id,
        parentId: parentId,
        title: title,
        due: due,
        priority: priority,
        position: position,
      );

  @override
  List<Object?> get props => [id, parentId, title, due, priority, position];
}
