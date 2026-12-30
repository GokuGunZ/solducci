import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:solducci/features/life_os/domain/capture/capture_reader.dart';
import 'package:solducci/features/life_os/domain/capture/capture_search.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/domain/services/meta_entities.dart';
import 'package:solducci/features/life_os/presentation/views/life_os_explorer_view.dart';
import 'package:solducci/features/life_os/presentation/widgets/keyboard_dock.dart';

import 'support/in_memory_repos.dart';

/// Wednesday 2026-12-23.
final _now = DateTime(2026, 12, 23, 18);

EntityProperty _p(String key, String label, Object value) =>
    EntityProperty(key: key, label: label, value: value);

EntityBlock _b(String id, BlockKind kind, String content, {bool answered = false}) => EntityBlock(
      id: id,
      content: content,
      position: 0,
      createdAt: DateTime(2026),
      kind: kind,
      status: kind == BlockKind.question ? (answered ? BlockStatus.answered : BlockStatus.open) : null,
    );

LifeEntity _e(
  String title,
  SemanticRole role, {
  LifecycleState state = LifecycleState.active,
  OperationMode? mode,
  List<EntityProperty> props = const [],
  List<EntityBlock> blocks = const [],
}) =>
    LifeEntity(
      id: title,
      userId: 'u',
      title: title,
      semanticRole: role,
      lifecycleState: state,
      currentMode: mode,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
      properties: props,
      blocks: blocks,
    );

EntityRelation _rel(String s, String t, RelationType type, {bool blocker = false}) => EntityRelation(
      id: '$s-$t',
      userId: 'u',
      sourceId: s,
      targetType: TargetType.entity,
      targetId: t,
      relationType: type,
      contextStatus: blocker ? ContextStatus.blocker : null,
      metadata: type == RelationType.memberOf ? const {'home': true} : const {},
      createdAt: DateTime(2026),
    );

final _entities = [
  _e('Solducci', SemanticRole.project, blocks: [_b('q0', BlockKind.question, 'Quando esce?')]),
  _e('Moduli', SemanticRole.collection),
  _e('LifeOS', SemanticRole.project, props: [
    _p('priority', 'Priorità', 'Alta'),
    _p('deadline', 'Scadenza / Orizzonte', '2027-01-31'),
    _p('progress', 'Avanzamento', 40),
  ], blocks: [
    _b('q1', BlockKind.question, 'Serve un parser?'),
    _b('q2', BlockKind.question, 'Già risolta?', answered: true),
    _b('d1', BlockKind.decision, 'Blocchi tipizzati'),
    _b('s1', BlockKind.source, 'https://example.com'),
  ]),
  _e('Tempo', SemanticRole.project, state: LifecycleState.paused, props: [_p('labels', 'Etichette', 'casa, Lavoro')]),
  _e('Vista radici', SemanticRole.idea, mode: OperationMode.exploration),
  _e('Casa al mare', SemanticRole.project, state: LifecycleState.archived),
  _e('Casale', SemanticRole.idea, mode: OperationMode.execution),
];

final _relations = [
  _rel('Moduli', 'Solducci', RelationType.partOf),
  _rel('LifeOS', 'Moduli', RelationType.memberOf),
  _rel('Tempo', 'Moduli', RelationType.memberOf),
  _rel('Vista radici', 'LifeOS', RelationType.partOf),
  _rel('Tempo', 'LifeOS', RelationType.relatesTo, blocker: true),
  _rel('Casale', 'Tempo', RelationType.relatesTo),
];

final _tasks = {
  'LifeOS': [
    EntityTaskItem(id: 't1', title: 'Scrivere il parser', dueDate: DateTime(2026, 12, 25, 9)),
    const EntityTaskItem(id: 't2', title: 'Senza data'),
    const EntityTaskItem(id: 't3', title: 'Finito', isDone: true),
  ],
};

class _FakeTasks implements EntityTaskGateway {
  int calls = 0;
  Object? error;
  Completer<void>? wait;

