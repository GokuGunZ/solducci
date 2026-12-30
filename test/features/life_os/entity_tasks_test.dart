import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solducci/core/di/service_locator.dart';
import 'package:solducci/data/repositories/supabase_task_repository.dart';
import 'package:solducci/domain/repositories/task_repository.dart';
import 'package:solducci/features/life_os/data/repositories/task_service_entity_tasks.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/domain/services/meta_entities.dart';
import 'package:solducci/features/life_os/domain/services/seed_capture_service.dart';
import 'package:solducci/service/task/task_completion_service.dart';
import 'package:solducci/service/task/task_hierarchy_service.dart';
import 'package:solducci/service/task/task_tag_service.dart';
import 'package:solducci/service/task_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'support/in_memory_repos.dart';

class _Unused implements TaskHierarchyService, TaskTagService, TaskCompletionService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The `tasks` table behind the real task module.
final _rows = <Map<String, dynamic>>[];

Future<http.Response> _server(http.Request request) async {
  final query = request.url.queryParameters;
  final table = request.url.pathSegments.last;
  List<Map<String, dynamic>> found;
  if (table == 'documents') {
    found = [{'id': query['id']!.substring(3)}];
  } else if (table == 'tasks' && request.method == 'POST') {
    found = [
      for (final row in jsonDecode(request.body) as List)
        {
          ...row as Map<String, dynamic>,
          'created_at': '2026-12-29T10:00:00Z',
          'updated_at': '2026-12-29T10:00:00Z',
        },
    ];
    _rows.addAll(found);
  } else {
    bool matches(Map<String, dynamic> row, String column) {
      final filter = query[column];
      if (filter == null) return true;
      if (filter.startsWith('eq.')) return row[column] == filter.substring(3);
      return filter.contains(row[column] as String); // in.(...)
    }

    found = _rows.where((r) => matches(r, 'id') && matches(r, 'document_id')).toList();
  }
  final single = request.headers['Accept']?.contains('vnd.pgrst.object') ?? false;
  return http.Response.bytes(
    utf8.encode(jsonEncode(single ? found.single : found)),
    200,
    request: request,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(url: 'http://localhost', anonKey: 'key', httpClient: MockClient(_server));
    getIt
      ..registerSingleton<TaskRepository>(SupabaseTaskRepository())
      ..registerSingleton<TaskHierarchyService>(_Unused())
      ..registerSingleton<TaskTagService>(_Unused())
      ..registerSingleton<TaskCompletionService>(_Unused());
    TaskService().initialize();
  });

  test('a sub-task written in a capture is stored and read back under its task', () async {
    final entities = InMemoryEntities();
    entities.store['prova'] = LifeEntity(
      id: 'prova',
      userId: 'u',
      title: 'Prova collezioni',
      semanticRole: SemanticRole.project,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );
    final gateway = TaskServiceEntityTasks();
    final service = SeedCaptureService(
      entityRepository: entities,
      relationRepository: InMemoryRelations(),
      taskGateway: gateway,
    );

    // The text of docs/life_os/PROVA_TELEFONO_COLLEZIONI.md
    final result = await service.capture(const SeedDraft(
      seedId: 'seed-1',
      userId: 'u',
      title: '''
@"Prova collezioni" !idea ~esplorazione #Alta ^ven
Ricerca veloce
? Serve un indice?
= Si parte dal titolo
[ ] Scrivere il parser
  [ ] Coprire i casi limite
"https://example.com''',
    ));
    expect(result.status, SeedCaptureStatus.saved);

    // Written
    final parent = _rows.first['id'];
    expect([for (final r in _rows) (r['title'], r['parent_task_id'], r['document_id'])], [
      ('Scrivere il parser', null, 'seed-1'),
      ('Coprire i casi limite', parent, 'seed-1'),
    ]);
    // Read, by the page of the tasks and by the search
    final expected = [('Scrivere il parser', null), ('Coprire i casi limite', parent)];
    expect([for (final t in await gateway.tasksFor('seed-1')) (t.title, t.parentId)], expected);
    final all = await gateway.tasksForAll(['seed-1', 'prova']);
    expect([for (final t in all['seed-1']!) (t.title, t.parentId)], expected);
  });

  test('asTree: sub-tasks under their task, open first, nothing lost', () {
    const tasks = [
      EntityTaskItem(id: 'sub', title: '', parentId: 'done'),
      EntityTaskItem(id: 'done', title: '', isDone: true),
      EntityTaskItem(id: 'open', title: ''),
      EntityTaskItem(id: 'orphan', title: '', parentId: 'gone'),
      EntityTaskItem(id: 'l1', title: '', parentId: 'l2'),
      EntityTaskItem(id: 'l2', title: '', parentId: 'l1'),
    ];
    expect([for (final n in EntityTaskItem.asTree(tasks)) (n.task.id, n.depth)], [
      ('open', 0),
      ('orphan', 0),
      ('done', 0),
      ('sub', 1),
      ('l1', 0),
      ('l2', 1),
    ]);
  });
}
