import 'package:solducci/features/life_os/domain/capture_kinds/capture_kind.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/entity_draft.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// The list something was meant for is no longer there.
class CaptureListGone implements Exception {
  const CaptureListGone();
}

/// Reads and writes what the capture bar creates besides seeds. Everything goes
/// through the client it is given: the bubble has its own, and never the app's
/// active context. Errors are thrown.
class EntityCaptureGateway {
  final SupabaseClient _client;
  const EntityCaptureGateway(this._client);

  /// The lists of [kind] in one destination, the last touched first.
  Future<List<CaptureList>> lists(
    CaptureKind kind, {
    required String userId,
    required String? groupId,
  }) async {
    final all =
        _client.from('documents').select('id, title').eq('document_type', kind.list!.documentType);
    final mine = groupId == null
        ? all.eq('user_id', userId).isFilter('group_id', null)
        : all.eq('group_id', groupId);
    final rows = await mine.order('updated_at', ascending: false);
    return [
      for (final row in rows) CaptureList(id: row['id'] as String, title: row['title'] as String),
    ];
  }

  /// Whether all of [plan] is on the server: its rows are written together.
  Future<bool> isStored(EntityCapturePlan plan) async {
    final rows =
        await _client.from(plan.kind.list!.itemTable).select('id').inFilter('id', plan.ids);
    return rows.length == plan.rows.length;
  }

  /// Writes [plan]. With [isRetry] an earlier attempt may have created the list.
  Future<void> store(EntityCapturePlan plan, {bool isRetry = false}) async {
    if (plan.createsList && !(isRetry && await _listExists(plan))) {
      await _client.from('documents').insert({
        'id': plan.list.id,
        'user_id': plan.groupId == null ? plan.userId : null,
        'group_id': plan.groupId,
        'document_type': plan.kind.list!.documentType,
        'title': plan.list.title,
      });
    }
    try {
      await _client.from(plan.kind.list!.itemTable).insert([
        for (final row in plan.rows) {...row, 'document_id': plan.list.id},
      ]);
    } on PostgrestException catch (e) {
      // An earlier attempt arrived in the meantime
      if (e.code == '23505' && await isStored(plan)) return;
      if (!await _listExists(plan)) throw const CaptureListGone();
      rethrow;
    }
  }

  /// Takes back exactly what [plan] created, and its new list if nobody has put
  /// anything else in it.
  Future<void> undo(EntityCapturePlan plan) async {
    final table = plan.kind.list!.itemTable;
    await _client.from(table).delete().inFilter('id', plan.ids);
    // A delete that is not allowed changes nothing, without an error
    final left = await _client.from(table).select('id').inFilter('id', plan.ids);
    if (left.isNotEmpty) throw StateError('Not deleted');
    if (!plan.createsList) return;
    final others = await _client.from(table).select('id').eq('document_id', plan.list.id!).limit(1);
    if (others.isEmpty) await _client.from('documents').delete().eq('id', plan.list.id!);
  }

  Future<bool> _listExists(EntityCapturePlan plan) async {
    final rows = await _client.from('documents').select('id').eq('id', plan.list.id!).limit(1);
    return rows.isNotEmpty;
  }
}
