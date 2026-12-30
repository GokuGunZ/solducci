import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/domain/services/meta_entities.dart';
import 'package:solducci/features/life_os/domain/services/seed_capture_service.dart';
import 'package:solducci/features/life_os/external_capture/capture_bridge.dart';
import 'package:solducci/features/life_os/external_capture/capture_controller.dart';
import 'package:solducci/features/life_os/external_capture/capture_session.dart';
import 'package:solducci/features/life_os/external_capture/capture_store.dart';
import 'package:solducci/features/life_os/external_capture/captured_route.dart';
import 'package:solducci/features/life_os/external_capture/fixed_infinity.dart';
import 'package:solducci/features/life_os/presentation/widgets/chained_capture_overlay.dart';
import 'package:solducci/features/life_os/presentation/widgets/keyboard_dock.dart';
import 'package:solducci/features/life_os/presentation/widgets/life_os_symbol.dart';
import 'package:solducci/features/life_os/presentation/widgets/meta_item.dart';

import 'external_capture_fakes.dart';
import 'support/in_memory_repos.dart';

class _Entities extends InMemoryEntities {
  bool offline = false;

  @override
  Future<LifeEntity> createEntity(LifeEntity entity) async =>
      offline ? throw StateError('offline') : await super.createEntity(entity);

  @override
  Future<LifeEntity> updateEntity(LifeEntity entity) async =>
      offline ? throw StateError('offline') : await super.updateEntity(entity);
}

class _Tasks implements CapturedTaskStore, EntityTaskReader {
  final Map<String, List<EntityTaskItem>> byEntity = {};

  @override
  Future<void> storeTasks(String entityId, List<EntityTaskItem> tasks) async =>
      byEntity.putIfAbsent(entityId, () => []).addAll(tasks);

  @override
  Future<Map<String, List<EntityTaskItem>>> tasksForAll(List<String> entityIds) async => {
        for (final id in entityIds)
          if (byEntity[id] case final tasks?) id: tasks,
      };
}

class _User implements CaptureIdentity {
  @override
  Future<String?> currentUserId() async => 'user-1';

  @override
  CaptureSessionFailure? get lastFailure => null;

  @override
  void reset() {}
}

const _id = '00000000-0000-4000-8000-000000000001';
const _other = '00000000-0000-4000-8000-000000000002';

const _everything = '!progetto ~esecuzione %40 <Viaggi\n'
    'Viaggio #Importante #estate ^2027-06-15\n'
    'Una riga qualsiasi\n'
    '?Quando partiamo\n'
    '?Quanto costa\n  Circa 800 euro\n'
    '=Andiamo in due\n'
    '"Guida Routard\n'
    '[ ] Prenotare ^2027-02-01\n  [x] Scegliere la cabina\n'
    'Tappe\n  Atene';

