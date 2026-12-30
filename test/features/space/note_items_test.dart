import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solducci/features/space/note_draft.dart';
import 'package:solducci/features/space/note_text.dart';
import 'package:solducci/features/space/services/space_service.dart';
import 'package:solducci/features/space/views/note_detail_view.dart';
import 'package:solducci/models/dashboard_config.dart';
import 'package:solducci/models/space_items.dart';
import 'package:solducci/widgets/dashboard/context/dashboard_context_scope.dart';
import 'package:solducci/widgets/dashboard/widgets/note_stack_widget.dart';
import 'package:solducci/widgets/quick_add/simple_content_quick_add_sheet.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _doc = 'doc-1';
final _cardDef = BentoWidgetDef(id: 'w', type: 'note_stack', size: const BentoWidgetSize(2, 2));

/// The `note_items` table, answering the REST calls the app makes.
class _Table {
  final rows = <Map<String, dynamic>>[];
  final deleted = <String>[];
  int _next = 0;

  Map<String, dynamic> add(String content, {int position = 0}) {
    _next++;
    final row = <String, dynamic>{
      'id': 'row-$_next',
      'document_id': _doc,
      'content': content,
      'position': position,
      'created_at': DateTime.utc(2026, 1, 1, 0, _next).toIso8601String(),
      'updated_at': DateTime.utc(2026, 1, 1, 0, _next).toIso8601String(),
    };
    // With equal positions the database promises no order: newest first is the worst case.
    rows.insert(0, row);
    return row;
  }

  String? contentOf(String id) => rows.firstWhere((r) => r['id'] == id)['content'] as String?;

  Future<http.Response> answer(http.Request request) async {
    http.Response json(Object? body) => http.Response(jsonEncode(body), 200,
        headers: {'content-type': 'application/json; charset=utf-8'}, request: request);
    final query = request.url.queryParameters;
    if (request.url.path.endsWith('/documents')) {
      return json([
        {
          'id': _doc,
          'user_id': 'user-1',
          'document_type': 'note',
          'title': 'Spesa',
          'created_at': '2026-01-01T00:00:00Z',
          'updated_at': '2026-01-01T00:00:00Z',
        }
      ]);
    }
    if (!request.url.path.endsWith('/note_items')) return json([]);
    switch (request.method) {
      case 'POST':
        final sent = jsonDecode(request.body) as Map<String, dynamic>;
        return json(add(sent['content'] as String, position: sent['position'] as int? ?? 0));
      case 'PATCH':
        final id = query['id']!.substring(3);
        rows.firstWhere((r) => r['id'] == id).addAll(jsonDecode(request.body) as Map<String, dynamic>);
        return json([]);
      case 'DELETE':
        deleted.add(query['id']!);
        return json([]);
      default:
        final sorted = [...rows];
        final order = query['order'];
        if (order != null && order.startsWith('position')) {
          final sign = order.contains('.desc') ? -1 : 1;
          sorted.sort((a, b) => sign * (a['position'] as int).compareTo(b['position'] as int));
        }
        final limit = int.tryParse(query['limit'] ?? '');
        return json(limit == null ? sorted : sorted.take(limit).toList());
    }
  }
}

class _SignedIn extends LocalStorage {
  const _SignedIn();
  @override
  Future<void> initialize() async {}
  @override
  Future<bool> hasAccessToken() async => true;
  @override
  Future<String?> accessToken() async {
    final expires = DateTime.now().add(const Duration(days: 1)).millisecondsSinceEpoch ~/ 1000;
    String part(Map<String, dynamic> map) =>
        base64Url.encode(utf8.encode(jsonEncode(map))).replaceAll('=', '');
    return jsonEncode({
      'access_token': '${part({'alg': 'HS256', 'typ': 'JWT'})}.${part({'exp': expires, 'sub': 'user-1'})}.c2ln',
      'expires_in': 86400,
      'expires_at': expires,
      'refresh_token': 'r',
      'token_type': 'bearer',
      'user': {
        'id': 'user-1',
        'aud': 'authenticated',
        'app_metadata': <String, dynamic>{},
        'user_metadata': <String, dynamic>{},
        'created_at': '2026-01-01T00:00:00Z',
      },
    });
  }

