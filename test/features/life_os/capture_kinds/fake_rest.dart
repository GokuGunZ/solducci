import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// The tables behind the capture, answering like the server's REST interface:
/// unique ids, items only in lists that exist, all the rows of an insert or none.
class FakeRest {
  final tables = <String, List<Map<String, dynamic>>>{
    'documents': [],
    'resource_items': [],
    'shopping_list_items': [],
    'asterisk_items': [],
    'note_items': [],
    'tasks': [],
    'time_scenarios': [],
    'incomes': [],
    'expenses': [],
    'expense_splits': [],
    'wallets': [],
    'group_members': [],
    'profiles': [],
    'entity_relations': [],
  };

  /// Before its migration the server does not know `expenses.capture_id`.
  bool knowsCaptureId = true;
  int _lastExpense = 0;
  final requests = <String>[];
  bool offline = false;
  bool refuseSplits = false;

  /// Tables that cannot be reached, while the others can.
  final unreachable = <String>{};

  /// How many of the next inserts into this table are stored without an answer.
  final loseAnswers = <String, int>{};

  /// Runs before each request, e.g. to change something behind the client's back.
  Future<void> Function(http.Request request)? before;

  List<Map<String, dynamic>> get documents => tables['documents']!;
  List<Map<String, dynamic>> get resources => tables['resource_items']!;
  List<Map<String, dynamic>> get tasks => tables['tasks']!;
  List<Map<String, dynamic>> get events => tables['time_scenarios']!;
  List<Map<String, dynamic>> get incomes => tables['incomes']!;
  List<Map<String, dynamic>> get expenses => tables['expenses']!;
  List<Map<String, dynamic>> get splits => tables['expense_splits']!;

  void addWallet(String id, String name, {String? group}) => tables['wallets']!.add({
        'id': id,
        'name': name,
        'is_default': true,
        'is_archived': false,
        'user_id': group == null ? 'user-1' : null,
        'group_id': group,
      });

  void addMembers(String group, Map<String, String> names) {
    for (final MapEntry(key: id, value: name) in names.entries) {
      tables['group_members']!.add({'group_id': group, 'user_id': id});
      tables['profiles']!.add({'id': id, 'nickname': name, 'email': null});
    }
  }

  void addList(
    String id,
    String title, {
    String type = 'resource_list',
    String? user = 'user-1',
    String? group,
    String? folder,
  }) =>
      documents.add({
        'id': id,
        'title': title,
        'document_type': type,
        'metadata': {if (folder != null) 'folder': folder},
        'user_id': group == null ? user : null,
        'group_id': group,
      });

  late final client = SupabaseClient(
    'http://demo.example.test',
    'anon',
    accessToken: () async => 'T',
    authOptions: const AuthClientOptions(autoRefreshToken: false),
    httpClient: MockClient(_answer),
  );