void main() {
  late _Entities entities;
  late InMemoryRelations relations;
  late _Tasks tasks;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    entities = _Entities();
    relations = InMemoryRelations();
    tasks = _Tasks();
  });

  Future<SeedCaptureResult> capture(String text, {String id = _id}) => SeedCaptureService(
        entityRepository: entities,
        relationRepository: relations,
        taskGateway: tasks,
      ).capture(SeedDraft(seedId: id, userId: 'user-1', title: text));

  final composer = find.byType(TextField);
  final open = find.byKey(const Key('flow_open'));
  final existing = find.byKey(const Key('entity_existing_$_id'));
  final notOpened = find.byKey(const Key('flow_not_opened'));

  Future<void> write(WidgetTester tester, String text) async {
    tester.widget<TextField>(composer.last).controller!.text = text;
    await tester.pumpAndSettle();
  }

  Future<void> think(WidgetTester tester, String text) async {
    await write(tester, text);
    await tester.tap(find.byIcon(Icons.arrow_upward_rounded));
    await tester.pumpAndSettle();
  }

  void size(WidgetTester tester, Size size) {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  /// The app, with the overlay over its home; what is opened, by address.
  Future<List<String>> app(
    WidgetTester tester,
    SeedCaptureResult result, {
    Size screen = const Size(412, 1600),
    VoidCallback? onReturned,
    List<SeedMention> mentions = const [],
    bool continuing = false,
  }) async {
    size(tester, screen);
    final opened = <String>[];
    Widget page(BuildContext context, GoRouterState state) {
      if (opened.lastOrNull != state.uri.toString()) opened.add(state.uri.toString());
      return Scaffold(body: Text('Pagina ${state.pathParameters['id']}'));
    }

    var shown = true;
    final router = GoRouter(routes: [
      GoRoute(
        path: '/',
        builder: (_, __) => Scaffold(
          body: StatefulBuilder(
            builder: (_, setState) => !shown
                ? const Text('Casa')
                : ChainedCaptureOverlay(
                    initialSeed: result.seed!,
                    captured: continuing ? null : result,
                    continuing: continuing,
                    initialMentions: mentions,
                    entityRepository: entities,
                    relationRepository: relations,
                    taskStore: tasks,
                    collections: const [],
                    onReturned: onReturned,
                    onDismiss: () => setState(() => shown = false),
                  ),
          ),
        ),
      ),
      GoRoute(path: '/life_os/entity/:id', builder: page),
      GoRoute(path: '/life_os/entity/:id/meta/:kind', builder: page),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(
      builder: (_, child) => KeyboardDock(child: child!),
      routerConfig: router,
    ));
    await tester.pumpAndSettle();
    return opened;
  }

  Finder contentsOf(String id) => find.byKey(Key('entity_contents_$id'));

  Finder chip(LifeOsSymbol symbol, String text) =>
      find.byWidgetPredicate((w) => w is SymbolChip && w.symbol == symbol && w.text.trim() == text);

  group('what was captured is drawn as in the rest of the app', () {
    testWidgets('a new seed with every kind of thing', (tester) async {
      final result = await capture(_everything);
      await app(tester, result);
      final inside = contentsOf(_id);

      expect(chip(LifeOsSymbol.nature, 'Progetto'), findsOneWidget);
      expect(chip(LifeOsSymbol.posture, 'Esecuzione'), findsOneWidget);
      expect(chip(LifeOsSymbol.collection, 'Viaggi'), findsOneWidget);
      expect(chip(LifeOsSymbol.property, 'Priorità: Importante'), findsOneWidget);
      expect(chip(LifeOsSymbol.property, 'estate'), findsOneWidget);
      expect(chip(LifeOsSymbol.progress, '40'), findsOneWidget);
      expect(chip(LifeOsSymbol.date, 'entro il 15/6/2027'), findsOneWidget);

      Finder row(String text) => find.ancestor(
            of: find.descendant(of: inside, matching: find.text(text)),
            matching: find.byWidgetPredicate(
              (w) => w.key is ValueKey<String> &&
                  (w.key! as ValueKey<String>).value.startsWith('entity_item_'),
            ),
          );
      SymbolBadge badge(String text) => tester.widget(
          find.descendant(of: row(text), matching: find.byType(SymbolBadge)));
      expect(badge('Quando partiamo').symbol, LifeOsSymbol.question);
      expect(badge('Andiamo in due').symbol, LifeOsSymbol.decision);
      expect(badge('Guida Routard').symbol, LifeOsSymbol.source);
      expect(badge('Prenotare').symbol, LifeOsSymbol.task);
      expect(badge('Scegliere la cabina').glyph, '[x]');
      expect(
        find.descendant(of: row('Una riga qualsiasi'), matching: find.byType(SymbolBadge)),
        findsNothing,
      );

      // The answer under its question, the sub-task further in, the date, the line through
      expect(
        find.descendant(
          of: row('Quanto costa'),
          matching: find.byIcon(Icons.subdirectory_arrow_right_rounded),
        ),
        findsOneWidget,
      );
      expect(find.descendant(of: row('Quanto costa'), matching: find.text('Circa 800 euro')),
          findsOneWidget);
      expect(
        tester.getTopLeft(row('Scegliere la cabina')).dx - tester.getTopLeft(row('Prenotare')).dx,
        moreOrLessEquals(MetaTaskText.indentOf(1)),
      );
      expect(find.text('entro il 1/2/2027', findRichText: true), findsOneWidget);
      expect(
        tester.widget<Text>(find.text('Scegliere la cabina')).style!.decoration,
        TextDecoration.lineThrough,
      );

      // No symbol left in the words
      for (final text in tester.widgetList<Text>(find.descendant(of: inside, matching: find.byType(Text)))) {
        final data = text.data;
        if (data == null || LifeOsSymbol.values.any((s) => s.glyph == data) || data == '[x]') continue;
        expect(data, isNot(matches(RegExp(r'^(\?|=|"|\[[ x]\])'))), reason: data);
      }

      // Those written as children are thoughts of the flow, not lines
      expect(find.byKey(ValueKey('thought_${result.created[1].id}')), findsOneWidget);
      expect(find.text('Atene'), findsOneWidget);
    });

    testWidgets('a thought and an addition made later', (tester) async {
      await app(tester, await capture('Viaggio'));
      expect(contentsOf(_id), findsNothing, reason: 'a title only needs nothing more');

      await think(tester, '!idea Scooter #Alta\n?Serve la patente\n[ ] Chiedere ^2027-03-01');
      final thought = entities.store.values.singleWhere((e) => e.title == 'Scooter').id;
      for (final text in ['Serve la patente', 'Chiedere']) {
        expect(find.descendant(of: contentsOf(thought), matching: find.text(text)), findsOneWidget);
      }
      expect(chip(LifeOsSymbol.nature, 'Idea'), findsOneWidget);
      expect(chip(LifeOsSymbol.property, 'Priorità: Alta'), findsOneWidget);

      await think(tester, '?Chi guarda il gatto\n[ ] Valigia');
      for (final text in ['Chi guarda il gatto', 'Valigia']) {
        expect(find.descendant(of: contentsOf(_id), matching: find.text(text)), findsOneWidget);
      }
    });

    testWidgets('children written with the seed stay in it after another thought', (tester) async {
      await app(tester, await capture('Viaggio\nTappe\n  Atene'));
      await think(tester, 'Bagagli');
      expect(entities.store[_id]!.blocks.map((b) => b.content), ['Tappe', 'Bagagli']);
    });

    testWidgets('an addition shows what was there too, tasks included', (tester) async {
      await capture('<Viaggi\nViaggio\n?Vecchia\n[ ] Vecchio');
      await app(tester, await capture('@Viaggio\n?Nuova', id: _other));
      await tester.tap(existing);
      await tester.pumpAndSettle();
      for (final text in ['Vecchia', 'Vecchio', 'Nuova']) {
        expect(find.descendant(of: contentsOf(_id), matching: find.text(text)), findsOneWidget);
      }
      expect(chip(LifeOsSymbol.collection, 'Viaggi'), findsOneWidget);
    });

    testWidgets('many items: the last ones added, the others on request, no overflow',
        (tester) async {
      await capture('Viaggio\n${[for (var i = 0; i < 30; i++) '?Domanda $i'].join('\n')}');
      final result = await capture('@Viaggio\n?Nuova', id: _other);
      // The outer screen of a closed phone
      await app(tester, result, screen: const Size(360, 340));
      final items = find.descendant(of: contentsOf(_id), matching: find.byType(MetaBlockBody));
      expect(items, findsOneWidget);
      expect(find.text('Nuova'), findsOneWidget);
      expect(open.hitTestable(), findsOneWidget);
      expect(find.text('Fatto').hitTestable(), findsOneWidget);
      expect(find.text('Altri 30 elementi che c\'erano già'), findsOneWidget);
      for (final step in [existing, find.text('Mostra tutto (30)')]) {
        await tester.ensureVisible(step);
        await tester.pumpAndSettle();
        await tester.tap(step);
        await tester.pumpAndSettle();
      }
      await tester.pumpAndSettle();
      expect(items, findsNWidgets(31));
      expect(open.hitTestable(), findsOneWidget);
      expect(composer.hitTestable(), findsOneWidget);
    });

    testWidgets('the actions of a card stay at its right edge, whatever it is', (tester) async {
      await app(tester, await capture('Viaggio'));
      await think(tester, 'Seme');
      await think(tester, '!idea Idea');
      final right = [
        for (var i = 0; i < 2; i++) tester.getTopRight(find.text('Aggiungi dentro').at(i)).dx,
      ];
      expect(right.first, moreOrLessEquals(right.last));
    });

    testWidgets('large text on a narrow phone', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await app(tester, await capture(_everything), screen: const Size(412, 700));
      expect(open.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('added to what was there', () {
    final added = find.byKey(const Key('entity_added_$_id'));
    Finder inAdded(String text) => find.descendant(of: added, matching: find.text(text));

    SeedMention chosen(LifeEntity entity) => SeedMention(
          entityId: entity.id,
          entityTitle: entity.title,
          role: entity.semanticRole,
          relationType: RelationType.partOf,
          isLeadingTag: true,
        );

    Future<SeedCaptureResult> addTo(LifeEntity entity, String text) => SeedCaptureService(
          entityRepository: entities,
          relationRepository: relations,
          taskGateway: tasks,
        ).capture(SeedDraft(
          seedId: _other,
          userId: 'user-1',
          title: text,
          mentions: [chosen(entity)],
        ));

    testWidgets('the project is not its own parent, and is there once', (tester) async {
      final project = (await capture('!progetto\nViaggio\n?Vecchia')).seed!;
      final result = await addTo(project, '?Nuova');
      await app(tester, result, mentions: [chosen(project)]);
      expect(find.text('Viaggio'), findsOneWidget);
      expect(find.byKey(const Key('flow_context')), findsNothing);
      expect(find.byKey(const Key('flow_inside')), findsNothing);
      expect(relations.store.where((r) => r.sourceId == r.targetId), isEmpty);
    });

    testWidgets('what the project is in is said in one line of its card', (tester) async {
      await capture('Casa', id: '00000000-0000-4000-8000-000000000003');
      final project = (await capture('@Casa\n!progetto\nViaggio')).seed!;
      await app(tester, await addTo(project, '?Nuova'), mentions: [chosen(project)]);
      expect(find.text('Dentro Casa'), findsOneWidget);
      expect(find.byKey(const Key('flow_context')), findsNothing);
    });

    testWidgets('the new things in evidence, the others counted until asked for', (tester) async {
      final project = (await capture(
              '!progetto <Viaggi\nViaggio #Alta\n?Vecchia\n[ ] Vecchio\nTappe\n  Atene'))
          .seed!;
      await app(
        tester,
        await addTo(project, '#Budget:200\n?Che tempo fa\n  Caldo\n=Si parte\n[ ] Valigia\n  [ ] Crema'),
        mentions: [chosen(project)],
      );
      expect(find.text('Appena aggiunti (5)'), findsOneWidget);
      for (final text in ['Che tempo fa', 'Caldo', 'Si parte', 'Valigia', 'Crema']) {
        expect(inAdded(text), findsOneWidget, reason: text);
      }
      expect(find.descendant(of: added, matching: chip(LifeOsSymbol.property, 'Budget: 200')),
          findsOneWidget);
      // Each under what it is of
      expect(tester.getTopLeft(inAdded('Crema')).dx, greaterThan(tester.getTopLeft(inAdded('Valigia')).dx));
      expect(tester.getTopLeft(inAdded('Caldo')).dy, greaterThan(tester.getTopLeft(inAdded('Che tempo fa')).dy));

      for (final text in ['Vecchia', 'Vecchio', 'Tappe']) {
        expect(find.text(text), findsNothing, reason: text);
      }
      expect(find.text('Altri 3 elementi che c\'erano già'), findsOneWidget);
      await tester.tap(existing);
      await tester.pumpAndSettle();
      for (final text in ['Vecchia', 'Vecchio', 'Tappe']) {
        expect(find.text(text), findsOneWidget, reason: text);
        expect(inAdded(text), findsNothing, reason: text);
      }
      expect(chip(LifeOsSymbol.collection, 'Viaggi'), findsOneWidget);
      expect(find.descendant(of: added, matching: chip(LifeOsSymbol.collection, 'Viaggi')),
          findsNothing, reason: 'it was there');
      await tester.tap(existing);
      await tester.pumpAndSettle();
      expect(find.text('Vecchia'), findsNothing);
    });

    testWidgets('what is added after goes with it, and a thought is marked', (tester) async {
      final project = (await capture('!progetto\nViaggio\n?Vecchia')).seed!;
      await app(tester, await addTo(project, '?Prima'), mentions: [chosen(project)]);
      expect(find.text('Appena aggiunto'), findsOneWidget);
      await think(tester, '[ ] Seconda');
      await think(tester, 'Un pensiero');
      expect(find.text('Appena aggiunti (2)'), findsOneWidget);
      expect(inAdded('Prima'), findsOneWidget);
      expect(inAdded('Seconda'), findsOneWidget);
      expect(find.text('Nuovo'), findsOneWidget);
      expect(find.text('Un altro elemento che c\'era già'), findsOneWidget,
          reason: 'the thought is shown below, not counted there');
    });

    testWidgets('opened again: its children are not new, one more is', (tester) async {
      final seed = await capture('Viaggio\nTappe\n  Atene');
      await app(tester, seed, continuing: true);
      expect(find.text('Tappe'), findsOneWidget);
      expect(find.text('Nuovo'), findsNothing);
      expect(find.text('FLUSSO EVOLUTIVO'), findsOneWidget);
      await think(tester, 'Bagagli');
      expect(find.text('Nuovo'), findsOneWidget);
      expect(find.text('FLUSSO EVOLUTIVO (1 aggiunto)'), findsOneWidget);
    });

    testWidgets('in a new seed: all of it in sight, the addition in evidence', (tester) async {
      await app(tester, await capture('Viaggio\n?Prima'));
      expect(added, findsNothing);
      await think(tester, '?Seconda');
      expect(inAdded('Seconda'), findsOneWidget);
      expect(find.text('Prima'), findsOneWidget);
      expect(inAdded('Prima'), findsNothing);
      expect(existing, findsNothing);
      expect(find.text('Nuovo'), findsNothing);
    });

    testWidgets('on a closed phone the new things are in sight at once', (tester) async {
      final project = (await capture(
              '!progetto\nViaggio\n${[for (var i = 0; i < 12; i++) '?Domanda $i'].join('\n')}'))
          .seed!;
      await app(tester, await addTo(project, '[ ] Valigia\n  [ ] Crema'),
          mentions: [chosen(project)], screen: const Size(412, 400));
      expect(inAdded('Valigia').hitTestable(), findsOneWidget);
      expect(inAdded('Crema').hitTestable(), findsOneWidget);
    });
  });

  group('one line without a name nor an owner', () {
    testWidgets('a question stays one, shown once', (tester) async {
      final opened = await app(tester, await capture('?Quanto costa'));
      final seed = entities.store.values.single;
      expect((seed.title, seed.blocks.single.isOpenQuestion), ('Quanto costa', true));
      expect(find.text('DOMANDA'), findsOneWidget);
      expect(find.text('Quanto costa'), findsOneWidget);
      await tester.tap(find.text('Quanto costa'));
      await tester.pumpAndSettle();
      expect(opened, ['/life_os/entity/$_id/meta/questions?item=${seed.blocks.single.id}']);
    });

    testWidgets('a task too, with its date', (tester) async {
      await app(tester, await capture('[ ] Pile ^2027-01-15'));
      final task = tasks.byEntity[_id]!.single;
      expect((task.title, task.dueDate), ('Pile', DateTime(2027, 1, 15)));
      expect(find.text('TASK'), findsOneWidget);
      expect(find.text('Pile'), findsOneWidget);
    });

    test('decisions, sources and more lines', () async {
      for (final (i, (text, kind)) in const [
        ('=Si va', BlockKind.decision),
        ('"Un libro', BlockKind.source),
        ('https://example.com', BlockKind.source),
      ].indexed) {
        final id = '00000000-0000-4000-8000-00000000001$i';
        await capture(text, id: id);
        expect(entities.store[id]!.blocks.single.kind, kind, reason: text);
        expect(entities.store[id]!.blocks.single.content, entities.store[id]!.title);
      }
      await capture('?Quanto costa\n  800 euro\n[ ] Pagare');
      expect(entities.store[_id]!.blocks.single.answer, '800 euro');
      expect(tasks.byEntity[_id]!.single.title, 'Pagare');
    });

    test('sent again after a failure it is one', () async {
      Future<SeedCaptureResult> send() => SeedCaptureService(
            entityRepository: entities,
            relationRepository: relations,
            taskGateway: tasks,
          ).capture(const SeedDraft(seedId: _id, userId: 'user-1', title: '?Quanto'), isRetry: true);
      await send();
      await send();
      expect(entities.store.values.single.blocks, hasLength(1));
    });
  });

  group('"Apri" in the app', () {
    testWidgets('opens the new seed; the flow is over', (tester) async {
      var returned = 0;
      final opened = await app(tester, await capture('Viaggio'), onReturned: () => returned++);
      await tester.tap(open);
      await tester.pumpAndSettle();
      expect(opened, ['/life_os/entity/$_id']);
      expect(find.text('Pagina $_id'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Casa'), findsOneWidget);
      expect(returned, 1);
    });

    testWidgets('after an addition opens the entity it went in', (tester) async {
      await capture('Viaggio');
      final opened = await app(tester, await capture('@Viaggio\n?Nuova', id: _other));
      await tester.tap(open);
      await tester.pumpAndSettle();
      expect(opened, ['/life_os/entity/$_id']);
    });

    testWidgets('a question and a task open highlighted in their list', (tester) async {
      final opened = await app(tester, await capture('Viaggio\n?Quando\n[ ] Prenotare'));
      final question = entities.store[_id]!.blocks.single.id;
      await tester.tap(find.text('Quando'));
      await tester.pumpAndSettle();
      expect(opened, ['/life_os/entity/$_id/meta/questions?item=$question']);
    });

    testWidgets('a task of a thought opens in the thought', (tester) async {
      final opened = await app(tester, await capture('Viaggio'));
      await think(tester, 'Scooter\n[ ] Chiedere');
      final thought = entities.store.values.singleWhere((e) => e.title == 'Scooter').id;
      await tester.tap(find.text('Chiedere'));
      await tester.pumpAndSettle();
      expect(opened, ['/life_os/entity/$thought/meta/tasks?item=${tasks.byEntity[thought]!.single.id}']);
    });

    testWidgets('a text not sent is still there on return, with what changed meanwhile',
        (tester) async {
      final opened = await app(tester, await capture('Viaggio'));
      await write(tester, 'a metà');
      await tester.tap(open);
      await tester.pumpAndSettle();
      expect(opened, hasLength(1));
      entities.store[_id] = entities.store[_id]!.copyWith(title: 'Viaggio lungo', blocks: [
        EntityBlock(id: 'b', content: 'Scritto là', createdAt: DateTime(2026)),
      ]);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('a metà'), findsOneWidget);
      expect(find.text('Viaggio lungo'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.arrow_upward_rounded));
      await tester.pumpAndSettle();
      expect(entities.store[_id]!.blocks.map((b) => b.content), ['Scritto là', 'a metà'],
          reason: 'what was written on the page is not overwritten');
    });

    testWidgets('a title being changed is saved first', (tester) async {
      final opened = await app(tester, await capture('Viaggio'));
      await tester.tap(find.text('Modifica'));
      await tester.pumpAndSettle();
      tester.widget<TextField>(composer.first).controller!.text = 'Viaggio lungo';
      await tester.tap(open);
      await tester.pumpAndSettle();
      expect(opened, hasLength(1));
      expect(entities.store[_id]!.title, 'Viaggio lungo');
    });

    testWidgets('something not stored: says so, and opens once it is', (tester) async {
      final opened = await app(tester, await capture('Viaggio'), screen: const Size(360, 340));
      entities.offline = true;
      await think(tester, 'Scooter');
      await tester.tap(open);
      await tester.pumpAndSettle();
      expect(opened, isEmpty);
      expect(notOpened.hitTestable(), findsOneWidget);

      final retry = find.descendant(of: notOpened, matching: find.text('Riprova'));
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect(opened, isEmpty, reason: 'still offline');
      entities.offline = false;
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect(opened, ['/life_os/entity/$_id']);
      expect(entities.store.values.map((e) => e.title), contains('Scooter'));
    });

    testWidgets('something not stored: opened anyway, it is still here on return', (tester) async {
      final opened = await app(tester, await capture('Viaggio'));
      entities.offline = true;
      await think(tester, 'Scooter');
      await tester.tap(open);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apri lo stesso'));
      await tester.pumpAndSettle();
      expect(opened, hasLength(1));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Scooter'), findsOneWidget);
      expect(find.text('Non salvato.'), findsOneWidget);
    });

    testWidgets('from the home widget, whose flow is a page of its own', (tester) async {
      size(tester, const Size(412, 800));
      final result = await capture('Viaggio');
      final router = GoRouter(routes: [
        GoRoute(
          path: '/',
          builder: (context, _) => Scaffold(
            body: TextButton(
              onPressed: () => ChainedCaptureOverlay.showModal(
                context,
                initialSeed: result.seed!,
                captured: result,
                entityRepository: entities,
                relationRepository: relations,
              ),
              child: const Text('Casa'),
            ),
          ),
        ),
        GoRoute(path: '/life_os/entity/:id', builder: (_, __) => const Scaffold(body: Text('Pagina'))),
      ]);
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.tap(find.text('Casa'));
      await tester.pumpAndSettle();
      await tester.tap(open);
      await tester.pumpAndSettle();
      expect(find.text('Pagina'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Casa'), findsOneWidget);
      expect(find.byType(ChainedCaptureOverlay), findsNothing);
    });
  });

  group('"Apri" from the fixed bar and the bubble', () {
    late CaptureController controller;
    late List<String> opened;

    Future<void> start(WidgetTester tester) async {
      size(tester, const Size(400, 800));
      final bridge = AppCaptureBridge();
      opened = [];
      controller = CaptureController(
        session: _User(),
        store: CaptureStore.app(),
        destinationRepository: FakeDestinations(),
        entityRepository: entities,
        relationRepository: relations,
        taskStore: tasks,
        bridge: bridge,
      );
      final navigatorKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(MaterialApp(
        navigatorKey: navigatorKey,
        builder: (_, child) => KeyboardDock(
          child: FixedInfinityFrame(
            navigatorKey: navigatorKey,
            routeChanges: ValueNotifier('/home'),
            currentPath: () => '/home',
            controller: () => controller,
            bridge: bridge,
            openEntity: (id) => opened.add(entityRoute(id)),
            openItem: (id, item) => opened.add(entityRoute(id, item)),
            child: child!,
          ),
        ),
        home: const Scaffold(),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('fixed_infinity_field')));
      await tester.pumpAndSettle();
    }

    testWidgets('opens what was stored and closes the capture', (tester) async {
      await start(tester);
      await think(tester, 'Viaggio');
      await tester.tap(open);
      await tester.pumpAndSettle();
      expect(opened, ['/life_os/entity/${entities.store.keys.single}']);
      expect(find.byType(ChainedCaptureOverlay), findsNothing);
    });

    testWidgets('a question opens in its list', (tester) async {
      await start(tester);
      await think(tester, 'Viaggio\n?Quando');
      final seed = entities.store.values.single;
      await tester.tap(find.text('Quando'));
      await tester.pumpAndSettle();
      expect(opened, ['/life_os/entity/${seed.id}/meta/questions?item=${seed.blocks.single.id}']);
    });

    testWidgets('a save that failed never gets to "Apri"', (tester) async {
      entities.offline = true;
      await start(tester);
      await think(tester, 'Viaggio');
      expect(open, findsNothing);
      expect(find.text('Viaggio'), findsOneWidget);
    });

    testWidgets('a text not sent waits in the bar, still to go in the same seed', (tester) async {
      await start(tester);
      await think(tester, 'Viaggio');
      final seed = entities.store.values.single;
      await write(tester, '?Quando');
      await tester.tap(open);
      await tester.pumpAndSettle();
      expect(opened, hasLength(1));
      expect(controller.draft.text, '?Quando');
      expect(controller.draft.mentions.single.entityId, seed.id);

      await tester.tap(find.byKey(const Key('fixed_infinity_field')));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.arrow_upward_rounded));
      await tester.pumpAndSettle();
      expect(entities.store, hasLength(1));
      expect(entities.store[seed.id]!.blocks.single.isQuestion, isTrue);
    });

    testWidgets('with another text already waiting nothing is opened nor lost', (tester) async {
      await capture('Viaggio');
      await start(tester);
      controller.draftChanged(const CaptureDraft(text: 'nella barra'));
      controller.openInFlow(entities.store[_id]!);
      await tester.pumpAndSettle();
      await write(tester, 'nel flusso');
      await tester.tap(open);
      await tester.pumpAndSettle();
      expect(opened, isEmpty);
      expect(notOpened, findsOneWidget);
      expect(find.text('nel flusso'), findsOneWidget);
      expect(controller.draft.text, 'nella barra');
    });

    test('through Android goes the item too', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final sent = <Object?>[];
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(CaptureBridge.channel, (MethodCall call) async {
        sent.add(call.arguments);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(CaptureBridge.channel, null));
      const bridge = CaptureBridge();
      await bridge.openEntity(_id);
      await bridge.openEntity(_id, item: (kind: MetaEntityKind.tasks, id: _other));
      expect(sent.map(entityRouteOf), [
        '/life_os/entity/$_id',
        '/life_os/entity/$_id/meta/tasks?item=$_other',
      ]);
      expect(entityRouteOf('../settings'), isNull);
      expect(entityRouteOf({'id': _id, 'item_kind': 'altro', 'item_id': _other}),
          '/life_os/entity/$_id');
      expect(entityRouteOf({'id': _id, 'item_kind': 'tasks', 'item_id': '?x=1'}), isNull);
      expect(entityRouteOf(null), isNull);
    });
  });
}
