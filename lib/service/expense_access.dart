import 'package:solducci/models/expense.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Writes on an expense that fail out loud: when its rules refuse one, the
/// database reports no error, it just changes no row.
class ExpenseAccess {
  const ExpenseAccess._();

  /// To call before touching the shares: every member may rewrite those, and
  /// they would no longer match an expense that then stays as it is.
  static void checkCanEdit(Expense stored, String? userId) {
    if (userId == null || (stored.userId != userId && stored.paidBy != userId)) {
      throw const ExpenseAccessException.edit();
    }
  }

  static Future<void> update(SupabaseClient client, Expense expense) async {
    final rows =
        await client.from('expenses').update(expense.toMap()).eq('id', expense.id).select('id');
    if (rows.isEmpty) throw const ExpenseAccessException.edit();
  }

  static Future<void> delete(SupabaseClient client, int id) async {
    final rows = await client.from('expenses').delete().eq('id', id).select('id');
    if (rows.isNotEmpty) return;
    // Already deleted, maybe from another phone: nothing left to do.
    final left = await client.from('expenses').select('id').eq('id', id);
    if (left.isNotEmpty) throw const ExpenseAccessException.delete();
  }
}

class ExpenseAccessException implements Exception {
  const ExpenseAccessException.edit()
      : message = "può modificare questa spesa solo chi l'ha inserita o pagata";
  const ExpenseAccessException.delete()
      : message = "può eliminare questa spesa solo chi l'ha inserita";

  final String message;

  @override
  String toString() => message;
}