  Future<http.Response> _answer(http.Request request) async {
    await before?.call(request);
    final table = request.url.pathSegments.last;
    requests.add('${request.method} $table');
    if (offline || unreachable.contains(table)) throw http.ClientException('offline');
    final rows = tables[table]!;
    if (table == 'expenses' && !knowsCaptureId) {
      final column = request.method == 'POST'
          ? request.body.contains('capture_id')
          : '${request.url}'.contains('capture_id');
      if (column) {
        return _reply(
            request,
            {
              'code': request.method == 'POST' ? 'PGRST204' : '42703',
              'message': "Could not find the 'capture_id' column of 'expenses'",
            },
            400);
      }
    }
    switch (request.method) {
      case 'POST':
        final body = jsonDecode(request.body);
        final added = [
          for (final row in body is List ? body : [body])
            {
              if (table == 'shopping_list_items') 'is_bought': false,
              if (table == 'documents') ...{
                'created_at': '2026-12-30T10:00:00Z',
                'updated_at': '2026-12-30T10:00:00Z',
              },
              if (table == 'entity_relations') 'id': 'r${rows.length}',
              ...Map<String, dynamic>.from(row as Map),
            },
        ];
        if (table == 'expenses') {
          if (added.any((a) => rows.any((r) => r['capture_id'] == a['capture_id']))) {
            return _reply(request, {'code': '23505', 'message': 'duplicate key'}, 409);
          }
          for (final row in added) {
            row['id'] = ++_lastExpense;
          }
        } else if (table == 'expense_splits') {
          if (refuseSplits || added.any((a) => !expenses.any((e) => e['id'] == a['expense_id']))) {
            return _reply(request, {'code': '42501', 'message': 'row-level security'}, 403);
          }
        } else if (added.any((a) => rows.any((r) => r['id'] == a['id']))) {
          return _reply(request, {'code': '23505', 'message': 'duplicate key'}, 409);
        }
        if (added.first.containsKey('document_id') &&
            added.any((a) => !documents.any((d) => d['id'] == a['document_id']))) {
          return _reply(request, {'code': '42501', 'message': 'row-level security'}, 403);
        }
        final parents = {
          for (final row in [...rows, ...added]) row['id']
        };
        if (table == 'tasks' &&
            added.any(
                (a) => a['parent_task_id'] != null && !parents.contains(a['parent_task_id']))) {
          return _reply(request, {'code': '23503', 'message': 'foreign key'}, 409);
        }
        rows.addAll(added);
        if ((loseAnswers[table] ?? 0) > 0) {
          loseAnswers[table] = loseAnswers[table]! - 1;
          throw http.ClientException('answer lost');
        }
        return _reply(request, added, 201);
      case 'PATCH':
        final changed = rows.where((r) => _matches(r, request.url)).toList();
        for (final row in changed) {
          row.addAll(jsonDecode(request.body) as Map<String, dynamic>);
        }
        return request.url.queryParameters.containsKey('select')
            ? _reply(request, changed, 200)
            : _reply(request, null, 204);
      case 'DELETE':
        rows.removeWhere((r) => _matches(r, request.url));
        if (table == 'expenses') {
          splits.removeWhere((s) => !expenses.any((e) => e['id'] == s['expense_id']));
        }
        if (table == 'documents') {
          for (final MapEntry(key: name, value: items) in tables.entries) {
            if (!name.endsWith('_items') && !const {'tasks', 'time_scenarios'}.contains(name)) {
              continue;
            }
            items.removeWhere((i) => !documents.any((d) => d['id'] == i['document_id']));
          }
        }
        // What was inside a task goes with it
        bool orphan(Map<String, dynamic> t) =>
            t['parent_task_id'] != null && !tasks.any((p) => p['id'] == t['parent_task_id']);
        while (tasks.any(orphan)) {
          tasks.removeWhere(orphan);
        }
        return _reply(request, null, 204);
      default:
        return _reply(request, rows.where((r) => _matches(r, request.url)).toList(), 200);
    }
  }

  static http.Response _reply(http.Request request, Object? body, int status) => http.Response(
        body == null
            ? ''
            : jsonEncode(
                body is List && (request.headers['Accept'] ?? '').contains('vnd.pgrst.object')
                    ? body.single
                    : body),
        status,
        request: request,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );

  static bool _matches(Map<String, dynamic> row, Uri url) {
    for (final MapEntry(key: column, value: filter) in url.queryParameters.entries) {
      if (const {'select', 'order', 'limit'}.contains(column)) continue;
      final value = '${row[column]}';
      final ok = switch (filter) {
        'is.null' => row[column] == null,
        _ when filter.startsWith('eq.') => value == filter.substring(3),
        _ when filter.startsWith('in.(') =>
          filter.substring(4, filter.length - 1).replaceAll('"', '').split(',').contains(value),
        _ => throw UnsupportedError('$column=$filter'),
      };
      if (!ok) return false;
    }
    return true;
  }
}
