import 'package:flutter/foundation.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/entity_draft.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/expense_choices.dart';
import 'package:solducci/models/expense_form.dart';
import 'package:solducci/models/income_category.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// The database does not have yet what keeps an expense from being stored
/// twice: nothing has been stored.
class ExpenseCaptureUnavailable implements Exception {
  const ExpenseCaptureUnavailable();
}

/// The shares were refused, e.g. because someone has left the group. Nothing of
/// the expense is left behind.
class ExpenseSharesRefused implements Exception {
  const ExpenseSharesRefused();
}

/// Reads and writes expenses for the capture bar. The server numbers them, so
/// `capture_id` is what tells whether one has already arrived.
class ExpenseCaptureGateway {
  static const _history = 200;

  final SupabaseClient _client;
  const ExpenseCaptureGateway(this._client);

  /// What cannot be read is left null: only the members are indispensable.
  Future<ExpenseSurroundings> surroundings({
    required String userId,
    required String? groupId,
  }) async {
    final (wallets, members, categories) = await (
      _orNull(_wallets(userId, groupId)),
      groupId == null ? Future.value(const <CaptureMember>[]) : _orNull(_members(groupId)),
      _orNull(_categories(userId, groupId)),
    ).wait;
    return ExpenseSurroundings(
      wallets: wallets,
      members: members,
      categories: categories ?? const {},
    );
  }

  /// The same for an income, which is divided between nobody.
  Future<ExpenseSurroundings> incomeSurroundings({
    required String userId,
    required String? groupId,
  }) async {
    final (wallets, categories) = await (
      _orNull(_wallets(userId, groupId)),
      _orNull(_incomeCategories(userId, groupId)),
    ).wait;
    return ExpenseSurroundings(
      wallets: wallets,
      members: const [],
      incomeCategories: categories ?? const {},
    );
  }

  static Future<T?> _orNull<T>(Future<T> reading) async {
    try {
      return await reading;
    } catch (_) {
      return null;
    }
  }

  Future<List<CaptureWallet>> _wallets(String userId, String? groupId) async {
    final all = _client.from('wallets').select('id, name, is_default').eq('is_archived', false);
    final rows = await _placed(all, userId, groupId)
        .order('is_default', ascending: false)
        .order('created_at', ascending: true);
    return [
      for (final row in rows)
        CaptureWallet(
          id: row['id'] as String,
          name: row['name'] as String? ?? 'Senza nome',
          isDefault: row['is_default'] == true,
        ),
    ];
  }

  Future<List<CaptureMember>> _members(String groupId) async {
    final rows = await _client
        .from('group_members')
        .select('user_id')
        .eq('group_id', groupId)
        .order('joined_at', ascending: true);
    final ids = [for (final row in rows) row['user_id'] as String];
    if (ids.isEmpty) throw StateError('A group without members');
    final profiles = {
      for (final row
          in await _client.from('profiles').select('id, nickname, email').inFilter('id', ids))
        row['id'] as String: row,
    };
    return [
      for (final id in ids) CaptureMember(id: id, name: _name(profiles[id])),
    ];
  }

  static String _name(Map<String, dynamic>? profile) {
    final nickname = (profile?['nickname'] as String?)?.trim() ?? '';
    if (nickname.isNotEmpty) return nickname;
    final email = (profile?['email'] as String?)?.split('@').first ?? '';
    return email.isNotEmpty ? email : 'Membro';
  }

  Future<Map<String, Tipologia>> _categories(String userId, String? groupId) async {
    final rows =
        await _placed(_client.from('expenses').select('description, type'), userId, groupId)
            .order('date', ascending: false)
            .limit(_history);
    final categories = <String, Tipologia>{};
    for (final row in rows) {
      final type = Tipologia.values
          .where((t) => t.name == row['type'] || t.label == row['type'])
          .firstOrNull;
      // An investment needs more than this bar asks
      if (type == null || type == Tipologia.investimento) continue;
      categories.putIfAbsent(
          ExpenseSurroundings.key(row['description'] as String? ?? ''), () => type);
    }
    return categories;
  }

