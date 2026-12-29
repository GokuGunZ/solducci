import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:solducci/service/context_manager.dart';

/// Extension on [PostgrestFilterBuilder] to automatically apply systematic
/// context filtering (Personal, Group, or View) to database queries.
extension ContextQueryFilter<T> on PostgrestFilterBuilder<T> {
  /// Filters records according to the active [ExpenseContext].
  ///
  /// - **Personal Context**: matches `user_id = currentUserId` AND `group_id IS NULL`.
  /// - **Group Context**: matches `group_id = context.groupId`.
  /// - **View Context**: matches `group_id IN (context.groupIds)`, optionally with
  ///   personal records if `context.includesPersonal` is true.
  ///
  /// [referencedTable] filters on the owner of a joined table instead, e.g. rows of
  /// a document: `.select('*, documents!inner(user_id, group_id)')`.
  PostgrestFilterBuilder<T> filterByContext(
    ExpenseContext context, {
    String? currentUserId,
    String? referencedTable,
  }) {
    final prefix = referencedTable == null ? '' : '$referencedTable.';
    final userColumn = '${prefix}user_id';
    final groupColumn = '${prefix}group_id';
    final uid = currentUserId ?? Supabase.instance.client.auth.currentUser?.id;

    if (context.isPersonal) {
      if (uid != null) {
        return eq(userColumn, uid).isFilter(groupColumn, null);
      }
      return isFilter(groupColumn, null);
    } else if (context.isGroup) {
      final gid = context.groupId;
      if (gid != null) {
        return eq(groupColumn, gid);
      }
      return this;
    } else if (context.isView) {
      if (context.groupIds.isEmpty) {
        if (context.includesPersonal && uid != null) {
          return eq(userColumn, uid).isFilter(groupColumn, null);
        }
        // Empty view filter fallback
        return eq('id', '00000000-0000-0000-0000-000000000000');
      }

      if (context.includesPersonal && uid != null) {
        final groupList = context.groupIds.join(',');
        return or('group_id.in.($groupList),and(user_id.eq.$uid,group_id.is.null)',
            referencedTable: referencedTable);
      } else {
        return inFilter(groupColumn, context.groupIds);
      }
    }

    return this;
  }
}
