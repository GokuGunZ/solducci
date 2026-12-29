import 'package:supabase_flutter/supabase_flutter.dart';

/// The focuses of the week, the same marks the app shows as "Weekly Rail".
abstract interface class CaptureWeek {
  Future<List<String>> focusIds(String userId);
  Future<void> set({required String userId, required String entityId, required bool inWeek});
}

/// Read and written with the capture window's own client, which has no `auth`:
/// the user is given explicitly.
class SupabaseCaptureWeek implements CaptureWeek {
  final SupabaseClient _client;
  const SupabaseCaptureWeek(this._client);

  @override
  Future<List<String>> focusIds(String userId) async {
    final rows = await _client
        .from('user_entity_overlays')
        .select('entity_id')
        .eq('user_id', userId)
        .eq('is_in_weekly_rail', true);
    return [for (final row in rows) row['entity_id'] as String];
  }

  /// Only this mark changes: the other personal marks of the entity stay.
  @override
  Future<void> set({required String userId, required String entityId, required bool inWeek}) =>
      _client.from('user_entity_overlays').upsert({
        'user_id': userId,
        'entity_id': entityId,
        'is_in_weekly_rail': inWeek,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      });
}
