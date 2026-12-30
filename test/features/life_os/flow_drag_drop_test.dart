import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/presentation/controllers/life_os_center_cubit.dart';
import 'package:solducci/features/life_os/presentation/widgets/chained_capture_overlay.dart';

import 'seed_capture_fakes.dart';

void main() {
  late FakeServer server;
  late List<String> moves;
  late LifeEntity? lastRoot;
  late Map<String, LifeEntity> updated;

  Future<void> open(WidgetTester tester, {List<LifeEntity> available = const []}) async {
    server = FakeServer()..entities['root'] = entity('root', title: 'Radice');
    moves = [];
    lastRoot = null;
    updated = {};
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ChainedCaptureOverlay(
          initialSeed: server.entities['root']!,
          availableEntities: available,
          entityRepository: server.entityRepository,
          relationRepository: server.relationRepository,
          onDismiss: () {},
          onSeedUpdated: (seed) {
            updated[seed.title] = seed;
            if (seed.id == 'root') lastRoot = seed;
          },
          onChildSeedMoved: (id, from, to) => moves.add(id),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Finder card(String title) => find.text(title);

  Future<void> add(WidgetTester tester, String title, {String? inside}) async {
    if (inside != null) {
      final button = find.descendant(
        of: find.ancestor(of: card(inside), matching: find.byType(Semantics)).first,
        matching: find.text('Aggiungi dentro'),
      );
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();
    }
    await tester.enterText(find.byType(TextField).last, title);
    await tester.tap(find.byIcon(Icons.arrow_upward_rounded));
    await tester.pumpAndSettle();
  }

  String idOf(String title) => server.entities.values.firstWhere((e) => e.title == title).id;

  /// Stored tree: title → title of the parent.
  Map<String, String> stored() => {
        for (final r in server.relations)
          server.entities[r.sourceId]!.title: server.entities[r.targetId]!.title,
      };

  Rect cardRect(WidgetTester tester, String title) => tester.getRect(find
      .ancestor(of: card(title), matching: find.byWidgetPredicate((w) => w is KeyedSubtree))
      .first);

  Future<TestGesture> pickUp(WidgetTester tester, String title) async {
    final gesture = await tester.startGesture(tester.getCenter(card(title)));
    await tester.pump(const Duration(milliseconds: 400));
    return gesture;
  }

  /// Vertical travel only, unless [dx] is given.
  Future<void> dragTo(WidgetTester tester, TestGesture gesture, String from, double y,
      {double dx = 0}) async {
    final start = tester.getCenter(card(from).first);
    await gesture.moveTo(Offset(start.dx + dx / 2, (start.dy + y) / 2));
    await tester.pump();
    await gesture.moveTo(Offset(start.dx + dx, y));
    await tester.pump();
  }

  testWidgets('dropped on a card, a thought goes inside it with its content', (tester) async {
    await open(tester);
    await add(tester, 'Uno');
    await add(tester, 'Due');
    await add(tester, 'Figlio', inside: 'Uno');
    await add(tester, 'Nipote', inside: 'Figlio');
    expect(card('Nipote'), findsOneWidget, reason: 'the third level is visible');

    final gesture = await pickUp(tester, 'Uno');
    await dragTo(tester, gesture, 'Uno', cardRect(tester, 'Due').center.dy);
    expect(find.text('Dentro "Due"'), findsOneWidget);
    await gesture.up();
    await tester.pumpAndSettle();

    expect(stored(), {'Uno': 'Due', 'Due': 'Radice', 'Figlio': 'Uno', 'Nipote': 'Figlio'});
    expect(moves, [idOf('Uno')]);
    expect(lastRoot!.blocks.map((b) => b.content), ['Due']);
    // Whoever keeps a copy of the parents gets their blocks as stored
    expect(updated['Due']!.blocks.map((b) => b.content), ['Uno']);
    expect(updated['Uno']!.blocks.map((b) => b.content), ['Figlio']);
    final lefts = [for (final t in ['Due', 'Uno', 'Figlio', 'Nipote']) cardRect(tester, t).left];
    expect(lefts, [for (var i = 0; i < 4; i++) lefts.first + 24 * i]);
    final tops = [for (final t in ['Due', 'Uno', 'Figlio', 'Nipote']) cardRect(tester, t).top];
    expect(tops, [...tops]..sort());
  });

  testWidgets('dragged left in place, it comes out of its container', (tester) async {
    await open(tester);
    await add(tester, 'Uno');
    await add(tester, 'Due');
    await add(tester, 'Figlio', inside: 'Uno');

    final gesture = await pickUp(tester, 'Figlio');
    await dragTo(tester, gesture, 'Figlio', cardRect(tester, 'Figlio').center.dy, dx: -45);
    expect(find.text('Nel seme principale'), findsOneWidget);
    await gesture.up();
    await tester.pumpAndSettle();

    expect(stored()['Figlio'], 'Radice');
    expect(lastRoot!.blocks.map((b) => b.content), ['Uno', 'Figlio', 'Due']);
    expect(server.entities['root']!.blocks.map((b) => b.content), ['Uno', 'Figlio', 'Due']);
  });

  testWidgets('dropped on the edge of a card, it goes before it', (tester) async {
    await open(tester);
    await add(tester, 'Uno');
    await add(tester, 'Due');
    final gesture = await pickUp(tester, 'Due');
    await dragTo(tester, gesture, 'Due', cardRect(tester, 'Uno').top + 3);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(lastRoot!.blocks.map((b) => b.content), ['Due', 'Uno']);
    expect(cardRect(tester, 'Due').top, lessThan(cardRect(tester, 'Uno').top));
    expect(moves, isEmpty, reason: 'same parent');
  });

  testWidgets('dropped inside itself, outside the list or cancelled, nothing moves', (tester) async {
    await open(tester);
    await add(tester, 'Uno');
    await add(tester, 'Due');
    await add(tester, 'Figlio', inside: 'Uno');
    final before = stored();
    final writes = server.log.length;

    var gesture = await pickUp(tester, 'Uno');
    await dragTo(tester, gesture, 'Uno', cardRect(tester, 'Figlio').center.dy);
    await gesture.up();
    await tester.pumpAndSettle();

    gesture = await pickUp(tester, 'Uno');
    await dragTo(tester, gesture, 'Uno', tester.getCenter(find.byType(TextField).last).dy);
    await gesture.up();
    await tester.pumpAndSettle();

    gesture = await pickUp(tester, 'Uno');
    await dragTo(tester, gesture, 'Uno', cardRect(tester, 'Due').center.dy);
    await gesture.cancel();
    await tester.pumpAndSettle();

    expect(stored(), before);
    expect(server.log, hasLength(writes));
    expect(moves, isEmpty);
  });

  testWidgets('near the edge the list scrolls and the drag goes on', (tester) async {
    await open(tester);
    for (var i = 1; i <= 12; i++) {
      await add(tester, 'Pensiero numero $i');
    }
    // The list follows what is added: back to the first ones
    await tester.ensureVisible(find.text('Pensiero numero 1'));
    await tester.pumpAndSettle();
    final list = tester.getRect(find.byType(SingleChildScrollView).first);
    final gesture = await pickUp(tester, 'Pensiero numero 1');
    await gesture.moveTo(Offset(list.center.dx, list.bottom - 80));
    await tester.pump();
    await gesture.moveTo(Offset(list.center.dx, list.bottom - 4));
    for (var i = 0; i < 300; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pumpAndSettle();
    final titles = server.entities['root']!.blocks.map((b) => b.content).toList();
    expect(titles.indexOf('Pensiero numero 1'), isNot(0));
    expect(titles.length + moves.length, 12, reason: '$titles');
    expect(titles.isEmpty ? '' : titles.first, 'Pensiero numero 2');
    expect(tester.takeException(), isNull);
  });

  testWidgets('screen readers can move a thought without dragging', (tester) async {
    final semantics = tester.ensureSemantics();
    await open(tester);
    await add(tester, 'Uno');
    await add(tester, 'Due');

    void perform(String title, String label) {
      final node = tester.getSemantics(find
          .ancestor(
              of: card(title),
              matching: find.byWidgetPredicate(
                  (w) => w is Semantics && w.properties.customSemanticsActions != null))
          .first);
      tester.binding.pipelineOwner.semanticsOwner!.performAction(
        node.id,
        SemanticsAction.customAction,
        CustomSemanticsAction.getIdentifier(CustomSemanticsAction(label: label)),
      );
    }

    perform('Due', 'Sposta dentro il pensiero precedente');
    await tester.pumpAndSettle();
    expect(stored()['Due'], 'Uno');
    perform('Due', 'Porta fuori di un livello');
    await tester.pumpAndSettle();
    expect(stored()['Due'], 'Radice');
    perform('Due', 'Sposta su');
    await tester.pumpAndSettle();
    expect(lastRoot!.blocks.map((b) => b.content), ['Due', 'Uno']);
    semantics.dispose();
  });

  test('LifeOS Center shows a moved thought under its new parent only', () async {
    final server = FakeServer();
    final cubit = LifeOsCenterCubit(
      entityRepository: server.entityRepository,
      relationRepository: server.relationRepository,
      currentUserId: 'user-1',
    );
    cubit.onSeedAdded(entity('root'));
    cubit.onSeedAdded(entity('a'), parentId: 'root');
    cubit.onSeedAdded(entity('b'), parentId: 'root');
    cubit.onSeedAdded(entity('b1'), parentId: 'b');
    cubit.onSeedMoved('b', fromParentId: 'root', parentId: 'a');

    expect(cubit.state.childToParentMap, {'a': 'root', 'b': 'a', 'b1': 'b'});
    List<String> children(String id) =>
        (cubit.state.directChildrenMap[id] ?? const []).map((e) => e.id).toList();
    expect(children('root'), ['a']);
    expect(children('a'), ['b']);
    expect(children('b'), ['b1']);

    // In two places: only the one it was moved from is left
    cubit.onSeedAdded(entity('c'), parentId: 'b');
    cubit.onSeedAdded(entity('c'), parentId: 'root');
    cubit.onSeedMoved('c', fromParentId: 'root', parentId: 'a');
    expect(cubit.state.childToParentsMap['c'], unorderedEquals(['a', 'b']));
    await cubit.close();
  });
}
