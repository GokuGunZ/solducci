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
  };
  final requests = <String>[];
  bool offline = false;

  /// How many of the next inserts into this table are stored without an answer.
  final loseAnswers = <String, int>{};

  /// Runs before each request, e.g. to change something behind the client's back.
  Future<void> Function(http.Request request)? before;

  List<Map<String, dynamic>> get documents => tables['documents']!;
  List<Map<String, dynamic>> get resources => tables['resource_items']!;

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
    if (offline) throw http.ClientException('offline');
    final rows = tables[table]!;
    switch (request.method) {
      case 'POST':
        final body = jsonDecode(request.body);
        final added = [
          for (final row in body is List ? body : [body])
            {
              if (table == 'shopping_list_items') 'is_bought': false,
              ...Map<String, dynamic>.from(row as Map),
            },
        ];
        if (added.any((a) => rows.any((r) => r['id'] == a['id']))) {
          return _reply(request, {'code': '23505', 'message': 'duplicate key'}, 409);
        }
        if (table != 'documents' &&
            added.any((a) => !documents.any((d) => d['id'] == a['document_id']))) {
          return _reply(request, {'code': '42501', 'message': 'row-level security'}, 403);
        }
        rows.addAll(added);
        if ((loseAnswers[table] ?? 0) > 0) {
          loseAnswers[table] = loseAnswers[table]! - 1;
          throw http.ClientException('answer lost');
        }
        return _reply(request, null, 201);
      case 'PATCH':
        for (final row in rows.where((r) => _matches(r, request.url))) {
          row.addAll(jsonDecode(request.body) as Map<String, dynamic>);
        }
        return _reply(request, null, 204);
      case 'DELETE':
        rows.removeWhere((r) => _matches(r, request.url));
        if (table == 'documents') {
          for (final MapEntry(key: name, value: items) in tables.entries) {
            if (name == 'documents') continue;
            items.removeWhere((i) => !documents.any((d) => d['id'] == i['document_id']));
          }
        }
        return _reply(request, null, 204);
      default:
        return _reply(request, rows.where((r) => _matches(r, request.url)).toList(), 200);
    }
  }

  static http.Response _reply(http.Request request, Object? body, int status) => http.Response(
        body == null ? '' : jsonEncode(body),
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
