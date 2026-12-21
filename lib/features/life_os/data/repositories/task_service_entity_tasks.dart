import 'package:solducci/features/life_os/domain/services/meta_entities.dart';
import 'package:solducci/models/task.dart';
import 'package:solducci/service/task_service.dart';

/// [EntityTaskGateway] over the task module: an entity's tasks are the tasks
/// of its document (`tasks.document_id` = entity id).
class TaskServiceEntityTasks implements EntityTaskGateway {
  final TaskService _tasks;

  TaskServiceEntityTasks({TaskService? taskService}) : _tasks = taskService ?? TaskService();

  @override
  Future<List<EntityTaskItem>> tasksFor(String entityId) async {
    final roots = await _tasks.fetchTasksForDocument(entityId);
    return [for (final t in roots) _item(t)];
  }

  @override
  Future<EntityTaskItem> create(
    String entityId,
    String title, {
    String? parentTaskId,
    DateTime? dueDate,
  }) async {
    final now = DateTime.now();
    final created = await _tasks.createTask(Task(
      id: '',
      documentId: entityId,
      parentTaskId: parentTaskId,
      dueDate: dueDate,
      title: title.trim(),
      status: TaskStatus.pending,
      position: 0,
      createdAt: now,
      updatedAt: now,
    ));
    return _item(created);
  }

  @override
  Future<void> setDone(String taskId, bool done) =>
      done ? _tasks.completeTask(taskId) : _tasks.uncompleteTask(taskId);

  static EntityTaskItem _item(Task t) => EntityTaskItem(
        id: t.id,
        title: t.title,
        isDone: t.isCompleted,
        dueDate: t.dueDate,
      );
}
