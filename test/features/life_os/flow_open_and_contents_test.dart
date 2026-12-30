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
                    captured: result,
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
      final more = find.text('Mostra tutto (31)');
      await tester.ensureVisible(more);
      await tester.tap(more);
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
