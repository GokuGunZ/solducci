import 'package:flutter/foundation.dart';
import 'package:solducci/features/space/models/space_connection.dart';
import 'package:solducci/features/space/services/cross_space_link_service.dart';
import 'package:solducci/models/routine.dart';
import 'package:solducci/models/task.dart';
import 'package:solducci/service/task_service.dart';
import 'package:solducci/service/time_management_service.dart';
import 'package:solducci/utils/task_state_manager.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Keeps a routine and its task in the "Routine" list aligned.
///
/// The list is a regular todo document created through Spazi Collegati
/// ([CrossSpaceLinkService]); the routine points at its task with
/// `routine_templates.task_id` and the task's sub-tasks are the routine steps.
class RoutineTaskLinkService {
  static final RoutineTaskLinkService _instance = RoutineTaskLinkService._internal();
  factory RoutineTaskLinkService() => _instance;
  RoutineTaskLinkService._internal();

  static const listTitle = 'Routine';

  final _supabase = Supabase.instance.client;

  /// Returns the id of the routine's task, creating task and list when missing.
  Future<String> ensureTask(RoutineTemplate routine) async {
    if (routine.taskId != null) return routine.taskId!;

    final origin = SpaceOrigin.forRoutineList(
      userId: routine.userId,
      groupId: routine.groupId,
    );
    final links = CrossSpaceLinkService();
    final existing = await links.getLinkedDocumentsForSource(origin.sourceDocumentId);
    final documentId = existing.isNotEmpty
        ? existing.last.id
        : (await links.createLinkedDocument(
            origin: origin,
            targetSpace: SolducciSpaceType.tasks,
            title: listTitle,
            description: 'Le tue routine e i passi che le compongono',
            owner: (
              userId: routine.groupId == null ? routine.userId : null,
              groupId: routine.groupId,
            ),
          ))
            .id;

    final task = await TaskService().createTask(
      Task.create(documentId: documentId, title: routine.name),
    );
    await _supabase
        .from('routine_templates')
        .update({'task_id': task.id}).eq('id', routine.id);
    return task.id;
  }

  Future<List<Task>> getSteps(RoutineTemplate routine) async {
    final taskId = routine.taskId;
    if (taskId == null) return const [];
    return TaskService().getChildTasks(taskId);
  }

  Future<void> addSteps(RoutineTemplate routine, List<String> titles) async {
    if (titles.isEmpty) return;
    final taskId = await ensureTask(routine);
    final parent = await TaskService().getTaskById(taskId);
    if (parent == null) throw StateError('Task della routine non trovata');
    for (final title in titles) {
      await TaskService().createTask(
        Task.create(
          documentId: parent.documentId,
          parentTaskId: taskId,
          title: title,
        ),
      );
    }
  }

  Future<void> renameTask(String taskId, String title) async {
    final task = await TaskService().getTaskById(taskId);
    if (task == null || task.title == title) return;
    await TaskService().updateTask(task.copyWith(title: title));
  }

  /// Mirrors today's routine check-in on the task. Checking the routine off
  /// also completes its steps: the whole routine is done.
  Future<void> applyCheckInToTask(String taskId, {required bool done}) async {
    final task = await TaskService().getTaskById(taskId);
    if (task == null) return;
    final now = DateTime.now().toIso8601String();
    final values = {
      'status': (done ? TaskStatus.completed : TaskStatus.pending).value,
      'completed_at': done ? now : null,
      'updated_at': now,
    };
    await _supabase.from('tasks').update(values).eq('id', taskId);
    if (done) {
      await _supabase
          .from('tasks')
          .update(values)
          .eq('parent_task_id', taskId)
          .neq('status', TaskStatus.completed.value);
    }
    TaskStateManager().notifyListChange(task.documentId);
  }

  /// Called when a task changes state from the Task space: if it mirrors a
  /// routine, today's check-in follows. Never throws.
  Future<void> onTaskCompletionChanged(String taskId, {required bool done}) async {
    try {
      final routine = await _supabase
          .from('routine_templates')
          .select('id')
          .eq('task_id', taskId)
          .maybeSingle();
      if (routine == null) return;
      await TimeManagementService().setRoutineCompletionForDate(
        routine['id'] as String,
        DateTime.now(),
        done: done,
        syncTask: false,
      );
    } catch (e) {
      debugPrint('RoutineTaskLinkService.onTaskCompletionChanged warning: $e');
    }
  }

  /// A routine starts over every day: tasks and steps completed on a previous
  /// day go back to pending. The history stays in `routine_completions`.
  Future<void> resetStaleTasks(Iterable<String> routineTaskIds) async {
    final ids = routineTaskIds.toList();
    if (ids.isEmpty) return;
    try {
      final today = TimeManagementService.formatDateOnly(DateTime.now());
      for (final column in ['id', 'parent_task_id']) {
        await _supabase
            .from('tasks')
            .update({
              'status': TaskStatus.pending.value,
              'completed_at': null,
              'updated_at': DateTime.now().toIso8601String(),
            })
            .inFilter(column, ids)
            .eq('status', TaskStatus.completed.value)
            // Tasks store the local wall clock, so compare with it.
            .lt('completed_at', '${today}T00:00:00');
      }
    } catch (e) {
      debugPrint('RoutineTaskLinkService.resetStaleTasks warning: $e');
    }
  }
}
