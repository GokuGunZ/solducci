import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solducci/features/life_os/data/repositories/repositories.dart';
import 'package:solducci/features/life_os/data/repositories/supabase_captured_tasks.dart';
import 'package:solducci/features/life_os/domain/capture/collection_match.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/domain/services/meta_entities.dart';
import 'package:solducci/features/life_os/domain/services/seed_capture_service.dart';
import 'package:solducci/features/life_os/external_capture/capture_app.dart';
import 'package:solducci/features/life_os/external_capture/capture_controller.dart';
import 'package:solducci/features/life_os/external_capture/capture_destinations.dart';
import 'package:solducci/features/life_os/external_capture/capture_session.dart';
import 'package:solducci/features/life_os/external_capture/capture_store.dart';
import 'package:solducci/features/life_os/external_capture/fixed_infinity.dart';
import 'package:solducci/features/life_os/presentation/controllers/life_os_center_cubit.dart';
import 'package:solducci/features/life_os/presentation/widgets/dynamic_capture_bar.dart';
import 'package:solducci/features/life_os/presentation/widgets/keyboard_dock.dart';

import 'capture_kinds/fake_rest.dart';
import 'external_capture_fakes.dart';
import 'support/in_memory_repos.dart';

LifeEntity _entity(
  String id,
  String title, {
  SemanticRole role = SemanticRole.collection,
  LifecycleState state = LifecycleState.active,
}) =>
    LifeEntity(
      id: id,
      userId: 'user-1',
      title: title,
      semanticRole: role,
      lifecycleState: state,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );

EntityRelation _inside(String child, String parent) => EntityRelation(
      id: '$child-$parent',
      userId: 'user-1',
      sourceId: child,
      targetType: TargetType.entity,
      targetId: parent,
      relationType: RelationType.partOf,
      createdAt: DateTime(2026),
    );

class _User implements CaptureIdentity {
  @override
  Future<String?> currentUserId() async => 'user-1';
  @override
  CaptureSessionFailure? get lastFailure => null;
  @override
  void reset() {}
}

/// Fails as many times as asked.
class _Relations extends InMemoryRelations {
  int failures = 0;

  @override
  Future<EntityRelation> createRelation(EntityRelation relation) async {
    if (failures > 0) {
      failures--;
      throw StateError('offline');
    }
    return super.createRelation(relation);
  }
}

class _Entities extends InMemoryEntities {
  bool unreadable = false;

  @override
  Future<List<LifeEntity>> getEntities({
    String? groupId,
    List<String>? groupIds,
    bool isPersonal = false,
    SemanticRole? role,
    LifecycleState? lifecycle,
  }) async {
    if (unreadable) throw StateError('offline');
    return store.values.toList();
  }
}

