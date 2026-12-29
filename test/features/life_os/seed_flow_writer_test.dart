import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/domain/services/flow_tree.dart';
import 'package:solducci/features/life_os/domain/services/seed_flow_writer.dart';

import 'seed_capture_fakes.dart';

void main() {
  late FakeServer server;
  late SeedFlowWriter writer;
  final root = entity('root', title: 'Radice');

  setUp(() {
    server = FakeServer()..entities[root.id] = root;
    writer = SeedFlowWriter(
      root: root,
      entityRepository: server.entityRepository,
      relationRepository: server.relationRepository,
    );
  });

  void add(String id, {String parent = 'root'}) =>
      writer.addChild(entity(id), parentId: parent, orderIndex: 1);

  List<String?> childrenOf(String id) =>
      server.entities[id]!.blocks.map((b) => b.linkedEntityId).toList();

  test('five quick additions are all stored, in order', () async {
    for (var i = 1; i <= 5; i++) {
      add('c$i');
    }
    await writer.drain();

    expect(writer.hasPending || writer.hasFailures, isFalse);
    expect(childrenOf('root'), ['c1', 'c2', 'c3', 'c4', 'c5']);
    expect(server.entities['root']!.blocks.map((b) => b.position), [0, 1, 2, 3, 4]);
    expect(server.log.where((l) => l.startsWith('create')),
        ['create c1', 'create c2', 'create c3', 'create c4', 'create c5']);
  });

  test('several thoughts inside the same thought are all kept', () async {
    add('a');
    add('a1', parent: 'a');
    add('a2', parent: 'a');
    await writer.drain();
    expect(childrenOf('a'), ['a1', 'a2']);
    expect(childrenOf('root'), ['a']);
  });

  test('renaming does not undo additions, whatever the order', () async {
    add('a');
    writer.updateTitle('root', 'Radice nuova');
    add('b');
    writer.updateTitle('a', 'A nuovo');
    await writer.drain();
    expect(server.entities['root']!.title, 'Radice nuova');
    expect(childrenOf('root'), ['a', 'b']);
    expect(server.entities['a']!.title, 'A nuovo');
  });

  test('a failure is visible, does not stop the others, and can be retried', () async {
    server.answer = (op, subject) => subject == 'b' ? Answer.offline : Answer.ok;
    add('a');
    add('b');
    add('c');
    await writer.drain();

    expect(writer.failedCount, 1);
    expect(writer.hasFailed('b'), isTrue);
    expect(childrenOf('root'), ['a', 'c'], reason: 'never lists an unsaved child');

    server.answer = (_, __) => Answer.ok;
    await writer.retryFailed();
    expect(writer.hasFailures, isFalse);
    expect(childrenOf('root'), unorderedEquals(['a', 'b', 'c']));
  });

  test('a thought inside an unsaved one waits for it', () async {
    server.answer = (_, subject) => subject == 'a' ? Answer.offline : Answer.ok;
    add('a');
    add('a1', parent: 'a');
    await writer.drain();
    expect(writer.hasFailed('a1'), isTrue);
    expect(server.entities.containsKey('a1'), isFalse);

    server.answer = (_, __) => Answer.ok;
    await writer.retryFailed();
    expect(childrenOf('a'), ['a1']);
  });

  for (final operation in ['create', 'link', 'update']) {
    test('a lost "$operation" response does not duplicate anything on retry', () async {
      server.answer = (op, _) => op == operation ? Answer.lostResponse : Answer.ok;
      add('a');
      await writer.drain();
      expect(writer.hasFailed('a'), isTrue);

      server.answer = (_, __) => Answer.ok;
      await writer.retryFailed();
      expect(writer.hasFailures, isFalse);
      expect(server.entities.keys, unorderedEquals(['root', 'a']));
      expect(server.relations, hasLength(1));
      expect(childrenOf('root'), ['a']);
    });
  }

  test('links missing from the capture can be retried', () async {
    final project = entity('project');
    server.entities['project'] = project;
    writer.reportFailedLinks([childOf(project)]);
    expect(writer.hasFailed('root'), isTrue);

    await writer.retryFailed();
    expect(writer.hasFailures, isFalse);
    expect(server.relations.single.targetId, 'project');
    expect(childrenOf('project'), ['root']);
  });

  group('moving', () {
    Map<String, String> parents() =>
        {for (final r in server.relations) r.sourceId: r.targetId};
    List<String> ordered(String parent) => (server.relations
            .where((r) => r.targetId == parent)
            .toList()
          ..sort((a, b) =>
              (a.metadata['order_index'] as int).compareTo(b.metadata['order_index'] as int)))
        .map((r) => r.sourceId)
        .toList();
    void move(String id, String from, String to, List<String> siblings) =>
        writer.moveChild(id, fromParentId: from, parentId: to, siblings: siblings);

    setUp(() async {
      add('a');
      add('b');
      add('a1', parent: 'a');
      await writer.drain();
    });

    test('into another thought: link and living block change parent, content stays', () async {
      final block = server.entities['root']!.blocks.first;
      move('a', 'root', 'b', ['a']);
      await writer.drain();

      expect(writer.hasFailures, isFalse);
      expect(parents(), {'a': 'b', 'b': 'root', 'a1': 'a'});
      expect(server.relations, hasLength(3));
      expect(childrenOf('root'), ['b']);
      expect(childrenOf('b'), ['a']);
      expect(childrenOf('a'), ['a1']);
      expect(server.entities['b']!.blocks.single.id, block.id, reason: 'the same block moves');
      expect(server.entities['root']!.blocks.single.position, 0);
    });

    test('out, between two others, in the given order', () async {
      move('a1', 'a', 'root', ['a', 'a1', 'b']);
      await writer.drain();
      expect(childrenOf('a'), isEmpty);
      expect(childrenOf('root'), ['a', 'a1', 'b']);
      expect(ordered('root'), ['a', 'a1', 'b']);
      expect(server.entities['root']!.blocks.map((b) => b.position), [0, 1, 2]);
    });

    test('within the same parent only the order changes', () async {
      move('b', 'root', 'root', ['b', 'a']);
      await writer.drain();
      expect(childrenOf('root'), ['b', 'a']);
      expect(ordered('root'), ['b', 'a']);
      expect(server.relations, hasLength(3));
    });

    test('blocks that are not children keep their place', () async {
      final note = EntityBlock(id: 'note', content: 'Nota', createdAt: DateTime(2026));
      final parent = root.copyWith(blocks: [
        note,
        for (final id in ['x', 'y'])
          EntityBlock(id: 'b$id', content: id, createdAt: DateTime(2026), linkedEntityId: id),
      ]);
      final placed = parent.withChildBlockPlaced(parent.childBlock('y')!, ['y', 'x']);
      expect(placed.blocks.map((b) => b.id), ['note', 'by', 'bx']);
    });

    for (final answer in [Answer.offline, Answer.lostResponse]) {
      for (final operation in ['link', 'unlink', 'relink', 'update']) {
        test('${answer.name} on "$operation" loses nothing and is completed by a retry', () async {
          server.answer = (op, _) => op == operation ? answer : Answer.ok;
          move('a', 'root', 'b', ['a']);
          move('a1', 'a', 'root', ['a1', 'b']);
          await writer.drain();
          expect(writer.hasFailures, isTrue);
          expect(server.relations.map((r) => r.sourceId).toSet(), {'a', 'b', 'a1'},
              reason: 'nobody is left without a parent');

          server.answer = (_, __) => Answer.ok;
          await writer.retryFailed();
          expect(writer.hasFailures, isFalse);
          expect(parents(), {'a': 'b', 'b': 'root', 'a1': 'root'});
          expect(server.relations, hasLength(3));
          expect(childrenOf('root'), ['a1', 'b']);
          expect(childrenOf('b'), ['a']);
          expect(childrenOf('a'), isEmpty);
        });
      }
    }

    test('a move waits for the thought and for its destination to be stored', () async {
      server.answer = (_, subject) => subject == 'c' ? Answer.offline : Answer.ok;
      add('c');
      move('a', 'root', 'c', ['a']);
      await writer.drain();
      expect(writer.hasFailed('a'), isTrue);
      expect(parents()['a'], 'root');

      server.answer = (_, __) => Answer.ok;
      await writer.retryFailed();
      expect(parents()['a'], 'c');
      expect(childrenOf('c'), ['a']);
    });

    test('the order given by a move holds for a sibling stored later', () async {
      server.answer = (_, subject) => subject == 'c' ? Answer.offline : Answer.ok;
      add('c');
      move('a', 'root', 'root', ['c', 'b', 'a']);
      await writer.drain();
      server.answer = (_, __) => Answer.ok;
      await writer.retryFailed();
      expect(childrenOf('root'), ['c', 'b', 'a']);
      expect(ordered('root'), ['c', 'b', 'a']);
    });

    group('retried after the tree changed elsewhere', () {
      Future<void> elsewhere(String id, String parent) async {
        final old = server.relations.indexWhere((r) => r.sourceId == id);
        server.relations[old] = server.relations[old].copyWith(targetId: parent);
      }

      setUp(() async {
        server.answer = (_, __) => Answer.offline;
        move('b', 'root', 'a', ['a1', 'b']);
        await writer.drain();
        server.answer = (_, __) => Answer.ok;
      });

      test('it never closes a loop', () async {
        await elsewhere('a', 'b');
        await writer.retryFailed();
        expect(writer.hasFailures, isFalse);
        expect(parents(), {'a': 'b', 'b': 'root', 'a1': 'a'});
      });

      test('it does not add a second parent', () async {
        await elsewhere('b', 'a1');
        await writer.retryFailed();
        expect(writer.hasFailures, isFalse);
        expect(server.relations.where((r) => r.sourceId == 'b').single.targetId, 'a1');
      });
    });

    test('an unfinished move survives the process', () async {
      Map<String, dynamic>? kept;
      Future<void> keep(Map<String, dynamic>? snapshot) async =>
          kept = snapshot == null ? null : jsonDecode(jsonEncode(snapshot)) as Map<String, dynamic>;
      final first = SeedFlowWriter(
        root: server.entities['root']!,
        entityRepository: server.entityRepository,
        relationRepository: server.relationRepository,
        onPersist: keep,
      );
      server.answer = (_, __) => Answer.offline;
      first.addChild(entity('c'), parentId: 'root', orderIndex: 3);
      first.moveChild('c', fromParentId: 'root', parentId: 'root', siblings: ['c', 'a', 'b']);
      await first.drain();

      server.answer = (_, __) => Answer.ok;
      final restored = SeedFlowWriter.restore(
        kept!,
        entityRepository: server.entityRepository,
        relationRepository: server.relationRepository,
        onPersist: keep,
      );
      await restored.retryFailed();
      expect(restored.hasFailures, isFalse);
      expect(childrenOf('root'), ['c', 'a', 'b']);
      expect(ordered('root'), ['c', 'a', 'b']);
      expect(kept, isNull);
    });
  });
}
