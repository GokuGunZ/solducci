import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:solducci/core/context/context_query_specification.dart';
import 'package:solducci/data/repositories/supabase_task_tag_repository.dart';
import 'package:solducci/models/expense_view.dart';
import 'package:solducci/models/tag.dart';
import 'package:solducci/service/context_manager.dart';
import 'package:solducci/service/tag_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _NoTagService extends Fake implements TagService {}

void main() {
  final personal = ExpenseContext.personal();
  final home = ExpenseContext.owning('g1');
  ExpenseContext view({required bool withPersonal}) => ExpenseContext.view(ExpenseView(
        id: 'v',
        name: 'V',
        groupIds: const ['g1', 'g2'],
        includePersonal: withPersonal,
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ));

  Map<String, dynamic> row(String id, String user, String? group) => {
        'id': id,
        'user_id': user,
        'group_id': group,
        'name': id,
        'created_at': '2026-01-01T00:00:00Z',
        'updated_at': '2026-01-01T00:00:00Z',
      };

  group('the tags of a context', () {
    final rows = [
      row('mine', 'me', null),
      row('theirs', 'other', null),
      row('home', 'other', 'g1'),
      row('made by me at home', 'me', 'g1'),
      row('other group', 'me', 'g3'),
    ];
    List<String> of(ExpenseContext c) =>
        tagRowsOf(rows, c, 'me').map((r) => r['id'] as String).toList();

    test('personal: only mine, not those I made for a group', () => expect(of(personal), ['mine']));
    test('group: those of every member', () => expect(of(home), ['home', 'made by me at home']));
    test('view: its groups, with personal ones only if it includes them', () {
      expect(of(view(withPersonal: false)), ['home', 'made by me at home']);
      expect(of(view(withPersonal: true)), ['mine', 'home', 'made by me at home']);
    });
  });

  test('a picker keeps the tags already on the item', () {
    final a = Tag.fromMap(row('a', 'me', 'g1')), b = Tag.fromMap(row('b', 'other', null));
    expect(tagsToOffer([a], [a, b]).map((t) => t.id), ['a', 'b']);
  });

  test('a tag remembers its group', () {
    final tag = Tag.create(userId: 'me', groupId: 'g1', name: 'Spesa');
    expect(tag.toInsertMap()['group_id'], 'g1');
    expect(tag.copyWith(name: 'x').groupId, 'g1');
    expect(tag.toUpdateMap().containsKey('group_id'), isFalse);
  });

  group('rows filtered on the owner of their document', () {
    Future<Map<String, List<String>>> query(ExpenseContext context) async {
      late Uri sent;
      final client = SupabaseClient(
        'http://localhost',
        'key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: MockClient((request) async {
          sent = request.url;
          return http.Response(jsonEncode([]), 200,
              headers: {'content-type': 'application/json'}, request: request);
        }),
      );
      await client
          .from('tasks')
          .select('*, documents!inner(user_id, group_id)')
          .filterByContext(context, currentUserId: 'me', referencedTable: 'documents');
      await client.dispose();
      return sent.queryParametersAll;
    }

    test('personal', () async {
      final q = await query(personal);
      expect(q['documents.user_id'], ['eq.me']);
      expect(q['documents.group_id'], ['is.null']);
    });
    test('group', () async => expect((await query(home))['documents.group_id'], ['eq.g1']));
    test('view with personal', () async {
      expect((await query(view(withPersonal: true)))['documents.or'],
          ['(group_id.in.(g1,g2),and(user_id.eq.me,group_id.is.null))']);
    });
  });

  test('a refused tag does not take the others off', () async {
    final sent = <String>[];
    final client = SupabaseClient(
      'http://localhost',
      'key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async {
        sent.add(request.method);
        final refused = request.method == 'POST';
        return http.Response(
          jsonEncode(refused
              ? {'message': 'new row violates row-level security policy', 'code': '42501'}
              : [{'tag_id': 'old'}]),
          refused ? 403 : 200,
          headers: {'content-type': 'application/json'},
          request: request,
        );
      }),
    );
    await expectLater(
      SupabaseTaskTagRepository(client, _NoTagService()).assignTags('task', ['new']),
      throwsA(isA<PostgrestException>()),
    );
    expect(sent, ['GET', 'POST']);
    await client.dispose();
  });
}