/// As the keys of the bar do: typing itself puts no new lines in a single one.
Future<void> type(WidgetTester tester, String text) async {
  final field = find.byType(TextField).first;
  await tester.tap(field);
  tester.widget<TextField>(field).controller!.text = text;
  await tester.pump(const Duration(milliseconds: 400)); // the draft is saved
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('the tasks of a capture, on the server', () {
    late FakeRest rest;
    late SupabaseCapturedTasks store;
    final tree = [
      EntityTaskItem(id: 'a', title: 'Timer', dueDate: DateTime(2027, 1, 2)),
      const EntityTaskItem(id: 'b', title: 'Suono', parentId: 'a', isDone: true),
    ];

    setUp(() {
      rest = FakeRest()..addList('e', 'Tempo', type: 'life_entity');
      store = SupabaseCapturedTasks(rest.client);
    });

    test('all in one request, sub-tasks, dates and done included', () async {
      await store.storeTasks('e', tree);
      expect(rest.requests.where((r) => r == 'POST tasks'), hasLength(1));
      expect([for (final t in rest.tasks) (t['title'], t['parent_task_id'], t['status'], t['position'])], [
        ('Timer', null, 'pending', 0),
        ('Suono', 'a', 'completed', 1),
      ]);
      expect(rest.tasks.first['due_date'], startsWith('2027-01-02'));
      expect(rest.tasks.last['completed_at'], isNotNull);
    });

    test('without network nothing is stored; a lost answer is not repeated', () async {
      rest.offline = true;
      await expectLater(store.storeTasks('e', tree), throwsA(anything));
      expect(rest.tasks, isEmpty);
      rest
        ..offline = false
        ..loseAnswers['tasks'] = 1;
      await expectLater(store.storeTasks('e', tree), throwsA(anything));
      await store.storeTasks('e', tree);
      expect(rest.tasks.map((t) => t['id']), ['a', 'b']);
    });

    test('arriving while it tries again: still once', () async {
      var late = true;
      rest.before = (request) async {
        if (request.method != 'POST' || !late) return;
        late = false;
        rest.tasks.add({'id': 'a', 'document_id': 'e', 'title': 'Timer', 'status': 'pending'});
      };
      await store.storeTasks('e', const [
        EntityTaskItem(id: 'a', title: 'Timer'),
        EntityTaskItem(id: 'b', title: 'Suono', parentId: 'a'),
      ]);
      expect(rest.tasks.map((t) => t['id']), ['a', 'b']);
    });

    test('a corrected text corrects the task; one done since stays done', () async {
      await store.storeTasks('e', tree);
      rest.tasks.first['status'] = 'completed';
      await store.storeTasks('e', tree);
      expect(rest.tasks.first['status'], 'completed');
      await store.storeTasks('e', const [EntityTaskItem(id: 'b', title: 'Suoneria', parentId: 'a')]);
      expect(rest.tasks.last['title'], 'Suoneria');
      expect(rest.tasks, hasLength(2));
    });

    test('added to an entity they go after the tasks it has', () async {
      await store.storeTasks('e', tree);
      await store.storeTasks('e', const [EntityTaskItem(id: 'c', title: 'Altro')]);
      expect(rest.tasks.last['position'], 2);
    });
  });

  group('CollectionMatch', () {
    final all = [
      _entity('m', 'Moduli App'),
      _entity('old', 'Vecchi', state: LifecycleState.archived),
      _entity('p', 'Ricette', role: SemanticRole.project),
    ];
    CollectionMatch of(String name) => CollectionMatch.of(name, all);

    test('case, spaces and accents make no difference', () {
      expect(of('moduliapp').collection!.id, 'm');
      expect(of('MODULI  APP').collection!.id, 'm');
    });

    test('new names; projects and archived collections do not count', () {
      expect(of('Ricette').kind, CollectionMatchKind.creates);
      expect(of('Vecchi').kind, CollectionMatchKind.creates);
      expect(of('Ricette').options, isEmpty);
    });

    test('a similar one is proposed', () {
      expect(of('Modul app').kind, CollectionMatchKind.creates);
      expect(of('Modul app').options.single.id, 'm');
      expect(of('Moduli').options.single.id, 'm');
      expect(of('Libri').options, isEmpty);
    });

    test('same name in more places: the owner decides, else the user', () {
      final two = [_entity('a', 'Moduli'), _entity('b', 'moduli')];
      const owners = {'a': {'sol'}, 'b': {'orto'}};
      CollectionMatch at(String? owner, {bool explicit = false}) => CollectionMatch.of('Moduli', two,
          ownerId: owner, explicit: explicit, ownersOf: owners);
      expect(at('sol').collection!.id, 'a');
      expect(at(null).kind, CollectionMatchKind.ambiguous);
      expect(at('casa').kind, CollectionMatchKind.ambiguous);
      // `@Casa/Moduli` is neither of them
      expect(at('casa', explicit: true).kind, CollectionMatchKind.creates);
      expect(at('casa', explicit: true).options, two);
    });
  });

  group('new collections, stored', () {
    late _Entities entities;
    late _Relations relations;
    late SeedCaptureService service;

    setUp(() {
      entities = _Entities()..store['sol'] = _entity('sol', 'Solducci', role: SemanticRole.project);
      relations = _Relations();
      service = SeedCaptureService(entityRepository: entities, relationRepository: relations);
    });

    Future<SeedCaptureResult> store(String text,
            {bool isRetry = false, List<SeedMention> mentions = const [], String? groupId}) =>
        service.capture(
          SeedDraft(
              seedId: 'seed-1', userId: 'user-1', groupId: groupId, title: text, mentions: mentions),
          isRetry: isRetry,
        );
    List<LifeEntity> collections() => entities.store.values.where((e) => e.isCollection).toList();
    List<(String, RelationType)> from(String id) => [
          for (final r in relations.store)
            if (r.sourceId == id) (r.targetId, r.relationType),
        ];

    test('at the first level, in the context of the capture', () async {
      final result = await store('<Moduli\nTempo', groupId: 'g1');
      final created = collections().single;
      expect((created.title, created.groupId), ('Moduli', 'g1'));
      expect(result.createdCollections.single.id, created.id);
      expect(result.isStructured, isTrue, reason: 'the lists are to be read again');
      expect(from('seed-1'), [(created.id, RelationType.memberOf)]);
      expect(relations.store.single.metadata['home'], isTrue);
      expect(from(created.id), isEmpty);
    });

    test('inside its owner, written in every way', () async {
      final chip = SeedMention(
        entityId: 'sol',
        entityTitle: 'Solducci',
        role: SemanticRole.project,
        relationType: RelationType.partOf,
        isLeadingTag: true,
      );
      for (final (text, mentions) in [
        ('@Solducci/Moduli\nTempo', <SeedMention>[]),
        ('@Solducci <Moduli\nTempo', <SeedMention>[]),
        ('<Moduli\nTempo', [chip]),
      ]) {
        entities.store.removeWhere((id, _) => id != 'sol');
        relations.store.clear();
        await store(text, mentions: mentions);
        expect(from(collections().single.id), [('sol', RelationType.partOf)], reason: text);
        expect(from('seed-1'), contains((collections().single.id, RelationType.memberOf)));
      }
    });

    test('@Solducci/Moduli is not the one of another project', () async {
      entities.store['orto'] = _entity('orto', 'Orto', role: SemanticRole.project);
      entities.store['mo'] = _entity('mo', 'Moduli');
      relations.store.add(_inside('mo', 'orto'));
      await store('@Solducci/Moduli\nTempo');
      expect(collections(), hasLength(2));
      expect(from('seed-1').any((r) => r.$1 == 'mo'), isFalse);
    });

    test('an existing one is used, whatever its case and spaces', () async {
      entities.store['m'] = _entity('m', 'Moduli App');
      final result = await store('<"moduli  app"\nTempo');
      expect(collections().single.id, 'm');
      expect(result.createdCollections, isEmpty);
    });

    test('more seeds with --- make one', () async {
      final result = await store('@Solducci/Moduli\nSpese\n---\nTempo\n---\nOrto');
      expect(result.created, hasLength(3));
      final id = collections().single.id;
      expect(relations.store.where((r) => r.targetId == id), hasLength(3));
      expect(relations.store.where((r) => r.sourceId == id), hasLength(1));
    });

    test('a failure halfway: the retry makes neither a second one nor an orphan', () async {
      // The seed goes in Solducci, the collection is created, its link is lost
      relations.failures = 0;
      var links = 0;
      final failing = _FailingAt(relations, () => ++links == 2);
      service = SeedCaptureService(entityRepository: entities, relationRepository: failing);
      final first = await store('@Solducci/Moduli\nTempo\n---\nSpese');
      expect(first.isIncomplete, isTrue);
      expect(collections(), hasLength(1));
      final again = await store('@Solducci/Moduli\nTempo\n---\nSpese', isRetry: true);
      expect(again.status, SeedCaptureStatus.saved);
      final id = collections().single.id;
      expect(from(id), [('sol', RelationType.partOf)]);
      expect(relations.store.where((r) => r.targetId == id), hasLength(2));
      expect(entities.store, hasLength(4));
    });

    test('names that cannot be read are not taken for new', () async {
      entities.store['m'] = _entity('m', 'Moduli');
      entities.unreadable = true;
      expect((await store('<Moduli\nTempo')).seed, isNull);
      expect(entities.store, hasLength(2));
      entities.unreadable = false;
      await store('<Moduli\nTempo', isRetry: true);
      expect(collections().single.id, 'm');
    });

    test('nothing is created when adding to an entity, nor for @Name', () async {
      await store('@Solducci <Moduli\n?Una domanda');
      final result = await store('Tempo\ncon @Nessuno');
      expect(collections(), isEmpty);
      expect(result.unresolvedNames, ['Nessuno']);
    });

    test('the one chosen among two is the home, with its schema', () async {
      entities.store['a'] = _entity('a', 'Moduli');
      entities.store['b'] = _entity('b', 'Moduli');
      await store('Tempo', mentions: [
        const SeedMention(
          entityId: 'b',
          entityTitle: 'Moduli',
          role: SemanticRole.collection,
          relationType: RelationType.memberOf,
          isLeadingTag: true,
        ),
      ]);
      expect(from('seed-1'), [('b', RelationType.memberOf)]);
      expect(relations.store.single.metadata['home'], isTrue);
    });

    test('text corrected before the retry is not lost', () async {
      await store('Tempo\n?Prima\nnota');
      await store('Tempo\n?Prima, corretta\nnota\n=Aggiunta', isRetry: true);
      expect(entities.store['seed-1']!.blocks.map((b) => b.content),
          ['Prima, corretta', 'nota', 'Aggiunta']);
    });
  });

  group('while writing', () {
    late InMemoryRelations relations;
    late List<SeedSubmission> sent;
    setUp(() {
      relations = InMemoryRelations();
      sent = [];
    });

    final sol = _entity('sol', 'Solducci', role: SemanticRole.project);
    final orto = _entity('orto', 'Orto', role: SemanticRole.project);
    TextField field(WidgetTester tester) => tester.widget<TextField>(find.byType(TextField));
    const newChip = Key('capture_new_collection');

    Future<void> write(WidgetTester tester, String text, {List<LifeEntity>? collections}) async {
      await tester.pumpWidget(MaterialApp(
        builder: (context, child) => KeyboardDock(child: child!),
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.only(top: 40),
            child: DynamicCaptureBar(
              availableEntities: [sol, orto],
              collections: collections,
              relationRepository: relations,
              onSubmit: (s) async {
                sent.add(s);
                return true;
              },
            ),
          ),
        ),
      ));
      await type(tester, text);
      await tester.pumpAndSettle();
    }

    testWidgets('a new name says so, and its chip undoes it', (tester) async {
      await write(tester, '<Moduli\nTempo', collections: []);
      expect(find.textContaining('Nuova: Moduli', findRichText: true), findsOneWidget);
      expect(find.text('Nuovo seme in Moduli, crea la collezione Moduli'), findsOneWidget);
      await tester.tap(find.byKey(newChip));
      await tester.pumpAndSettle();
      expect(find.byKey(newChip), findsNothing);
      expect(field(tester).controller!.text, '\\<Moduli\nTempo');
    });

    testWidgets('also for @Owner/Name, where the owner stays', (tester) async {
      await write(tester, '@Solducci/Moduli\nTempo', collections: []);
      expect(find.text('Nuovo seme in Solducci › Moduli, crea la collezione Moduli in Solducci'),
          findsOneWidget);
      await tester.tap(find.byKey(newChip));
      await tester.pumpAndSettle();
      expect(field(tester).controller!.text, '@Solducci\nTempo');
    });

    testWidgets('known names, unknown lists and additions announce nothing', (tester) async {
      await write(tester, '<moduli\nTempo', collections: [_entity('m', 'Moduli')]);
      expect(find.byKey(newChip), findsNothing);
      await write(tester, '<Moduli\nTempo', collections: null);
      expect(find.byKey(newChip), findsNothing);
      await write(tester, '@Solducci <Moduli\n?Domanda', collections: []);
      expect(find.byKey(newChip), findsNothing);
    });

    testWidgets('a similar one comes first', (tester) async {
      await write(tester, '<Modulo\nTempo', collections: [_entity('m', 'Moduli')]);
      final proposal = find.byKey(const Key('capture_collection_m'));
      expect(tester.getTopLeft(proposal).dy, lessThan(tester.getTopLeft(find.byKey(newChip)).dy));
      await tester.tap(proposal);
      await tester.pumpAndSettle();
      expect(field(tester).controller!.text, 'Tempo');
      await tester.tap(find.byIcon(Icons.arrow_upward_rounded));
      await tester.pumpAndSettle();
      final home = sent.single.mentions.single;
      expect((home.entityId, home.relationType), ('m', RelationType.memberOf));
    });

    testWidgets('the same name in two places: to be chosen before sending', (tester) async {
      relations.store.add(_inside('a', 'sol'));
      relations.store.add(_inside('b', 'orto'));
      final two = [_entity('a', 'Moduli'), _entity('b', 'Moduli')];
      await write(tester, '<Moduli\nTempo', collections: two);
      expect(find.textContaining('Moduli · Solducci', findRichText: true), findsOneWidget);
      await tester.tap(find.byIcon(Icons.arrow_upward_rounded));
      await tester.pumpAndSettle();
      expect(sent, isEmpty);
      expect(field(tester).controller!.text, '<Moduli\nTempo');
      await tester.tap(find.byKey(const Key('capture_collection_b')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('capture_chosen_collection')), findsOneWidget);
      await tester.tap(find.byIcon(Icons.arrow_upward_rounded));
      await tester.pumpAndSettle();
      expect(sent.single.mentions.single.entityId, 'b');

      // With its owner there is nothing to choose
      await type(tester, '@Solducci <Moduli\nTempo');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('capture_collection_options')), findsNothing);
      await tester.tap(find.byIcon(Icons.arrow_upward_rounded));
      await tester.pumpAndSettle();
      expect(sent, hasLength(2));
      expect(sent.last.seedId, isNot(sent.first.seedId));
    });
  });

  group('from the bubble, on a client of its own', () {
    late FakeRest rest;
    late CaptureController controller;
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      FakeNative().install();
      rest = FakeRest();
    });

    Future<void> open(WidgetTester tester) async {
      tester.view
        ..physicalSize = const Size(1000, 2400)
        ..devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      controller = CaptureController(
        session: _User(),
        store: CaptureStore(),
        destinationRepository:
            FakeDestinations(const [CaptureDestination(groupId: 'g1', name: 'Casa')]),
        entityRepository: SupabaseLifeEntityRepository(supabase: rest.client),
        relationRepository: SupabaseEntityRelationRepository(supabase: rest.client),
        taskStore: SupabaseCapturedTasks(rest.client),
      );
      await tester.pumpWidget(CaptureApp(key: UniqueKey(), controller: controller));
      await controller.start();
      await tester.pumpAndSettle();
    }

    Future<void> send(WidgetTester tester) async {
      await tester.tap(find.byIcon(Icons.arrow_upward_rounded).first);
      await tester.pumpAndSettle();
    }

    const text = '<Moduli\nTempo\n[ ] Timer ^domani\n  [x] Suono\n  [ ] Luce';
    Map<String, dynamic> named(String title) =>
        rest.documents.singleWhere((d) => d['title'] == title);

    testWidgets('tasks of a personal seed are real tasks', (tester) async {
      await open(tester);
      await type(tester, text);
      await send(tester);
      final seed = named('Tempo');
      expect(seed['group_id'], isNull);
      expect([for (final t in rest.tasks) (t['title'], t['document_id'], t['status'])], [
        ('Timer', seed['id'], 'pending'),
        ('Suono', seed['id'], 'completed'),
        ('Luce', seed['id'], 'pending'),
      ]);
      expect('${seed['metadata']}', isNot(contains('Timer')), reason: 'no longer text');
      expect(find.text('Flusso del Seme'), findsOneWidget);
    });

    testWidgets('in a group, seed, tasks and collection are of the group', (tester) async {
      await open(tester);
      await controller.moveTo('g1');
      await tester.pumpAndSettle();
      await type(tester, text);
      await send(tester);
      expect(named('Tempo')['group_id'], 'g1');
      expect(named('Moduli')['group_id'], 'g1');
      expect(rest.tasks.map((t) => t['document_id']).toSet(), {named('Tempo')['id']});
      expect(controller.collections!.single.title, 'Moduli');
    });

    testWidgets('stopped halfway: the text stays, also closed and reopened, and completes once',
        (tester) async {
      rest.unreachable.add('tasks');
      await open(tester);
      await type(tester, text);
      await send(tester);
      expect(find.text(SeedCaptureResult.incompleteMessage), findsOneWidget);
      expect(tester.widget<TextField>(find.byType(TextField).first).controller!.text, text);
      expect(rest.documents, hasLength(2));

      await open(tester); // the process was killed
      expect(tester.widget<TextField>(find.byType(TextField).first).controller!.text, text);
      rest
        ..unreachable.clear()
        ..loseAnswers['tasks'] = 1;
      await send(tester);
      expect(find.text(SeedCaptureResult.incompleteMessage), findsOneWidget);
      await tester.tap(find.text('Riprova'));
      await tester.pumpAndSettle();
      expect(find.text('Flusso del Seme'), findsOneWidget);
      expect(rest.documents, hasLength(2));
      expect(rest.tasks, hasLength(3));
      expect(rest.tables['entity_relations'], hasLength(1));
      expect(controller.draft.isEmpty, isTrue);
    });

    testWidgets('the bar fixed at the bottom does the same', (tester) async {
      tester.view
        ..physicalSize = const Size(800, 1600)
        ..devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      final bridge = AppCaptureBridge();
      controller = CaptureController(
        session: _User(),
        store: CaptureStore.app(),
        destinationRepository: FakeDestinations(),
        entityRepository: SupabaseLifeEntityRepository(supabase: rest.client),
        relationRepository: SupabaseEntityRelationRepository(supabase: rest.client),
        taskStore: SupabaseCapturedTasks(rest.client),
        bridge: bridge,
      );
      final navigatorKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(MaterialApp(
        navigatorKey: navigatorKey,
        builder: (context, child) => KeyboardDock(
          child: FixedInfinityFrame(
            navigatorKey: navigatorKey,
            routeChanges: ValueNotifier(0),
            currentPath: () => '/home',
            controller: () => controller,
            bridge: bridge,
            openEntity: (_) {},
            child: child!,
          ),
        ),
        home: const Scaffold(),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('fixed_infinity_field')));
      await tester.pumpAndSettle();
      await type(tester, text);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('capture_new_collection')), findsOneWidget);
      await send(tester);
      expect(rest.tasks, hasLength(3));
      expect(named('Moduli')['metadata'], isNotNull);
    });
  });

  test('from the Center: an unfinished capture keeps its text and completes', () async {
    final rest = FakeRest()..unreachable.add('tasks');
    final entities = SupabaseLifeEntityRepository(supabase: rest.client);
    final cubit = LifeOsCenterCubit(
      entityRepository: entities,
      relationRepository: SupabaseEntityRelationRepository(supabase: rest.client),
      taskGateway: _Tasks(SupabaseCapturedTasks(rest.client)),
      currentUserId: 'user-1',
    );
    addTearDown(cubit.close);
    const text = '<Moduli\nTempo\n[ ] Timer';
    final first = await cubit.submitSeed(text, const [], seedId: 's1');
    expect(first.isDone, isFalse);
    expect(cubit.state.captureError, SeedCaptureResult.incompleteMessage);
    rest.unreachable.clear();
    final again = await cubit.submitSeed(text, const [], seedId: 's1', isRetry: true);
    expect(again.isDone, isTrue);
    expect(cubit.state.captureError, isNull);
    expect(cubit.state.collections!.single.title, 'Moduli');
    expect((rest.documents.length, rest.tasks.length), (2, 1));
  });
}

class _Tasks implements EntityTaskGateway {
  final CapturedTaskStore store;
  _Tasks(this.store);

  @override
  Future<void> storeTasks(String entityId, List<EntityTaskItem> tasks) =>
      store.storeTasks(entityId, tasks);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// [_Relations] whose writes fail when told.
class _FailingAt extends InMemoryRelations {
  final InMemoryRelations inner;
  final bool Function() fails;
  _FailingAt(this.inner, this.fails);

  @override
  List<EntityRelation> get store => inner.store;

  @override
  Future<EntityRelation> createRelation(EntityRelation relation) async {
    if (fails()) throw StateError('offline');
    return inner.createRelation(relation);
  }

  @override
  Future<List<EntityRelation>> getRelationsForSource(String sourceId) =>
      inner.getRelationsForSource(sourceId);

  @override
  Future<List<EntityRelation>> getRelationsForSources(List<String> sourceIds) =>
      inner.getRelationsForSources(sourceIds);
}
