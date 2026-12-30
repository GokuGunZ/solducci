import 'package:flutter_test/flutter_test.dart';
import 'package:solducci/features/life_os/domain/capture/capture_dates.dart';
import 'package:solducci/features/life_os/domain/capture/capture_plan.dart';
import 'package:solducci/features/life_os/domain/capture/capture_reader.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/domain/services/meta_entities.dart';
import 'package:solducci/features/life_os/domain/services/seed_capture_service.dart';

import 'support/in_memory_repos.dart';

/// Wednesday 2026-12-23.
final _now = DateTime(2026, 12, 23, 18, 30);

class _FakeTasks implements EntityTaskGateway {
  final List<({String entity, String title, String? parent, DateTime? due, String id})> created = [];
  final Set<String> done = {};

  /// Title that fails once, as with the network gone.
  String? failOnce;

  @override
  Future<EntityTaskItem> create(String entityId, String title, {String? parentTaskId, DateTime? dueDate}) async {
    if (title == failOnce) {
      failOnce = null;
      throw StateError('offline');
    }
    final id = 't${created.length}';
    created.add((entity: entityId, title: title, parent: parentTaskId, due: dueDate, id: id));
    return EntityTaskItem(id: id, title: title, dueDate: dueDate);
  }

  /// All or none, like the real one.
  @override
  Future<void> storeTasks(String entityId, List<EntityTaskItem> tasks) async {
    if (tasks.any((t) => t.title == failOnce)) {
      failOnce = null;
      throw StateError('offline');
    }
    for (final t in tasks) {
      if (created.any((c) => c.id == t.id)) continue;
      created.add((entity: entityId, title: t.title, parent: t.parentId, due: t.dueDate, id: t.id));
      if (t.isDone) done.add(t.id);
    }
  }

  @override
  Future<Map<String, List<EntityTaskItem>>> tasksForAll(List<String> entityIds) async =>
      {for (final id in entityIds) id: await tasksFor(id)};

  @override
  Future<void> setDone(String taskId, bool done) async => done ? this.done.add(taskId) : this.done.remove(taskId);

  @override
  Future<List<EntityTaskItem>> tasksFor(String entityId) async => [
        for (final t in created)
          if (t.entity == entityId)
            EntityTaskItem(id: t.id, title: t.title, parentId: t.parent, isDone: done.contains(t.id)),
      ];
}

LifeEntity _entity(String id, String title, {SemanticRole role = SemanticRole.project}) => LifeEntity(
      id: id,
      userId: 'u',
      title: title,
      semanticRole: role,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );

SeedMention _chip(LifeEntity e, {RelationType type = RelationType.partOf, bool leading = true}) => SeedMention(
      entityId: e.id,
      entityTitle: e.title,
      role: e.semanticRole,
      relationType: type,
      isLeadingTag: leading,
    );

