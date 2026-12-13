import 'package:flutter_test/flutter_test.dart';
import 'package:solducci/features/life_os/domain/services/seed_capture_service.dart';

import 'seed_capture_fakes.dart';

void main() {
  late FakeServer server;
  late SeedCaptureService service;
  final project = entity('project', title: 'Progetto');

  SeedDraft draft({String title = 'Pensiero', String? groupId}) => SeedDraft(
        seedId: 'seed',
        userId: 'user-1',
        groupId: groupId,
        title: title,
        mentions: [childOf(project)],
      );

  setUp(() {
    server = FakeServer()..entities[project.id] = project;
    service = SeedCaptureService(
      entityRepository: server.entityRepository,
      relationRepository: server.relationRepository,
    );
  });

  void expectStoredOnce({String title = 'Pensiero'}) {
    expect(server.entities.keys, unorderedEquals(['project', 'seed']));
    expect(server.entities['seed']!.title, title);
    expect(server.relations, hasLength(1));
    expect(server.entities['project']!.blocks.map((b) => b.linkedEntityId), ['seed']);
  }

  test('stores seed, link and the parent living block', () async {
    final result = await service.capture(draft());
    expect(result.status, SeedCaptureStatus.saved);
    expectStoredOnce();
  });

  test('stores the seed in the chosen group, or as personal', () async {
    await service.capture(draft(groupId: 'group-1'));
    expect(server.entities['seed']!.groupId, 'group-1');

    server.entities.remove('seed');
    await service.capture(draft());
    expect(server.entities['seed']!.groupId, isNull);
  });

  test('nothing is stored while offline, and a retry stores it once', () async {
    server.answer = (_, __) => Answer.offline;
    expect((await service.capture(draft())).status, SeedCaptureStatus.failed);
    expect(server.entities.containsKey('seed'), isFalse);

    server.answer = (_, __) => Answer.ok;
    expect((await service.capture(draft(), isRetry: true)).status, SeedCaptureStatus.saved);
    expectStoredOnce();
  });

  for (final operation in ['create', 'link', 'update']) {
    test('a lost "$operation" response does not duplicate anything on retry', () async {
      server.answer = (op, _) => op == operation ? Answer.lostResponse : Answer.ok;
      final first = await service.capture(draft());
      expect(first.status, isNot(SeedCaptureStatus.saved));

      server.answer = (_, __) => Answer.ok;
      final second = await service.capture(draft(), isRetry: true);
      expect(second.status, SeedCaptureStatus.saved);
      expectStoredOnce();
    });
  }

  test('text corrected before the retry replaces the one already stored', () async {
    server.answer = (op, _) => op == 'create' ? Answer.lostResponse : Answer.ok;
    await service.capture(draft(title: 'Pensero'));

    server.answer = (_, __) => Answer.ok;
    await service.capture(draft(title: 'Pensiero'), isRetry: true);
    expectStoredOnce();
  });

  test('a missing link is reported, not hidden', () async {
    server.answer = (op, _) => op == 'link' ? Answer.offline : Answer.ok;
    final result = await service.capture(draft());
    expect(result.status, SeedCaptureStatus.partial);
    expect(result.seed!.id, 'seed');
    expect(result.failedMentions, [childOf(project)]);
  });

  test('a parent deleted in the meantime does not fail the capture', () async {
    server.entities.remove('project');
    final result = await service.capture(draft());
    expect(result.status, SeedCaptureStatus.saved);
  });
}