  Future<Map<String, IncomeCategory>> _incomeCategories(String userId, String? groupId) async {
    final rows =
        await _placed(_client.from('incomes').select('description, category'), userId, groupId)
            .order('date', ascending: false)
            .limit(_history);
    final categories = <String, IncomeCategory>{};
    for (final row in rows) {
      final category = IncomeCategory.values.where((c) => c.dbValue == row['category']).firstOrNull;
      if (category == null) continue;
      categories.putIfAbsent(
          ExpenseSurroundings.key(row['description'] as String? ?? ''), () => category);
    }
    return categories;
  }

  static PostgrestFilterBuilder<PostgrestList> _placed(
    PostgrestFilterBuilder<PostgrestList> query,
    String userId,
    String? groupId,
  ) =>
      groupId == null
          ? query.eq('user_id', userId).isFilter('group_id', null)
          : query.eq('group_id', groupId);

  /// The number the server gave to it, null when it is not there.
  Future<int?> idOf(EntityCapturePlan plan) async => (await _find(plan))?['id'] as int?;

  Future<Map<String, dynamic>?> _find(EntityCapturePlan plan) async {
    try {
      final rows = await _client
          .from('expenses')
          .select('id, ${_compared.join(', ')}')
          .eq('capture_id', plan.ids.single)
          .limit(1);
      return rows.firstOrNull;
    } on PostgrestException catch (e) {
      throw _translated(e);
    }
  }

  static const _compared = [
    'group_id', 'description', 'amount', 'type', 'paid_by', 'split_type', 'split_data', //
    'wallet_id',
  ];

  /// Whether [found] says what [plan] says. An attempt given up for lost can
  /// still arrive after the text was changed.
  static bool _isSame(Map<String, dynamic> found, EntityCapturePlan plan) {
    final row = plan.rows.single;
    return _compared.every((c) =>
        c == 'split_data' ? mapEquals(found[c] as Map?, row[c] as Map?) : found[c] == row[c]);
  }

  /// Whether the expense had arrived. If its shares had not, writes them now.
  Future<bool> finish(EntityCapturePlan plan) async {
    final found = await _find(plan);
    if (found == null) return false;
    final id = found['id'] as int;
    if (plan.splits.isEmpty || await _hasShares(id)) return true;
    if (!_isSame(found, plan)) {
      // These shares are not of that amount
      await undo(plan);
      return false;
    }
    await _storeShares(id, plan);
    return true;
  }

  Future<void> store(EntityCapturePlan plan) async {
    try {
      await _storeShares(await _insert(plan), plan);
    } on PostgrestException catch (e) {
      if (e.code != '23505') throw _translated(e);
      // An earlier attempt has arrived in the meantime
      final found = await _find(plan);
      if (found == null) rethrow;
      if (_isSame(found, plan)) {
        final id = found['id'] as int;
        if (!await _hasShares(id)) await _storeShares(id, plan);
        return;
      }
      await undo(plan);
      await _storeShares(await _insert(plan), plan);
    }
  }

  Future<int> _insert(EntityCapturePlan plan) async {
    final row = {...plan.rows.single};
    row['capture_id'] = row.remove('id');
    final rows = await _client.from('expenses').insert(row).select('id');
    return rows.single['id'] as int;
  }

  Future<bool> _hasShares(int id) async =>
      (await _client.from('expense_splits').select('expense_id').eq('expense_id', id).limit(1))
          .isNotEmpty;

  Future<void> _storeShares(int id, EntityCapturePlan plan) async {
    if (plan.splits.isEmpty) return;
    try {
      await _client.from('expense_splits').insert([
        for (final split in plan.splits) {...split, 'expense_id': id},
      ]);
    } on PostgrestException {
      // The server said no, and would again: better nothing than half of it
      await undo(plan);
      throw const ExpenseSharesRefused();
    }
  }

  /// Its shares go with it.
  Future<void> undo(EntityCapturePlan plan) async {
    await _client.from('expenses').delete().eq('capture_id', plan.ids.single);
    // A delete that is not allowed changes nothing, without an error
    if (await idOf(plan) != null) throw StateError('Not deleted');
  }

  /// `capture_id` is unknown to the table, or to the interface in front of it.
  static Exception _translated(PostgrestException e) =>
      (e.code == '42703' || e.code == 'PGRST204') && e.message.contains('capture_id')
          ? const ExpenseCaptureUnavailable()
          : e;
}
