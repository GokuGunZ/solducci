import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/domain/repositories/repositories.dart';
import 'package:solducci/features/life_os/domain/services/meta_entities.dart';
import 'package:solducci/features/life_os/presentation/controllers/entity_vitrine_cubit.dart';
import 'package:solducci/features/life_os/presentation/views/meta_entity_view.dart';
import 'package:solducci/features/life_os/presentation/widgets/meta_entity_access_row.dart';

import 'support/in_memory_repos.dart';

class _NoOverlays implements UserEntityOverlayRepository {
  @override
  Future<UserEntityOverlay?> getOverlay(String entityId) async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeTasks implements EntityTaskGateway {
  final Map<String, List<EntityTaskItem>> byEntity = {};
  final List<(String, bool)> doneCalls = [];

  @override
  Future<EntityTaskItem> create(String entityId, String title, {String? parentTaskId, DateTime? dueDate}) async {
    final item = EntityTaskItem(id: 't${byEntity.length}-$title', title: title);
    byEntity.putIfAbsent(entityId, () => []).add(item);
    return item;
  }

  @override
  Future<void> storeTasks(String entityId, List<EntityTaskItem> tasks) async =>
      byEntity.putIfAbsent(entityId, () => []).addAll(tasks);

  @override
  Future<Map<String, List<EntityTaskItem>>> tasksForAll(List<String> entityIds) async =>
      {for (final id in entityIds) id: await tasksFor(id)};

  @override
  Future<void> setDone(String taskId, bool done) async {
    doneCalls.add((taskId, done));
    for (final e in byEntity.entries.toList()) {
      byEntity[e.key] = [for (final t in e.value) t.id == taskId ? t.withDone(done) : t];
    }
  }

  @override
  Future<List<EntityTaskItem>> tasksFor(String entityId) async => [...?byEntity[entityId]];
}

EntityBlock _b(String id, String text, {BlockKind kind = BlockKind.text, BlockStatus? status, int pos = 0}) =>
    EntityBlock(id: id, content: text, position: pos, createdAt: DateTime(2026), kind: kind, status: status);

LifeEntity _e(String id, {List<EntityBlock> blocks = const []}) => LifeEntity(
      id: id,
      userId: 'u',
      title: id,
      semanticRole: SemanticRole.project,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
      blocks: blocks,
    );

void main() {
  group('EntityBlock kind and status', () {
    test('old JSON without kind reads as text; typed fields round-trip', () {
      final old = EntityBlock.fromJson(const {'id': 'a', 'content': 'x', 'position': 0});
      expect(old.kind, BlockKind.text);
      expect(old.status, isNull);
      expect(old.toJson().containsKey('kind'), isFalse);

      final q = _b('q', 'Perché?', kind: BlockKind.question, status: BlockStatus.answered)
          .copyWith(answer: () => 'Perché sì');
      final back = EntityBlock.fromJson(q.toJson());
      expect(back, q);
      expect(back.isQuestion, isTrue);
      expect(back.isOpenQuestion, isFalse);
    });

    test('a question without a status counts as open', () {
      expect(_b('q', 'x', kind: BlockKind.question).isOpenQuestion, isTrue);
    });
  });

  group('MetaEntitySummary', () {
    test('counts, visible kinds and labels', () {
      final summary = MetaEntitySummary.of([
        _b('1', 'a', kind: BlockKind.question, status: BlockStatus.open),
        _b('2', 'b', kind: BlockKind.question, status: BlockStatus.open),
        _b('3', 'c', kind: BlockKind.question, status: BlockStatus.answered),
        _b('4', 'd', kind: BlockKind.decision),
        _b('5', 'testo'),
      ], const [
        EntityTaskItem(id: 't1', title: 'x'),
        EntityTaskItem(id: 't2', title: 'y', isDone: true),
      ]);
      expect(summary.visible, [MetaEntityKind.questions, MetaEntityKind.decisions, MetaEntityKind.tasks]);
      expect(summary.chipLabel(MetaEntityKind.questions), '2 aperte');
      expect(summary.chipLabel(MetaEntityKind.decisions), '1 decisione');
      expect(summary.chipLabel(MetaEntityKind.tasks), '1 task');
    });

    test('nothing typed: no MetaEntità', () {
      expect(MetaEntitySummary.of([_b('1', 'x')]).visible, isEmpty);
    });

    test('only answered questions still show the MetaEntità', () {
      final s = MetaEntitySummary.of([_b('1', 'x', kind: BlockKind.question, status: BlockStatus.answered)]);
      expect(s.visible, [MetaEntityKind.questions]);
      expect(s.chipLabel(MetaEntityKind.questions), '1 risolta');
    });
  });

  group('MetaEntities.collect', () {
    test('across a subtree, in block order, open only on request', () {
      final root = _e('root', blocks: [
        _b('r2', 'seconda', kind: BlockKind.question, pos: 2),
        _b('r1', 'prima', kind: BlockKind.question, pos: 1),
      ]);
      final child = _e('child', blocks: [
        _b('c1', 'risolta', kind: BlockKind.question, status: BlockStatus.answered),
        _b('c2', 'decisione', kind: BlockKind.decision),
      ]);
      final all = MetaEntities.collect([root, child, root], BlockKind.question);
      expect(all.map((o) => o.block.id), ['r1', 'r2', 'c1']);
      expect(all.last.owner.id, 'child');
      final open = MetaEntities.collect([root, child], BlockKind.question, onlyOpen: true);
      expect(open.map((o) => o.block.id), ['r1', 'r2']);
    });
  });

  group('EntityVitrineCubit MetaEntità', () {
    late InMemoryEntities entities;
    late InMemoryRelations relations;
    late _FakeTasks tasks;

    EntityVitrineCubit cubit({bool withTasks = true}) => EntityVitrineCubit(
          entityId: 'root',
          entityRepository: entities,
          relationRepository: relations,
          overlayRepository: _NoOverlays(),
          taskGateway: withTasks ? tasks : null,
          currentUserId: 'u',
        );

    setUp(() {
      entities = InMemoryEntities();
      relations = InMemoryRelations();
      tasks = _FakeTasks();
      entities.store['root'] = _e('root', blocks: [_b('t', 'Un pensiero')]);
    });

    test('typed blocks: add, answer, reopen, change kind', () async {
      final c = cubit();
      await c.load();
      expect(await c.addTypedBlock(BlockKind.question, 'Come gestisco l\'offline?'), isTrue);
      final q = c.state.entity!.blocks.last;
      expect(q.kind, BlockKind.question);
      expect(q.status, BlockStatus.open);
      expect(c.state.metaSummary.openQuestions, 1);

      await c.answerQuestion(q.id, 'Con una coda locale');
      var stored = entities.store['root']!.blocks.last;
      expect(stored.status, BlockStatus.answered);
      expect(stored.answer, 'Con una coda locale');

      await c.answerQuestion(q.id, '  ');
      stored = entities.store['root']!.blocks.last;
      expect(stored.status, BlockStatus.open);
      expect(stored.answer, isNull);

      await c.setQuestionOpen(q.id, false);
      expect(entities.store['root']!.blocks.last.status, BlockStatus.answered);

      await c.setBlockKind('t', BlockKind.decision);
      expect(entities.store['root']!.blocks.first.kind, BlockKind.decision);
      expect(entities.store['root']!.blocks.first.status, isNull);
      await c.setBlockKind('t', BlockKind.question);
      expect(entities.store['root']!.blocks.first.status, BlockStatus.open);
      await c.close();
    });

    test('promote: a child seed, the block stays as its link', () async {
      entities.store['root'] = _e('root', blocks: [_b('q', 'Serve un parser?', kind: BlockKind.question)]);
      final c = cubit();
      await c.load();
      expect(await c.promoteBlock('q'), isTrue);

      final block = entities.store['root']!.blocks.single;
      expect(block.linkedEntityId, isNotNull);
      final child = entities.store[block.linkedEntityId]!;
      expect(child.title, 'Serve un parser?');
      expect(child.isSeed, isTrue);
      final edge = relations.store.single;
      expect((edge.sourceId, edge.targetId, edge.relationType), (child.id, 'root', RelationType.partOf));
      expect(await c.promoteBlock('q'), isFalse); // already promoted
      await c.close();
    });

    test('tasks come from the gateway and can be added and completed', () async {
      tasks.byEntity['root'] = [const EntityTaskItem(id: 'x', title: 'Esistente')];
      final c = cubit();
      await c.load();
      expect(c.state.tasks.single.title, 'Esistente');
      expect(await c.addTask('Scrivere il parser'), isTrue);
      expect(c.state.metaSummary.openTasks, 2);
      expect(await c.setTaskDone('x', true), isTrue);
      expect(tasks.doneCalls.single, ('x', true));
      expect(c.state.metaSummary.doneTasks, 1);
      await c.close();
    });

    test('a mention links once; @! makes the link a blocker', () async {
      entities.store['other'] = _e('other');
      final c = cubit();
      await c.load();
      await c.connectMention(entities.store['other']!);
      await c.connectMention(entities.store['other']!);
      expect(relations.store.single.isBlocker, isFalse);
      await c.connectMention(entities.store['other']!, blocker: true);
      expect(relations.store.single.isBlocker, isTrue);
      relations.store.clear();
      await c.connectMention(entities.store['other']!, blocker: true);
      expect(relations.store.single.isBlocker, isTrue);
      await c.close();
    });

    test('without the task module there are no tasks', () async {
      final c = cubit(withTasks: false);
      await c.load();
      expect(c.supportsTasks, isFalse);
      expect(await c.addTask('x'), isFalse);
      await c.close();
    });

    test('subtree: children and members at any depth, once', () async {
      entities.store
        ..['child'] = _e('child')
        ..['grand'] = _e('grand')
        ..['member'] = _e('member');
      EntityRelation rel(String s, String t, RelationType type) => EntityRelation(
            id: '$s-$t',
            userId: 'u',
            sourceId: s,
            targetType: TargetType.entity,
            targetId: t,
            relationType: type,
            createdAt: DateTime(2026),
          );
      relations.store.addAll([
        rel('child', 'root', RelationType.partOf),
        rel('grand', 'child', RelationType.partOf),
        rel('member', 'child', RelationType.memberOf),
        rel('root', 'grand', RelationType.relatesTo),
      ]);
      final c = cubit();
      await c.load();
      final subtree = await c.loadSubtree();
      expect(subtree.map((e) => e.id), ['root', 'child', 'grand', 'member']);
      await c.close();
    });
  });

  group('UI', () {
    testWidgets('access row shows counters and opens a MetaEntità', (tester) async {
      MetaEntityKind? opened;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: MetaEntityAccessRow(
            summary: MetaEntitySummary.of([
              _b('1', 'a', kind: BlockKind.question),
              _b('2', 'b', kind: BlockKind.source),
            ]),
            onOpen: (k) => opened = k,
            onAdd: (_) {},
          ),
        ),
      ));
      expect(find.textContaining('1 aperta'), findsOneWidget);
      expect(find.textContaining('1 fonte'), findsOneWidget);
      expect(find.byKey(const Key('meta_chip_decisions')), findsNothing);
      await tester.tap(find.byKey(const Key('meta_chip_sources')));
      expect(opened, MetaEntityKind.sources);
    });