  @override
  Future<Map<String, List<EntityTaskItem>>> tasksForAll(List<String> entityIds) async {
    calls++;
    await wait?.future;
    if (error != null) throw error!;
    return _tasks;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  SearchQuery parse(String text) => SearchQuery.parse(text, now: _now);
  SearchResults run(String text) =>
      LifeSearch(all: _entities, relations: _relations).run(parse(text), among: _entities, tasks: _tasks);
  List<String> found(String text) => run(text).entities.map((e) => e.title).toList();
  List<String> hits(String text) => run(text).hits.map((h) => h.id).toList();

  group('SearchQuery.parse', () {
    test('text without symbols is searched as written', () {
      expect(parse('vista  radici'), const SearchQuery(words: ['vista radici']));
      expect(parse('  ').isEmpty, isTrue);
      expect(parse('perché? C# 50% a@b.com').isPlain, isTrue);
      expect(parse(r'\#Alta').words, ['#Alta']);
      expect(parse('!importante').words, ['!importante'], reason: 'unknown nature');
      expect(parse('@').isEmpty, isTrue, reason: 'just started typing');
    });

    test('symbols anywhere, with the text left over', () {
      final q = parse('parser <Moduli #InCorso, !progetto ~esecuzione %40 ^ven');
      expect(q.words, ['parser']);
      expect(q.names.single.name, 'Moduli');
      expect(q.nature, SemanticRole.project);
      expect(q.posture, OperationMode.execution);
      expect(q.minProgress, 40);
      expect(q.dueBy, DateTime(2026, 12, 25));
      expect(q.lifecycle, LifecycleState.active);
    });

    test('line symbols and commands choose what to look for', () {
      expect(parse('@Solducci ?').kinds, {CaptureLineKind.question});
      expect(parse('?parser').words, ['parser']);
      expect(parse('[ ] [x] = "').kinds, {
        CaptureLineKind.task,
        CaptureLineKind.doneTask,
        CaptureLineKind.decision,
        CaptureLineKind.source,
      });
      expect(parse('/domanda parser').kinds, {CaptureLineKind.question});
      expect(parse('"due parole" !idea').words, ['due parole']);
      expect(parse('??').isPlain, isTrue);
    });
  });

  group('LifeSearch: entities', () {
    test('spec examples', () {
      expect(found('<Moduli #InCorso'), ['LifeOS']);
      expect(found('!idea ~esplorazione'), ['Vista radici']);
    });

    test('@ is inside, at any depth, without the entity itself', () {
      expect(found('@Solducci'), ['Moduli', 'LifeOS', 'Tempo', 'Vista radici']);
      expect(found('@Solducci !progetto'), ['LifeOS', 'Tempo']);
      expect(found('@Solducci/Moduli'), ['LifeOS', 'Tempo']);
      expect(found('@Solducci @LifeOS'), ['Vista radici']);
    });

    test('@~ and @!: linked to it, blocked by it', () {
      expect(found('@~Tempo'), ['LifeOS', 'Casale']);
      expect(found('@!LifeOS'), ['Tempo']);
      expect(found('@!Tempo'), isEmpty);
    });

    test('tags: state, scale, key and value, has key, label', () {
      expect(found('#Pausa'), ['Tempo']);
      expect(found('#Alta'), ['LifeOS']);
      expect(found('#Priorità:Bassa'), isEmpty);
      expect(found('#Avanzamento:40'), ['LifeOS']);
      expect(found('#Etichette:'), ['Tempo']);
      expect(found('#lavoro'), ['Tempo']);
    });

    test('progress and deadline', () {
      expect(found('%30'), ['LifeOS']);
      expect(found('%50'), isEmpty);
      expect(found('^2027-01'), ['LifeOS']);
      expect(found('^2027-01-30'), isEmpty);
    });

    test('names: several words, while typing, unknown', () {
      expect(parse('@Vista radici').names.single.followingWords, 1);
      expect(run('@Vista radici').unknownNames, isEmpty);
      expect(found('<Mod parser'), ['LifeOS'], reason: 'written in a block');
      expect(found('<Mod vista'), isEmpty);
      expect(found('<Mod tempo'), ['Tempo'], reason: 'the rest is text');
      expect(run('<LifeOS').unknownNames, ['LifeOS'], reason: 'not a collection');
      expect(run('@Nessuno').unknownNames, ['Nessuno']);
    });

    test('words: all of them with symbols, also in blocks', () {
      expect(found('!progetto tipizzati parser'), ['LifeOS']);
      expect(found('!progetto tipizzati assente'), isEmpty);
    });

    test('loops do not hang', () {
      final looped = LifeSearch(all: _entities, relations: [
        ..._relations,
        _rel('Solducci', 'LifeOS', RelationType.partOf),
      ]);
      expect(looped.run(parse('@LifeOS'), among: _entities).entities.length, 4);
    });

    test('an ambiguous collection means all of them, unless an owner tells', () {
      LifeEntity moduli(String id) => _e('Moduli', SemanticRole.collection).copyWith(id: id);
      final all = [
        _e('A', SemanticRole.project), _e('B', SemanticRole.project),
        moduli('ma'), moduli('mb'),
        _e('x', SemanticRole.idea), _e('y', SemanticRole.idea),
      ];
      final search = LifeSearch(all: all, relations: [
        _rel('ma', 'A', RelationType.partOf),
        _rel('mb', 'B', RelationType.partOf),
        _rel('x', 'ma', RelationType.memberOf),
        _rel('y', 'mb', RelationType.memberOf),
      ]);
      List<String> ids(String q) => search.run(parse(q), among: all).entities.map((e) => e.id).toList();
      expect(ids('<Moduli'), ['x', 'y']);
      expect(ids('@A/Moduli'), ['x']);
      expect(ids('<Moduli @B'), ['y']);
    });
  });

  group('LifeSearch: inside entities', () {
    test('open questions of an entity and its subtree', () {
      expect(hits('@Solducci ?'), ['q0', 'q1']);
      expect(hits('@LifeOS ?'), ['q1']);
      expect(hits('? parser'), ['q1'], reason: 'the text is looked for in the question');
      expect(run('@Solducci ?').entities, isEmpty);
    });

    test('decisions, sources and filters on the owner', () {
      expect(hits('='), ['d1']);
      expect(hits('"'), ['s1']);
      expect(hits('? = #Alta'), ['q1', 'd1']);
      expect(hits('? #Pausa'), isEmpty);
    });

    test('tasks: open, done, due', () {
      expect(hits('[ ]'), ['t1', 't2']);
      expect(hits('[x]'), ['t3']);
      expect(hits('[ ] ^ven'), ['t1'], reason: 'due that day counts, no date does not');
      expect(hits('[ ] parser'), ['t1']);
    });
  });

  group('Explorer', () {
    late _FakeTasks tasks;

    Future<void> pump(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final entities = InMemoryEntities();
      for (final e in _entities) {
        entities.store[e.id] = e;
      }
      final router = GoRouter(routes: [
        GoRoute(
          path: '/',
          builder: (_, __) => LifeOsExplorerView(
            entityRepository: entities,
            relationRepository: InMemoryRelations()..store.addAll(_relations),
            taskGateway: tasks,
          ),
        ),
        GoRoute(
          path: '/life_os/entity/:id/meta/:kind',
          builder: (_, state) => Text(
            'aperto ${state.pathParameters['id']} ${state.pathParameters['kind']} '
            '${state.uri.queryParameters['item']}',
          ),
        ),
      ]);
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(
        routerConfig: router,
        builder: (context, child) => KeyboardDock(child: child!),
      ));
      await tester.pumpAndSettle();
    }

    Future<void> search(WidgetTester tester, String text) async {
      await tester.enterText(find.byKey(const Key('explorer_search')), text);
      await tester.pumpAndSettle();
    }

    setUp(() => tasks = _FakeTasks());

    testWidgets('filters, with the path of each result', (tester) async {
      await pump(tester);
      await search(tester, '<Moduli #InCorso');
      expect(find.text('1 risultato'), findsOneWidget);
      expect(find.text('Solducci › Moduli'), findsOneWidget);
      await search(tester, 'radici');
      expect(find.text('1 risultato'), findsOneWidget);
      expect(tasks.calls, 0);
    });

    testWidgets('questions are shown with their entity', (tester) async {
      await pump(tester);
      await search(tester, '@LifeOS ?');
      expect(find.byKey(const Key('search_hit_q1')), findsOneWidget);
      expect(find.text('Serve un parser?'), findsOneWidget);
      expect(find.text('LifeOS'), findsOneWidget);
    });

    testWidgets('a result opens among those of its entity', (tester) async {
      await pump(tester);
      for (final (query, id, kind) in [
        ('?parser', 'q1', 'questions'),
        ('=', 'd1', 'decisions'),
        ('"', 's1', 'sources'),
        ('[ ] parser', 't1', 'tasks'),
        ('[x]', 't3', 'tasks'),
      ]) {
        await search(tester, query);
        await tester.tap(find.byKey(Key('search_hit_$id')));
        await tester.pumpAndSettle();
        expect(find.text('aperto LifeOS $kind $id'), findsOneWidget);
        tester.state<NavigatorState>(find.byType(Navigator).first).pop();
        await tester.pumpAndSettle();
      }
    });

    testWidgets('archived only when asked', (tester) async {
      await pump(tester);
      await search(tester, 'Casa al');
      expect(find.text('0 risultati'), findsOneWidget);
      await search(tester, '#Archiviato');
      expect(find.text('1 risultato'), findsOneWidget);
    });

    testWidgets('tasks are read once, on demand', (tester) async {
      tasks.wait = Completer<void>();
      await pump(tester);
      await search(tester, '[ ]');
      expect(find.text('Leggo i task...'), findsOneWidget);
      tasks.wait!.complete();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('search_hit_t1')), findsOneWidget);
      expect(find.text('LifeOS · entro il 25/12/2026'), findsOneWidget);
      await search(tester, '[x]');
      expect(find.byKey(const Key('search_hit_t3')), findsOneWidget);
      expect(tasks.calls, 1);
    });

    testWidgets('a failure is told, not shown as no results', (tester) async {
      tasks.error = StateError('offline');
      await pump(tester);
      await search(tester, '[ ]');
      expect(find.textContaining('Impossibile leggere i task'), findsOneWidget);
      await search(tester, '@Nessuno');
      expect(find.text('Nessuna entità o collezione si chiama "Nessuno"'), findsOneWidget);
    });

    testWidgets('the symbol bar writes filters', (tester) async {
      await pump(tester);
      await tester.tap(find.byKey(const Key('explorer_search')));
      tester.view.viewInsets = const FakeViewPadding(bottom: 600);
      addTearDown(tester.view.reset);
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byKey(const Key('capture_symbol_bar'))).bottom,
          (tester.view.physicalSize.height - 600) / tester.view.devicePixelRatio,
          reason: 'on the keyboard, not under the search field');
      expect(find.byKey(const Key('capture_new_line')), findsNothing);
      expect(find.byKey(const Key('capture_indent')), findsNothing);
      await tester.tap(find.byKey(const Key('capture_symbol_?')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('search_hit_q0')), findsOneWidget);
    });
  });
}