  @override
  Future<void> removePersistedSession() async {}
  @override
  Future<void> persistSession(String persistSessionString) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Table table;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://localhost:1',
      anonKey: 'test',
      httpClient: MockClient((request) => table.answer(request)),
      authOptions: const FlutterAuthClientOptions(
          localStorage: _SignedIn(), autoRefreshToken: false, detectSessionInUri: false),
      debug: false,
    );
  });

  setUp(() => table = _Table());

  final editor = find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.hintText == 'Scrivi qui i tuoi appunti...');
  String shown(WidgetTester tester) => tester.widget<TextField>(editor).controller!.text;

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> openNote(WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(key: UniqueKey(), home: const NoteDetailView(documentId: _doc)));
    await settle(tester);
  }

  Future<void> quickAdd(WidgetTester tester, String text) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SimpleContentQuickAddForm(selectedFolderId: _doc, type: 'note', onAdded: () {}),
      ),
    ));
    await tester.enterText(find.byType(TextField), text);
    await tester.tap(find.text('Aggiungi'));
    await settle(tester);
  }

  Future<List<NoteItem>> rowsNow(WidgetTester tester) async =>
      (await tester.runAsync(() => SpaceService().getNoteItems([_doc])))![_doc]!;

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('text from the quick add is visible in the note, after what was there', (tester) async {
    table.add('latte');
    await quickAdd(tester, 'pane');
    await openNote(tester);
    expect(shown(tester), 'latte\n\npane');
    await close(tester);
  });

  // Nothing answers the live updates here: refused at once, or after about 2 s on Windows.
  testWidgets('a note stays open and editable when the live updates fail', (tester) async {
    table.add('latte');
    await openNote(tester);
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 5)));
    await settle(tester);
    expect(tester.takeException(), isNull);
    expect(shown(tester), 'latte');
    await tester.enterText(editor, 'latte intero');
    await tester.pump(const Duration(seconds: 1));
    await settle(tester);
    expect(table.contentOf('row-1'), 'latte intero');
    await close(tester);
  });

  testWidgets('editing the note keeps every row and writes only the one edited', (tester) async {
    table.add('latte');
    table.add('pane');
    await openNote(tester);
    await tester.enterText(editor, 'latte\n\npane integrale');
    await tester.pump(const Duration(seconds: 1));
    await settle(tester);
    expect(table.contentOf('row-1'), 'latte');
    expect(table.contentOf('row-2'), 'pane integrale');
    expect(table.rows, hasLength(2));
    expect(table.deleted, isEmpty);
    await close(tester);
  });

  testWidgets('text added while the note is being edited joins it', (tester) async {
    table.add('latte');
    await openNote(tester);
    final draft = NoteDraft(_doc, items: await rowsNow(tester));
    draft.text = 'latte fresco';
    await tester.runAsync(() => SpaceService().addNoteText(_doc, 'pane'));
    draft.receive(await rowsNow(tester));
    expect(draft.text, 'latte fresco\n\npane');
    await tester.runAsync(draft.save);
    expect(table.contentOf('row-1'), 'latte fresco');
    expect(table.contentOf('row-2'), 'pane');
    await close(tester);
  });

  testWidgets('the dashboard card shows and edits every row', (tester) async {
    table.add('latte');
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: DashboardContextScope(
          tabContext: ExpenseContext.personal(),
          child: SizedBox(width: 400, height: 400, child: NoteStackWidget(def: _cardDef)),
        ),
      ),
    ));
    await settle(tester);
    await tester.runAsync(() => SpaceService().addNoteText(_doc, 'pane'));
    await settle(tester);
    await tester.tap(find.text('latte\n\npane'));
    await settle(tester);
    await tester.enterText(editor, 'latte\n\npane integrale');
    await tester.pump(const Duration(seconds: 1));
    await settle(tester);
    expect(table.contentOf('row-1'), 'latte');
    expect(table.contentOf('row-2'), 'pane integrale');
    expect(table.rows, hasLength(2));
    await close(tester);
  });

  testWidgets('two saves in a row on an empty note create one row', (tester) async {
    await tester.runAsync(() async {
      final draft = NoteDraft(_doc);
      await draft.save();
      expect(draft.isSaving, isFalse);
      draft.text = 'lat';
      final first = draft.save();
      draft.text = 'latte';
      await Future.wait([first, draft.save()]);
    });
    expect(table.rows.map((r) => r['content']), ['latte']);
  });

  group('editNoteItems', () {
    List<NoteItem> items(List<String> contents) => [
          for (final (i, content) in contents.indexed)
            NoteItem(
                id: '$i',
                documentId: _doc,
                content: content,
                position: 0,
                createdAt: DateTime.utc(2026),
                updatedAt: DateTime.utc(2026)),
        ];
    List<String> edit(List<String> contents, String text) =>
        editNoteItems(items(contents), text).map((i) => i.content).toList();

    test('changes only the rows touched', () {
      expect(edit(['a', 'b', 'c'], 'a\n\nbx\n\nc'), ['a', 'bx', 'c']);
      expect(edit(['a', 'b'], 'ax\n\nb'), ['ax', 'b']);
      expect(edit(['a', 'b'], 'a\nb'), ['a\nb', '']);
      expect(edit(['a', 'b', 'c'], 'a\n\n\n\nc'), ['a', '', 'c']);
      expect(edit(['a', '', 'b'], 'a\n\nbx'), ['a', '', 'bx']);
      expect(edit(['', ''], 'x'), ['x', '']);
      expect(edit(['a', 'b'], ''), ['', '']);
    });

    test('never loses text, whatever the edit', () {
      final random = Random(1);
      String any(int max) =>
          List.generate(random.nextInt(max), (_) => 'ab\n'[random.nextInt(3)]).join();
      String words(String text) => text.replaceAll('\n', '');
      for (var i = 0; i < 20000; i++) {
        final rows = items(List.generate(1 + random.nextInt(4), (_) => any(5)));
        final before = noteText(rows);
        final from = random.nextInt(before.length + 1);
        final to = from + random.nextInt(before.length - from + 1);
        final text = before.replaceRange(from, to, any(6));
        final after = editNoteItems(rows, text);
        expect(after.map((r) => r.id), rows.map((r) => r.id));
        expect(words(noteText(after)), words(text), reason: '$before -> $text');
      }
    });
  });
}
