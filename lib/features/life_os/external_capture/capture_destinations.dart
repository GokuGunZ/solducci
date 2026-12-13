import 'package:supabase_flutter/supabase_flutter.dart';

/// A group the user can save a seed to.
class CaptureDestination {
  final String groupId;
  final String name;
  const CaptureDestination({required this.groupId, required this.name});
}

/// The user's groups, read with the capture window's own client. Errors are
/// thrown: "no groups" and "could not tell" are different answers.
class CaptureDestinationRepository {
  final SupabaseClient _client;
  const CaptureDestinationRepository(this._client);

  Future<List<CaptureDestination>> forUser(String userId) async {
    final memberships =
        await _client.from('group_members').select('group_id').eq('user_id', userId);
    final ids = memberships.map((m) => m['group_id'] as String).toList();
    if (ids.isEmpty) return const [];
    final groups = await _client.from('groups').select('id, name').inFilter('id', ids).order('name');
    return [
      for (final group in groups)
        CaptureDestination(groupId: group['id'] as String, name: group['name'] as String),
    ];
  }

  Future<bool> isMember({required String userId, required String groupId}) async {
    final rows = await _client
        .from('group_members')
        .select('group_id')
        .eq('user_id', userId)
        .eq('group_id', groupId)
        .limit(1);
    return rows.isNotEmpty;
  }
}
