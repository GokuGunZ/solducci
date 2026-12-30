import 'package:solducci/core/di/service_locator.dart';
import 'package:solducci/features/life_os/data/repositories/supabase_captured_tasks.dart';
import 'package:solducci/features/life_os/domain/services/meta_entities.dart';
import 'package:solducci/models/task.dart';
import 'package:solducci/service/task_service.dart';
import 'package:solducci/utils/task_state_manager.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// [EntityTaskGateway] over the task module: an entity's tasks are the tasks
/// of its document (`tasks.document_id` = entity id).
class TaskServiceEntityTasks implements EntityTaskGateway {
  final TaskService _tasks;

  TaskServiceEntityTasks({TaskService? taskService}) : _tasks = taskService ?? TaskService();

  /// That of the app; null where there is no task module.
  static TaskServiceEntityTasks? get registered => getIt.isRegistered<TaskService>()
      ? TaskServiceEntityTasks(taskService: getIt<TaskService>())
      : null;

  @override
  Future<List<EntityTaskItem>> tasksFor(String entityId) async {
    final roots = await _tasks.fetchTasksForDocument(entityId);
    // The module gives a tree: sub-tasks are inside their task.
    final out = <EntityTaskItem>[];
    void add(Task task) {
      out.add(_item(task));
      task.subtasks?.forEach(add);
    }

    roots.forEach(add);
    return out;
  }

  /// Read straight from the table: the task module has no query over many
  /// documents. In chunks, to keep the request short, and in pages, because
  /// the server cuts long answers.
  @override
  Future<Map<String, List<EntityTaskItem>>> tasksForAll(List<String> entityIds) async {
    const idsPerRequest = 100;
    const pageSize = 500;
    final out = <String, List<EntityTaskItem>>{};
    for (var i = 0; i < entityIds.length; i += idsPerRequest) {
      final ids = entityIds.skip(i).take(idsPerRequest).toList();
      for (var from = 0;; from += pageSize) {
        final rows = await Supabase.instance.client
            .from('tasks')
            .select()
            .inFilter('document_id', ids)
            .order('position')
            .order('id')
            .range(from, from + pageSize - 1);
        for (final row in rows) {
          final task = Task.fromMap(row);
          out.putIfAbsent(task.documentId, () => []).add(_item(task));
        }
        if (rows.length < pageSize) break;
      }
    }
    return out;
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
  Future<void> storeTasks(String entityId, List<EntityTaskItem> tasks) async {
    await SupabaseCapturedTasks(Supabase.instance.client).storeTasks(entityId, tasks);
    TaskStateManager().notifyListChange(entityId);
  }

  @override
  Future<void> setDone(String taskId, bool done) =>
      done ? _tasks.completeTask(taskId) : _tasks.uncompleteTask(taskId);

  static EntityTaskItem _item(Task t) => EntityTaskItem(
        id: t.id,
        title: t.title,
        isDone: t.isCompleted,
        dueDate: t.dueDate,
        parentId: t.parentTaskId,
      );
}
