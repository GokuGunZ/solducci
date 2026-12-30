import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solducci/features/life_os/data/capture_kinds/entity_capture_gateway.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/capture_kind.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/entity_draft.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/task_choices.dart';
import 'package:solducci/features/life_os/external_capture/capture_controller.dart';
import 'package:solducci/features/life_os/external_capture/capture_destinations.dart';
import 'package:solducci/features/life_os/external_capture/capture_session.dart';
import 'package:solducci/features/life_os/external_capture/capture_store.dart';
import 'package:solducci/models/task.dart';

import '../external_capture_fakes.dart';
import '../seed_capture_fakes.dart';
import 'fake_rest.dart';

class _User implements CaptureIdentity {
  @override
  Future<String?> currentUserId() async => 'user-1';
  @override
  CaptureSessionFailure? get lastFailure => null;
  @override
  void reset() {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeRest rest;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FakeNative().install();
    rest = FakeRest();
  });

  Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 20));

  Future<CaptureController> open() async {
    final server = FakeServer();
    final c = CaptureController(
      session: _User(),
      store: CaptureStore(),
      destinationRepository:
          FakeDestinations([const CaptureDestination(groupId: 'g1', name: 'Casa')]),
      entityRepository: server.entityRepository,
      relationRepository: server.relationRepository,
      gateway: EntityCaptureGateway(rest.client),
    );
    await c.open();
    await settle();
    await c.changeKind(CaptureKind.task);
    await settle();
    return c;
  }

  Future<bool> send(CaptureController c, String text) {
    c.entityChanged(text: text, links: const [], ignored: const []);
    return c.storeEntity();
  }

  Future<void> goInside(CaptureController c, CapturedTask task) => c.chooseForTask(
      c.entity.task.copyWith(parent: () => TaskParent(id: task.id, title: task.title)));

  List<(String, int, int)> tree(CaptureController c) =>
      [for (final row in c.taskRows) (row.task.title, row.depth, row.inside)];

  test('several at once keep their shape, in one request', () async {
    final c = await open();
    rest.requests.clear();
    expect(await send(c, 'Trasloco\n  Scatole\n    Nastro\nBanca'), isTrue);
    expect(rest.requests.where((r) => r == 'POST tasks'), hasLength(1));
    final [move, boxes, tape, bank] = rest.tasks;
    expect(rest.documents.single['document_type'], 'todo');
    expect(boxes['parent_task_id'], move['id']);
    expect(tape['parent_task_id'], boxes['id']);
    expect(bank['parent_task_id'], isNull);
    expect([for (final t in rest.tasks) t['position']], [0, 1, 2, 3]);
    expect(rest.tasks.every((t) => !t.containsKey('parent_row')), isTrue);
    expect(tree(c), [('Trasloco', 0, 2), ('Scatole', 1, 1), ('Nastro', 2, 0), ('Banca', 0, 0)]);
    expect(c.receipt, isNull);
  });

  test('the next ones go inside the chosen one, whose choice stays', () async {
    rest.addList('t1', 'Casa', type: 'todo');
    final c = await open();
    await send(c, 'A');
    await goInside(c, c.tasks.single);
    await c.chooseForTask(c.entity.task.copyWith(priority: () => TaskPriority.high));
    await send(c, 'B\n- C');
    await send(c, 'D');
    expect(tree(c), [('A', 0, 3), ('B', 1, 1), ('C', 2, 0), ('D', 1, 0)]);
    expect([for (final t in rest.tasks) t['priority']], [null, 'high', 'high', null]);
    expect({for (final t in rest.tasks) t['document_id']}, {'t1'});
    expect([for (final t in rest.tasks) t['position']], [0, 1, 2, 3]);
  });

  test('a lost answer never doubles them', () async {
    final c = await open();
    rest.loseAnswers['tasks'] = 1;
    expect(await send(c, 'A\n- B'), isFalse);
    expect(c.entityFailure, isNotNull);
    expect(await c.storeEntity(), isTrue);
    expect(rest.tasks, hasLength(2));
    expect(rest.documents, hasLength(1));
    expect(tree(c), [('A', 0, 1), ('B', 1, 0)]);
  });

  test('deleting another after a lost answer does not double it', () async {
    final c = await open();
    await send(c, 'A');
    rest.loseAnswers['tasks'] = 1;
    await send(c, 'B');
    await c.removeTask(c.tasks.single);
    expect(await c.storeEntity(), isTrue);
    expect([for (final t in rest.tasks) t['title']], ['B']);
    expect(tree(c), [('B', 0, 0)]);
  });

  test('changed after a lost answer, what had arrived is shown in the chain', () async {
    final c = await open();
    rest.loseAnswers['tasks'] = 1;
    await send(c, 'A');
    expect(await send(c, 'A due'), isFalse);
    expect(tree(c), [('A', 0, 0)]);
    expect(c.notice, contains('già salvata'));
    expect(await c.storeEntity(), isTrue);
    expect([for (final t in rest.tasks) t['title']], ['A', 'A due']);
  });

  test('when the containing one is gone the next goes by itself', () async {
    final c = await open();
    await send(c, 'A');
    await goInside(c, c.tasks.single);
    rest.tasks.clear();
    expect(await send(c, 'B'), isFalse);
    expect(c.entityFailure, contains('non esiste più'));
    expect(c.entity.task.parent, isNull);
    expect(c.tasks, isEmpty);
    expect(await c.storeEntity(), isTrue);
    expect(rest.tasks.single['parent_task_id'], isNull);
  });

  test('deleting takes what is inside, and the list with the last one', () async {
    final c = await open();
    await send(c, 'A\n- B\nC');
    await goInside(c, c.tasks[1]);
    await c.removeTask(c.tasks.first);
    expect(rest.tasks.single['title'], 'C');
    expect(c.entity.task.parent, isNull);
    await c.removeTask(c.tasks.single);
    expect(rest.tasks, isEmpty);
    expect(rest.documents, isEmpty);
  });

  group('moving', () {
    CapturedTask named(CaptureController c, String title) =>
        c.tasks.firstWhere((t) => t.title == title);
    List<(String, String?)> stored() {
      final titles = {for (final t in rest.tasks) t['id']: t['title'] as String};
      final rows = [...rest.tasks]
        ..sort((a, b) => (a['position'] as int).compareTo(b['position'] as int));
      return [for (final t in rows) (t['title'] as String, titles[t['parent_task_id']])];
    }

    test('inside another one, with what it contains', () async {
      final c = await open();
      await send(c, 'A\nB\n- C\nD');
      await c.moveTask(named(c, 'B'), c.taskTree.inside(named(c, 'B').id, named(c, 'A').id)!);
      expect(tree(c), [('A', 0, 2), ('B', 1, 1), ('C', 2, 0), ('D', 0, 0)]);
      expect(stored(), [('A', null), ('B', 'A'), ('C', 'B'), ('D', null)]);
    });

    test('before another one, and the next written comes last', () async {
      final c = await open();
      await send(c, 'A\nB\nC');
      final [a, _, last] = c.tasks;
      await c.moveTask(last, c.taskTree.gap(last.id, a.id, 0));
      expect(stored(), [('C', null), ('A', null), ('B', null)]);
      await send(c, 'D');
      expect(stored().last, ('D', null));
      expect(tree(c).map((r) => r.$1), ['C', 'A', 'B', 'D']);
    });

    test('out of the one it was in, right after it', () async {
      final c = await open();
      await send(c, 'A\n- B\nC');
      await c.moveTask(named(c, 'B'), c.taskTree.shift(named(c, 'B').id, 0));
      expect(tree(c), [('A', 0, 0), ('B', 0, 0), ('C', 0, 0)]);
      expect(stored(), [('A', null), ('B', null), ('C', null)]);
    });

    test('offline it stays where it was', () async {
      final c = await open();
      await send(c, 'A\nB');
      rest.offline = true;
      final [a, b] = c.tasks;
      await c.moveTask(b, c.taskTree.inside(b.id, a.id)!);
      expect(tree(c), [('A', 0, 0), ('B', 0, 0)]);
      expect(c.notice, contains('Non spostata'));
    });
  });

  test('a list that was there stays, and offline nothing leaves the chain', () async {
    rest.addList('t1', 'Casa', type: 'todo');
    final c = await open();
    await send(c, 'A');
    rest.offline = true;
    await c.removeTask(c.tasks.single);
    await c.renameTask(c.tasks.single, 'B');
    expect(c.tasks.single.title, 'A');
    expect(c.notice, contains('connessione'));
    rest.offline = false;
    await c.removeTask(c.tasks.single);
    expect(c.tasks, isEmpty);
    expect(rest.documents, hasLength(1));
  });

  test('another list or destination starts another chain', () async {
    rest
      ..addList('t1', 'Casa', type: 'todo')
      ..addList('t2', 'Lavoro', type: 'todo')
      ..addList('t3', 'Gruppo', type: 'todo', group: 'g1');
    final c = await open();
    await send(c, 'A');
    await goInside(c, c.tasks.single);
    await c.chooseList(const CaptureList(id: 't2', title: 'Lavoro'));
    expect((c.tasks, c.entity.task.parent), (const <CapturedTask>[], null));
    await send(c, 'B');
    expect((rest.tasks.last['document_id'], rest.tasks.last['parent_task_id']), ('t2', null));
    await goInside(c, c.tasks.single);
    await c.moveTo('g1');
    await settle();
    expect((c.tasks, c.entity.task.parent), (const <CapturedTask>[], null));
  });

  test('what was chosen survives on the device', () {
    final draft = EntityDraft(
      kind: CaptureKind.task,
      task: TaskChoices(
        due: DateTime(2027, 1, 2),
        priority: TaskPriority.urgent,
        parent: const TaskParent(id: 'x', title: 'X'),
      ),
    );
    expect(EntityDraft.fromJson(draft.toJson()), draft);
  });
}
