import 'package:solducci/features/life_os/domain/services/meta_entities.dart';
import 'package:solducci/models/task.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// The one place where the `[ ]` lines of a capture become tasks, for the app
/// and for the bubble, which has a client of its own and no task module.
///
/// All the tasks of an entity go in one request: they arrive together or not
/// at all. Their ids are chosen by who captures, so trying again never repeats
/// a task that had already arrived.
class SupabaseCapturedTasks implements CapturedTaskStore, EntityTaskReader {
  final SupabaseClient _client;
  const SupabaseCapturedTasks(this._client);

  static const _columns = 'id, title, status, due_date, parent_task_id, position';

  @override
  Future<void> storeTasks(String entityId, List<EntityTaskItem> tasks) async {
    if (tasks.isEmpty) return;
    final present =
        await _client.from('tasks').select(_columns).eq('document_id', entityId);
    final ids = {for (final t in tasks) t.id};
    // After the ones the entity has already
    var position = 0;
    for (final row in present) {
      final at = row['position'] as int? ?? 0;
      if (!ids.contains(row['id']) && at >= position) position = at + 1;
    }
    final rows = [
      for (final (i, task) in tasks.indexed) _row(entityId, task, position + i),
    ];

    final stored = {for (final row in present) row['id'] as String: row};
    try {
      await _insert(rows, stored);
    } on PostgrestException catch (e) {
      if (e.code != '23505') rethrow;
      // An earlier attempt arrived in the meantime
      const idsPerRequest = 100;
      for (var i = 0; i < tasks.length; i += idsPerRequest) {
        final found = await _client
            .from('tasks')
            .select(_columns)
            .inFilter('id', [for (final t in tasks.skip(i).take(idsPerRequest)) t.id]);
        for (final row in found) {
          stored[row['id'] as String] = row;
        }
      }
      await _insert(rows, stored);
    }

    // The text may have been corrected between one attempt and the next
    for (final row in rows) {
      final before = stored[row['id']];
      if (before == null || _same(before, row)) continue;
      await _client.from('tasks').update({
        'title': row['title'],
        'due_date': row['due_date'],
        'parent_task_id': row['parent_task_id'],
        'status': row['status'],
        'completed_at': row['completed_at'],
        'updated_at': DateTime.now().toIso8601String(),
      }).eq('id', row['id'] as String);
    }
  }

  static EntityTaskItem itemOf(Task t) => EntityTaskItem(
        id: t.id,
        title: t.title,
        isDone: t.isCompleted,
        dueDate: t.dueDate,
        parentId: t.parentTaskId,
      );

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
        final rows = await _client
            .from('tasks')
            .select()
            .inFilter('document_id', ids)
            .order('position')
            .order('id')
            .range(from, from + pageSize - 1);
        for (final row in rows) {
          final task = Task.fromMap(row);
          out.putIfAbsent(task.documentId, () => []).add(itemOf(task));
        }
        if (rows.length < pageSize) break;
      }
    }
    return out;
  }

  Future<void> _insert(List<Map<String, dynamic>> rows, Map<String, dynamic> stored) async {
    final missing = [
      for (final row in rows)
        if (!stored.containsKey(row['id'])) row,
    ];
    if (missing.isNotEmpty) await _client.from('tasks').insert(missing);
  }

  static Map<String, dynamic> _row(String entityId, EntityTaskItem task, int position) => {
        'id': task.id,
        'document_id': entityId,
        'parent_task_id': task.parentId,
        'title': task.title.trim(),
        'status': (task.isDone ? TaskStatus.completed : TaskStatus.pending).value,
        'completed_at': task.isDone ? DateTime.now().toIso8601String() : null,
        'due_date': task.dueDate?.toIso8601String(),
        'position': position,
      };

  /// A task done since then is not reopened.
  static bool _same(Map<String, dynamic> stored, Map<String, dynamic> row) {
    String? day(Object? date) => (date as String?)?.substring(0, 10);
    return stored['title'] == row['title'] &&
        stored['parent_task_id'] == row['parent_task_id'] &&
        (stored['status'] == row['status'] || row['status'] != TaskStatus.completed.value) &&
        day(stored['due_date']) == day(row['due_date']);
  }
}