void main() {
  group('CaptureDates', () {
    DateTime? p(String raw) => CaptureDates.parse(raw, _now);

    test('words, weekdays and offsets', () {
      expect(p('oggi'), DateTime(2026, 12, 23));
      expect(p('domani'), DateTime(2026, 12, 24));
      expect(p('dopodomani'), DateTime(2026, 12, 25));
      expect(p('ven'), DateTime(2026, 12, 25));
      expect(p('venerdì'), DateTime(2026, 12, 25));
      expect(p('mer'), DateTime(2026, 12, 30), reason: 'today is Wednesday: the next one');
      expect(p('+3g'), DateTime(2026, 12, 26));
      expect(p('+2s'), DateTime(2027, 1, 6));
      expect(p('+2m'), DateTime(2027, 2, 23));
    });

    test('calendar dates', () {
      expect(p('2027-01-15'), DateTime(2027, 1, 15));
      expect(p('2027-02'), DateTime(2027, 2, 28), reason: 'a month is its last day');
      expect(p('15/01'), DateTime(2027, 1, 15), reason: 'already past this year');
      expect(p('28/12'), DateTime(2026, 12, 28));
      expect(p('1/3/2028'), DateTime(2028, 3, 1));
    });

    test('not dates', () {
      for (final raw in ['', 'presto', '2027-13', '31/02/2027', '+3x', 'marzo']) {
        expect(p(raw), isNull, reason: raw);
      }
      expect(CaptureDates.format(DateTime(2027, 2, 5)), '2027-02-05');
    });
  });

  group('CaptureReader: phase 5 symbols', () {
    test('header: nature, posture, progress, date', () {
      final r = CaptureReader.read('@Solducci/Moduli\n!progetto ~esecuzione %40\nLifeOS\n#Priorità:Alta ^2027-02');
      expect(r.nature, SemanticRole.project);
      expect(r.posture, OperationMode.execution);
      expect(r.progress, 40);
      expect(r.title, 'LifeOS');
      expect(r.entityDate, '2027-02');
      expect(r.body, isEmpty, reason: 'a line of only tags and dates adds no line');
    });

    test('an unknown value makes the line a title, not a header', () {
      final r = CaptureReader.read('!importante da fare\naltro');
      expect(r.title, '!importante da fare');
      expect(r.nature, isNull);
      expect(CaptureReader.read('%200 giri').title, '%200 giri');
      expect(CaptureReader.read('~~barrato~~').title, '~~barrato~~');
    });

    test('link modifiers', () {
      final r = CaptureReader.read('@~Spese @!Backend\nTitolo con @~Tempo e @!Auth');
      expect([for (final l in r.links) (l.name, l.modifier, l.isOwner)], [
        ('Spese', LinkModifier.weak, false),
        ('Backend', LinkModifier.blocker, false),
        ('Tempo', LinkModifier.weak, false),
        ('Auth', LinkModifier.blocker, false),
      ]);
      expect(r.owner, isNull);
    });

    test('typed lines and indentation', () {
      final r = CaptureReader.read([
        'LifeOS ^ven',
        '?Come convivono collezioni e nature',
        '=Collezioni come entità',
        '[ ] Mappa genitori ^domani',
        '  [x] Indice',
        '"Il modo migliore"',
        'https://example.com/x',
        r'$12.50 hosting',
        r'\?non una domanda',
        '?? anche questo testo',
        'Testo con ^domani dentro',
      ].join('\n'));
      expect(r.title, 'LifeOS');
      expect(r.entityDate, 'ven');
      expect([for (final l in r.body) (l.kind, l.text, l.indent)], [
        (CaptureLineKind.question, 'Come convivono collezioni e nature', 0),
        (CaptureLineKind.decision, 'Collezioni come entità', 0),
        (CaptureLineKind.task, 'Mappa genitori', 0),
        (CaptureLineKind.doneTask, 'Indice', 1),
        (CaptureLineKind.source, 'Il modo migliore', 0),
        (CaptureLineKind.source, 'https://example.com/x', 0),
        (CaptureLineKind.expense, r'$12.50 hosting', 0),
        (CaptureLineKind.text, '?non una domanda', 0),
        (CaptureLineKind.text, '?? anche questo testo', 0),
        (CaptureLineKind.text, 'Testo con ^domani dentro', 0),
      ]);
      expect(r.body[2].dates, ['domani']);
      expect(r.tree[2].children.single.line.text, 'Indice');
    });

    test('a typed first line means no title: an addition', () {
      final r = CaptureReader.read('@LifeOS\n?Si vedono nel grafo?\n=Blocchi tipizzati');
      expect(r.title, isNull);
      expect(r.isAddition, isTrue);
      expect(r.body.length, 2);
    });

    test('--- splits into captures sharing the header', () {
      final parts = CaptureReader.readAll('@Solducci/Moduli\nSpese\n---\nTempo\n---\n\n---\nLifeOS');
      expect(parts.map((p) => p.title), ['Spese', 'Tempo', 'LifeOS']);
      for (final p in parts) {
        expect(p.owner!.name, 'Solducci');
        expect(p.collections.single.name, 'Moduli');
      }
      expect(CaptureReader.readAll('solo testo').single.title, 'solo testo');
      expect(CaptureReader.readAll('  '), isEmpty);
    });
  });

  group('CapturePlan', () {
    CapturePlan plan(String text) => CapturePlan.of(CaptureReader.read(text), now: _now);

    test('spec example: full capture', () {
      final p = plan([
        '@Solducci/Moduli',
        '!progetto ~esecuzione',
        'LifeOS',
        '#Priorità:Alta ^2027-02',
        '?Come convivono collezioni e nature',
        '=Collezioni come entità, perché devono poter crescere',
        '[ ] Mappa genitori completa',
        '  Vista radici',
        '  Vista in linea',
      ].join('\n'));
      expect(p.title, 'LifeOS');
      expect(p.deadline, DateTime(2027, 2, 28));
      expect(p.items, const [
        PlannedBlock(BlockKind.question, 'Come convivono collezioni e nature', status: BlockStatus.open),
        PlannedBlock(BlockKind.decision, 'Collezioni come entità, perché devono poter crescere'),
        PlannedTask('Mappa genitori completa', subtasks: [PlannedTask('Vista radici'), PlannedTask('Vista in linea')]),
      ]);
      final e = p.applyTo(_entity('x', 'LifeOS', role: SemanticRole.seed));
      expect(e.semanticRole, SemanticRole.project);
      expect(e.currentMode, OperationMode.execution);
      expect(e.properties.map((p) => (p.key, p.displayValue)), containsAll([
        ('priority', 'Alta'),
        ('deadline', '2027-02-28'),
      ]));
    });

    test('indentation: answers, motivations, children', () {
      final p = plan([
        'Idea',
        '  figlio sotto il titolo',
        '?Domanda',
        '  risposta',
        '=Decisione',
        '  perché sì',
        'Ramo',
        '  foglia',
        '    ?domanda della foglia',
        'testo semplice',
      ].join('\n'));
      expect(p.items, const [
        PlannedChild('figlio sotto il titolo'),
        PlannedBlock(BlockKind.question, 'Domanda', status: BlockStatus.answered, answer: 'risposta'),
        PlannedBlock(BlockKind.decision, 'Decisione\nperché sì'),
        PlannedChild('Ramo', [
          PlannedChild('foglia', [PlannedBlock(BlockKind.question, 'domanda della foglia', status: BlockStatus.open)]),
        ]),
        PlannedBlock(BlockKind.text, 'testo semplice'),
      ]);
    });

    test('plain captures keep the old path', () {
      expect(plan('Comprare il pane #Urgente').isPlain, isTrue);
      expect(plan('Comprare il pane\nintegrale').isPlain, isFalse);
      expect(plan('Comprare il pane ^domani').isPlain, isFalse);
    });

    test('no owner: a seed called like the first line, which stays what it is', () {
      final p = plan('?Prima domanda\n=Una decisione').withTitleFromBody(now: _now);
      expect(p.title, 'Prima domanda');
      expect(p.items, const [
        PlannedBlock(BlockKind.question, 'Prima domanda', status: BlockStatus.open),
        PlannedBlock(BlockKind.decision, 'Una decisione'),
      ]);
      final task = plan('[ ] Pile ^2027-01-15\n  [x] Vedere quali').withTitleFromBody(now: _now);
      expect(task.title, 'Pile');
      expect(task.items, [
        PlannedTask('Pile', dueDate: DateTime(2027, 1, 15), subtasks: const [
          PlannedTask('Vedere quali', done: true),
        ]),
      ]);
      final expense = plan(r'$12 cena').withTitleFromBody(now: _now);
      expect(expense.title, r'$12 cena');
      expect(expense.items, isEmpty);
    });
  });

  group('SeedCaptureService: structured capture', () {
    late InMemoryEntities entities;
    late InMemoryRelations relations;
    late _FakeTasks tasks;
    late SeedCaptureService service;

    setUp(() {
      entities = InMemoryEntities();
      relations = InMemoryRelations();
      tasks = _FakeTasks();
      service = SeedCaptureService(entityRepository: entities, relationRepository: relations, taskGateway: tasks);
      for (final e in [
        _entity('sol', 'Solducci'),
        _entity('mod', 'Moduli', role: SemanticRole.collection),
        _entity('life', 'LifeOS'),
        _entity('auth', 'Auth'),
      ]) {
        entities.store[e.id] = e;
      }
    });

    SeedDraft draft(String text, {List<SeedMention> mentions = const []}) =>
        SeedDraft(seedId: 'seed-1', userId: 'u', title: text, mentions: mentions);

    test('after a failure the text is to be sent again, and nothing is repeated', () async {
      const text = 'Tempo\n[ ] Timer\n  [ ] Pulsante\n  [ ] Suono';
      tasks.failOnce = 'Suono';
      final first = await service.capture(draft(text));
      expect(first.status, SeedCaptureStatus.partial);
      expect(first.isIncomplete, isTrue);
      expect(first.isDone, isFalse);
      final again = await service.capture(draft(text), isRetry: true);
      expect(again.status, SeedCaptureStatus.saved);
      expect([for (final t in tasks.created) (t.title, t.parent)], [
        ('Timer', null),
        ('Pulsante', tasks.created.first.id),
        ('Suono', tasks.created.first.id),
      ]);
    });

    test('new seed: typed owner, home collection, blocks, tasks, children', () async {
      final result = await service.capture(draft([
        '@Solducci/Moduli',
        '!progetto',
        'Tempo',
        '?Come misuro?',
        '[ ] Timer ^domani',
        '  [x] Pulsante',
        'Viste',
        '  Giorno',
        'Bloccato da @!Auth',
      ].join('\n')));
      expect(result.status, SeedCaptureStatus.saved);
      final seed = entities.store['seed-1']!;
      expect(seed.title, 'Tempo');
      expect(seed.semanticRole, SemanticRole.project);
      expect(seed.blocks.where((b) => b.linkedEntityId == null).map((b) => (b.kind, b.content)), [
        (BlockKind.question, 'Come misuro?'),
        (BlockKind.text, 'Bloccato da @!Auth'),
      ]);

      final out = {for (final r in relations.store.where((r) => r.sourceId == 'seed-1')) r.targetId: r};
      expect(out['sol']!.relationType, RelationType.partOf);
      expect(out['mod']!.relationType, RelationType.memberOf);
      expect(out['mod']!.metadata['home'], true);
      expect(out['auth']!.relationType, RelationType.relatesTo);
      expect(out['auth']!.isBlocker, isTrue);
      expect(entities.store['sol']!.blocks.single.linkedEntityId, 'seed-1');

      expect([for (final t in tasks.created) (t.entity, t.title, t.parent, t.due)], [
        ('seed-1', 'Timer', null, DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day + 1)),
        ('seed-1', 'Pulsante', tasks.created.first.id, null),
      ]);
      expect(tasks.done, {for (final t in tasks.created) t.id},
          reason: 'as in the task module, a task is done with its last sub-task');

      // "Viste" with "Giorno" under it: two seeds, one inside the other.
      final viste = result.created.firstWhere((e) => e.title == 'Viste');
      final giorno = result.created.firstWhere((e) => e.title == 'Giorno');
      expect(relations.store.any((r) => r.sourceId == viste.id && r.targetId == 'seed-1'), isTrue);
      expect(relations.store.any((r) => r.sourceId == giorno.id && r.targetId == viste.id), isTrue);
      expect(entities.store['seed-1']!.blocks.last.linkedEntityId, viste.id);
      expect(result.isStructured, isTrue);
    });

    test('a retry stores nothing twice', () async {
      const text = '@Solducci\nTempo\n?Come misuro?\n[ ] Timer\nViste\n  Giorno';
      await service.capture(draft(text));
      final counts = (entities.store.length, relations.store.length, tasks.created.length);
      final again = await service.capture(draft(text), isRetry: true);
      expect(again.status, SeedCaptureStatus.saved);
      expect((entities.store.length, relations.store.length, tasks.created.length), counts);
      expect(entities.store['seed-1']!.blocks.length, 2, reason: 'a question and the block of "Viste"');
    });

    test('no title: blocks are added to the owner (typed or chip)', () async {
      final result = await service.capture(draft('@LifeOS\n?Si vedono nel grafo?\n=Blocchi tipizzati\n  perché spariscono\n[ ] Tipo ai blocchi'));
      expect(result.appendedTo!.id, 'life');
      expect(result.seed!.id, 'life');
      expect(result.created, isEmpty);
      expect(entities.store.containsKey('seed-1'), isFalse);
      expect(entities.store['life']!.blocks.map((b) => (b.kind, b.content)), [
        (BlockKind.question, 'Si vedono nel grafo?'),
        (BlockKind.decision, 'Blocchi tipizzati\nperché spariscono'),
      ]);
      expect(tasks.created.single.entity, 'life');

      // Same with the owner picked as a chip (the bar takes "@LifeOS" out).
      final viaChip = await service.capture(
        SeedDraft(seedId: 'seed-2', userId: 'u', title: '?Seconda domanda', mentions: [_chip(entities.store['life']!)]),
      );
      expect(viaChip.appendedTo!.id, 'life');
      expect(entities.store['life']!.blocks.length, 3);
      expect(relations.store.where((r) => r.sourceId == 'life'), isEmpty);
    });

    test('--- creates one seed per part, each with the header', () async {
      final result = await service.capture(draft('@Solducci\nSpese\n---\nTempo\n---\nLifeOS nuovo'));
      expect(result.created.map((e) => e.title), ['Spese', 'Tempo', 'LifeOS nuovo']);
      expect(result.created.first.id, 'seed-1');
      for (final e in result.created) {
        expect(relations.store.any((r) => r.sourceId == e.id && r.targetId == 'sol'), isTrue);
      }
      expect(entities.store['sol']!.blocks.length, 3);
    });

    test('unknown or ambiguous names stay as text and are reported', () async {
      entities.store['sol2'] = _entity('sol2', 'solducci');
      final result = await service.capture(draft('@Solducci\nTitolo\ncon @Nessuno'));
      expect(result.status, SeedCaptureStatus.saved);
      expect(result.unresolvedNames, containsAll(['Solducci', 'Nessuno']));
      expect(relations.store.where((r) => r.sourceId == 'seed-1'), isEmpty);
    });

    test('without the task module tasks are kept as text', () async {
      final noTasks = SeedCaptureService(entityRepository: entities, relationRepository: relations);
      await noTasks.capture(draft('Spesa\n[ ] Latte\n  [x] Intero'));
      expect(entities.store['seed-1']!.blocks.map((b) => b.content), ['[ ] Latte', '  [x] Intero']);
    });

    test('a single line with tags is stored as before', () async {
      final result = await service.capture(draft('Comprare il pane #Urgente'));
      expect(result.isStructured, isFalse);
      expect(entities.store['seed-1']!.title, 'Comprare il pane');
    });
  });
}
