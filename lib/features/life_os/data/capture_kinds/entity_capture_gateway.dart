import 'package:solducci/features/life_os/data/capture_kinds/expense_capture_gateway.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/capture_kind.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/entity_draft.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/task_choices.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// The list something was meant for is no longer there.
class CaptureListGone implements Exception {
  const CaptureListGone();
}

/// The task something was meant to go inside is no longer there.
class CaptureParentGone implements Exception {
  const CaptureParentGone();
}

/// Reads and writes what the capture bar creates besides seeds. Everything goes
/// through the client it is given: the bubble has its own, and never the app's
/// active context. Errors are thrown.
class EntityCaptureGateway {
  final SupabaseClient _client;
  const EntityCaptureGateway(this._client);

  ExpenseCaptureGateway get expenses => ExpenseCaptureGateway(_client);

  /// The lists of [kind] in one destination, the last touched first.
  Future<List<CaptureList>> lists(
    CaptureKind kind, {
    required String userId,
    required String? groupId,
  }) async {
    final rows =
        await _documents('id, title', kind, userId, groupId).order('updated_at', ascending: false);
    return [
      for (final row in rows) CaptureList(id: row['id'] as String, title: row['title'] as String),
    ];
  }

  /// The paths of the folders holding notes in one destination.
  Future<Set<String>> folders({required String userId, required String? groupId}) async {
    final rows = await _documents('metadata', CaptureKind.note, userId, groupId);
    return {
      for (final row in rows)
        if (row['metadata'] case {'folder': final String folder} when folder.trim().isNotEmpty)
          folder.trim(),
    };
  }

  /// The names still to buy in a shopping list.
  Future<List<String>> productsToBuy(String listId) async {
    final rows = await _client
        .from(CaptureKind.product.list!.itemTable)
        .select('name')
        .eq('document_id', listId)
        .eq('is_bought', false);
    return [for (final row in rows) row['name'] as String];
  }

  PostgrestFilterBuilder<PostgrestList> _documents(
    String columns,
    CaptureKind kind,
    String userId,
    String? groupId,
  ) {
    final all =
        _client.from('documents').select(columns).eq('document_type', kind.list!.documentType);
    return groupId == null
        ? all.eq('user_id', userId).isFilter('group_id', null)
        : all.eq('group_id', groupId);
  }

  /// Whether all of [plan] is on the server: its rows are written together. Of
  /// an expense that had arrived without its shares, it writes them.
  Future<bool> isStored(EntityCapturePlan plan) async {
    if (plan.kind == CaptureKind.expense) return expenses.finish(plan);
    final rows = await _client.from(plan.kind.table).select('id').inFilter('id', plan.ids);
    return rows.length == plan.rows.length;
  }

  /// Writes [plan]. With [isRetry] an earlier attempt may have created the list.
  Future<void> store(EntityCapturePlan plan, {bool isRetry = false}) async {
    if (plan.kind == CaptureKind.expense) return expenses.store(plan);
    if (plan.kind == CaptureKind.income) return _writeOne(plan, plan.rows.single);
    final about = {
      'title': plan.list.title,
      if (plan.folder != null) 'metadata': {'folder': plan.folder},
    };
    if (plan.createsList && isRetry && await _listExists(plan)) {
      // Its title may have been changed since the attempt that got this far
      if (plan.kind.isDocument) {
        await _client
            .from('documents')
            .update({'metadata': <String, dynamic>{}, ...about}).eq('id', plan.list.id!);
      }
    } else if (plan.createsList) {
      await _client.from('documents').insert({
        'id': plan.list.id,
        'user_id': plan.groupId == null ? plan.userId : null,
        'group_id': plan.groupId,
        'document_type': plan.kind.list!.documentType,
        ...about,
      });
    }
    if (plan.kind == CaptureKind.event) {
      return _writeOne(plan, {...plan.rows.single, 'document_id': plan.list.id});
    }
    try {
      await _client.from(plan.kind.table).insert([
        for (final row in plan.rows) {...row, 'document_id': plan.list.id},
      ]);
    } on PostgrestException catch (e) {
      // An earlier attempt arrived in the meantime
      if (e.code == '23505' && await isStored(plan)) return;
      if (!await _listExists(plan)) throw const CaptureListGone();
      if (plan.kind == CaptureKind.task && e.code == '23503') throw const CaptureParentGone();
      rethrow;
    }
  }

  /// Writes the only [row] of [plan]. An earlier attempt may arrive late with the
  /// same id: what it says now counts.
  Future<void> _writeOne(EntityCapturePlan plan, Map<String, dynamic> row) async {
    final table = _client.from(plan.kind.table);
    try {
      await table.insert(row);
    } on PostgrestException catch (e) {
      if (e.code != '23505') rethrow;
      final written = await table.update(row).eq('id', row['id'] as String).select('id');
      if (written.isEmpty) rethrow;
    }
  }

  Future<void> renameTask(String id, String title) => _updateTask(id, {'title': title});

  Future<void> placeTask(CapturedTask task) =>
      _updateTask(task.id, {'parent_task_id': task.parentId, 'position': task.position});

  Future<void> _updateTask(String id, Map<String, dynamic> changes) async {
    final rows = await _client
        .from('tasks')
        .update({...changes, 'updated_at': DateTime.now().toIso8601String()})
        .eq('id', id)
        .select('id');
    // An update that is not allowed changes nothing, without an error
    if (rows.isEmpty) throw StateError('Not changed');
  }

  /// Takes back exactly what [plan] created, and its new list if nobody has put
  /// anything else in it.
  Future<void> undo(EntityCapturePlan plan) async {
    if (plan.kind == CaptureKind.expense) return expenses.undo(plan);
    final table = plan.kind.table;
    if (plan.createsList) {
      final items = await _client.from(table).select('id').eq('document_id', plan.list.id!);
      if (items.every((item) => plan.ids.contains(item['id']))) {
        // Its items go with it
        await _client.from('documents').delete().eq('id', plan.list.id!);
        if (!await _listExists(plan)) return;
        // Without its content it would be left empty
        if (plan.kind.isDocument) throw StateError('Not deleted');
      }
    }
    await _client.from(table).delete().inFilter('id', plan.ids);
    // A delete that is not allowed changes nothing, without an error
    final left = await _client.from(table).select('id').inFilter('id', plan.ids);
    if (left.isNotEmpty) throw StateError('Not deleted');
  }

  Future<bool> _listExists(EntityCapturePlan plan) async {
    final rows = await _client.from('documents').select('id').eq('id', plan.list.id!).limit(1);
    return rows.isNotEmpty;
  }
}