    testWidgets('questions page: filter, add and answer in place', (tester) async {
      final entities = InMemoryEntities();
      entities.store['root'] = _e('root', blocks: [
        _b('open', 'Aperta?', kind: BlockKind.question, status: BlockStatus.open),
        _b('done', 'Risolta?', kind: BlockKind.question, status: BlockStatus.answered),
      ]);
      final cubit = EntityVitrineCubit(
        entityId: 'root',
        entityRepository: entities,
        relationRepository: InMemoryRelations(),
        overlayRepository: _NoOverlays(),
        currentUserId: 'u',
      );
      await cubit.load();
      await tester.pumpWidget(MaterialApp(
        home: BlocProvider.value(
          value: cubit,
          child: const MetaEntityView(kind: MetaEntityKind.questions),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Aperta?'), findsOneWidget);
      expect(find.text('Risolta?'), findsNothing);
      await tester.tap(find.byKey(const Key('question_filter_all')));
      await tester.pumpAndSettle();
      expect(find.text('Risolta?'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('meta_composer')), 'Nuova?');
      await tester.tap(find.byKey(const Key('meta_composer_send')));
      await tester.pumpAndSettle();
      expect(find.text('Nuova?'), findsOneWidget);

      await tester.tap(find.byKey(const Key('answer_open')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('answer_field')), 'Sì');
      await tester.tap(find.byKey(const Key('answer_save')));
      await tester.pumpAndSettle();
      final answer = find.byKey(const Key('meta_answer_open'));
      expect(find.descendant(of: answer, matching: find.text('Sì')), findsOneWidget);
      expect(find.descendant(of: answer, matching: find.byType(Icon)), findsOneWidget);
      expect(entities.store['root']!.blocks.first.status, BlockStatus.answered);
      await cubit.close();
    });

    Future<EntityVitrineCubit> pumpPage(
      WidgetTester tester,
      MetaEntityKind kind, {
      required InMemoryEntities entities,
      InMemoryRelations? relations,
      _FakeTasks? tasks,
      String? highlightId,
    }) async {
      final cubit = EntityVitrineCubit(
        entityId: 'root',
        entityRepository: entities,
        relationRepository: relations ?? InMemoryRelations(),
        overlayRepository: _NoOverlays(),
        taskGateway: tasks,
        currentUserId: 'u',
      );
      addTearDown(cubit.close);
      await tester.pumpWidget(MaterialApp(
        home: BlocProvider.value(
          value: cubit,
          child: MetaEntityView(kind: kind, highlightId: highlightId),
        ),
      ));
      await cubit.load();
      await tester.pumpAndSettle();
      return cubit;
    }

    InMemoryRelations childOfRoot() => InMemoryRelations()
      ..store.add(EntityRelation(
        id: 'r',
        userId: 'u',
        sourceId: 'figlio',
        targetType: TargetType.entity,
        targetId: 'root',
        relationType: RelationType.partOf,
        createdAt: DateTime(2026),
      ));

    testWidgets('items of a child say whose they are', (tester) async {
      final entities = InMemoryEntities();
      entities.store['root'] = _e('root', blocks: [_b('mine', 'Mia', kind: BlockKind.decision)]);
      entities.store['figlio'] = _e('figlio', blocks: [_b('its', 'Sua', kind: BlockKind.decision)]);
      await pumpPage(tester, MetaEntityKind.decisions, entities: entities, relations: childOfRoot());
      await tester.tap(find.byKey(const Key('meta_subtree_toggle')));
      await tester.pumpAndSettle();
      Finder chipIn(String id) => find.descendant(
            of: find.byKey(Key('meta_item_$id')),
            matching: find.text('da figlio'),
          );
      expect(chipIn('its'), findsOneWidget);
      expect(chipIn('mine'), findsNothing);
      expect(find.byKey(const Key('meta_owner_root')), findsNothing);
    });

    testWidgets('tasks: sub-tasks indented, those of a child with its chip', (tester) async {
      final entities = InMemoryEntities();
      entities.store['root'] = _e('root');
      entities.store['figlio'] = _e('figlio');
      final tasks = _FakeTasks()
        ..byEntity['root'] = const [
          EntityTaskItem(id: 'a', title: 'Padre'),
          EntityTaskItem(id: 'b', title: 'Sotto', parentId: 'a'),
        ]
        ..byEntity['figlio'] = const [EntityTaskItem(id: 'c', title: 'Altrove')];
      final cubit = await pumpPage(
        tester,
        MetaEntityKind.tasks,
        entities: entities,
        relations: childOfRoot(),
        tasks: tasks,
      );
      double left(String id) => tester.getTopLeft(find.byKey(Key('task_$id'))).dx;
      expect(left('b'), greaterThan(left('a')));
      expect(cubit.state.metaSummary.openTasks, 2);

      // The task module refuses a task with open sub-tasks
      await tester.tap(find.byKey(const Key('task_a')));
      await tester.pumpAndSettle();
      expect(find.text('Completa prima i sotto-task.'), findsOneWidget);
      expect(tasks.doneCalls, isEmpty);

      await tester.tap(find.byKey(const Key('meta_subtree_toggle')));
      await tester.pumpAndSettle();
      expect(find.text('da figlio'), findsOneWidget);
      await tester.tap(find.byKey(const Key('task_c')));
      await tester.pumpAndSettle();
      expect(tasks.byEntity['figlio']!.single.isDone, isTrue);
      expect(tester.widget<CheckboxListTile>(find.byKey(const Key('task_c'))).value, isTrue);
    });

    testWidgets('opened on an item: scrolls to it and marks it', (tester) async {
      final entities = InMemoryEntities();
      entities.store['root'] = _e('root', blocks: [
        for (var i = 0; i < 40; i++)
          _b('q$i', 'Domanda $i', kind: BlockKind.question, status: BlockStatus.open, pos: i),
      ]);
      await pumpPage(tester, MetaEntityKind.questions, entities: entities, highlightId: 'q35');
      final item = find.byKey(const Key('meta_item_q35'));
      expect(item.hitTestable(), findsOneWidget);
      double border(Finder f) =>
          ((tester.widget<Container>(f).decoration! as BoxDecoration).border! as Border).top.width;
      expect(border(item), 2);
      expect(border(find.byKey(const Key('meta_item_q34'))), 1);
    });

    testWidgets('opened on a task far down', (tester) async {
      final entities = InMemoryEntities();
      entities.store['root'] = _e('root');
      final tasks = _FakeTasks()
        ..byEntity['root'] = [
          for (var i = 0; i < 40; i++) EntityTaskItem(id: 'k$i', title: 'Task $i'),
          const EntityTaskItem(id: 'sub', title: 'Sotto', parentId: 'k39'),
        ];
      await pumpPage(tester, MetaEntityKind.tasks, entities: entities, tasks: tasks, highlightId: 'sub');
      expect(find.byKey(const Key('task_sub')).hitTestable(), findsOneWidget);
      expect(tester.widget<CheckboxListTile>(find.byKey(const Key('task_sub'))).tileColor, isNotNull);
    });
  });
}
