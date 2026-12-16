import 'package:flutter_test/flutter_test.dart';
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
}
