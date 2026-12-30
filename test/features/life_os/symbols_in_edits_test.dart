import 'package:flutter_test/flutter_test.dart';
import 'package:solducci/features/life_os/domain/capture/capture_reader.dart';
import 'package:solducci/features/life_os/domain/capture/written_text.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/domain/services/meta_entities.dart';
import 'package:solducci/features/life_os/domain/services/seed_capture_service.dart';

import 'support/in_memory_repos.dart';

class _Tasks implements CapturedTaskStore {
  final Map<String, Map<String, EntityTaskItem>> byEntity = {};
  bool fails = false;

  @override
  Future<void> storeTasks(String entityId, List<EntityTaskItem> tasks) async {
    if (fails) throw StateError('offline');
    byEntity.putIfAbsent(entityId, () => {}).addAll({for (final t in tasks) t.id: t});
  }

  List<String> titles(String id) => [...?byEntity[id]?.values.map((t) => t.title)];
}

/// [saved] with [added] typed at [at], one character at a time.
WrittenText typed(String saved, String added, {int at = 0}) {
  var w = WrittenText.saved(saved);
  for (var i = 0; i < added.length; i++) {
    final text = w.text.replaceRange(at + i, at + i, added[i]);
    w = w.edited(text, cursor: at + i + 1);
  }
  return w;
}

CaptureEdit read(WrittenText w, CaptureField field) =>
    CaptureEdit.of(w.text, field, written: w.isNew);

const _old = '? vecchio #Alta ^ven @Life !idea\n[ ] fatto?\n= così\n\\# e "x"';

void main() {
  group('what was written now', () {
    test('the equal character just typed is the new one', () {
      final w = WrittenText.saved('# a').edited('## a', cursor: 1);
      expect((w.isNew(0), w.isNew(1)), (true, false));
    });

    test('ranges follow later changes, and undoing leaves nothing new', () {
      var w = typed('uno due', '#x ', at: 4);
      w = w.edited('ZZ${w.text}', cursor: 2);
      expect(w.ranges, [(0, 2), (6, 9)]);
      expect(w.edited('uno due').ranges, isEmpty);
      expect(WrittenText.fromJson(w.toJson()), w);
    });

    test('deleting across a new part', () {
      final w = typed('abcd', 'XY', at: 2).edited('aYcd');
      expect(w.ranges, [(1, 2)]);
    });
  });

  group('changing a saved text', () {
    test('old symbols say nothing, whatever is written elsewhere', () {
      for (final field in CaptureField.values) {
        for (final at in [_old.length, 8]) {
          final edit = read(typed(_old, ' ciao', at: at), field);
          expect(edit.hasSymbols, isFalse, reason: '$field $at');
          expect(edit.text, _old.replaceRange(at, at, ' ciao'), reason: '$field $at');
        }
      }
    });

    test('a block turns into what is written at its start', () {
      for (final (symbol, kind) in [
        ('? ', BlockKind.question),
        ('= ', BlockKind.decision),
        ('"', BlockKind.source),
      ]) {
        final edit = read(typed('Il testo\nseconda riga', symbol), CaptureField.block);
        expect((edit.kind, edit.text, edit.reading.isEmpty), (kind, 'Il testo\nseconda riga', true));
      }
      final task = read(typed('Il testo', '[ ] '), CaptureField.block);
      expect((task.isGone, task.reading.body.single.text), (true, 'Il testo'));
    });

    test('typed lines added below become parts, the rest stays', () {
      final edit = read(typed('Il testo', '\n? Perché?\n[ ] Fare', at: 8), CaptureField.block);
      expect(edit.text, 'Il testo');
      expect(edit.reading.body.map((l) => l.kind), [CaptureLineKind.question, CaptureLineKind.task]);
    });

    test('a title: tags go, a leading ? stays', () {
      final edit = read(typed('Titolo', ' #Alta', at: 6), CaptureField.title);
      expect((edit.text, edit.reading.tags.single.raw), ('Titolo', 'Alta'));
      expect(read(typed('Titolo', '? '), CaptureField.title).text, '? Titolo');
      expect(read(typed('Titolo', '!idea '), CaptureField.title).reading.nature, SemanticRole.idea);
    });

    test('an undone symbol stays as text', () {
      final edit = read(typed('Il testo', r'\? '), CaptureField.block);
      expect((edit.text, edit.hasSymbols), ('? Il testo', false));
    });
  });

  group('a first line starting with a symbol', () {
    test('keeps the words after it', () {
      final tag = CaptureReader.read('#Importante questa cosa');
      expect((tag.title, tag.tags.single.raw), ('questa cosa', 'Importante'));
      final nature = CaptureReader.read('!progetto Solducci');
      expect((nature.title, nature.nature), ('Solducci', SemanticRole.project));
      final link = CaptureReader.read('@"Life OS" come va');
      expect((link.title, link.owner?.name), ('come va', 'Life OS'));
    });
  });

  group('stored', () {
    late InMemoryEntities entities;
    late InMemoryRelations relations;
    late _Tasks tasks;
    late SeedCaptureService service;

    LifeEntity entity(String id, String title, {List<EntityBlock> blocks = const [], String? group}) =>
        entities.store[id] = LifeEntity(
          id: id,
          userId: 'u',
          groupId: group,
          title: title,
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
          blocks: blocks,
        );

    EntityBlock block(String id, String text, {BlockKind kind = BlockKind.text, String? answer, BlockStatus? status, String? linked}) =>
        EntityBlock(
          id: id,
          content: text,
          position: 0,
          createdAt: DateTime(2026),
          kind: kind,
          status: status,
          answer: answer,
          linkedEntityId: linked,
        );

    Future<SeedCaptureResult> add(String text,
            {CaptureLineKind? lineKind, List<SeedMention> mentions = const [], String id = 'd', bool retry = false, String? group}) =>
        service.capture(
          SeedDraft(
            seedId: id,
            title: text,
            userId: 'u',
            groupId: group,
            into: 'x',
            lineKind: lineKind,
            mentions: mentions,
          ),
          isRetry: retry,
        );

    Future<SeedCaptureResult> change(CaptureField field, WrittenText w, {String? block, bool retry = false}) =>
        service.capture(
          SeedDraft(
            seedId: 'e',
            title: w.text,
            userId: 'u',
            into: 'x',
            change: TextChange(field, w, blockId: block),
          ),
          isRetry: retry,
        );

    setUp(() {
      entities = InMemoryEntities();
      relations = InMemoryRelations();
      tasks = _Tasks();
      service = SeedCaptureService(
        entityRepository: entities,
        relationRepository: relations,
        taskGateway: tasks,
      );
    });

    test('everything goes on the open entity, and nothing else is created', () async {
      entity('x', 'Aperta', blocks: [block('b', 'prima')]);
      entity('l', 'Life OS');
      final r = await add('!progetto ^2026-12-31\n? Perché?\nun pensiero su @"Life OS"\n[ ] Fare');
      expect(r.status, SeedCaptureStatus.saved);
      expect(entities.store.keys, ['x', 'l']);
      final x = entities.store['x']!;
      expect((x.title, x.semanticRole), ('Aperta', SemanticRole.project));
      expect(x.blocks.map((b) => (b.kind, b.content)).toList(), [
        (BlockKind.text, 'prima'),
        (BlockKind.question, 'Perché?'),
        (BlockKind.text, 'un pensiero su @"Life OS"'),
      ]);
      expect(tasks.titles('x'), ['Fare']);
      final link = relations.store.single;
      expect((link.sourceId, link.targetId, link.relationType), ('x', 'l', RelationType.relatesTo));
    });

    test('words after a symbol, and a name nobody has, are not lost', () async {
      entity('x', 'Aperta');
      await add('#Importante questa cosa');
      await add('@Nessuno', id: 'd2');
      expect(entities.store['x']!.blocks.map((b) => b.content), ['questa cosa', '@Nessuno']);
    });

    test('a new collection takes the open entity, at the top level', () async {
      entity('x', 'Aperta');
      await add('<Moduli');
      await add('<Moduli', retry: true);
      final c = entities.store.values.singleWhere((e) => e.isCollection);
      expect(c.title, 'Moduli');
      final link = relations.store.single;
      expect((link.sourceId, link.targetId, link.relationType), ('x', c.id, RelationType.memberOf));
      expect(link.metadata['home'], isTrue);
    });

    test('the kind of the page is implicit, another symbol wins', () async {
      entity('x', 'Aperta');
      await add('Perché?\n= Si fa', lineKind: CaptureLineKind.question);
      await add('Comprare', lineKind: CaptureLineKind.task, id: 'd2');
      expect(entities.store['x']!.blocks.map((b) => b.kind), [BlockKind.question, BlockKind.decision]);
      expect(tasks.titles('x'), ['Comprare']);
    });

    test('in a group what is created is of the group', () async {
      entity('x', 'Aperta', group: 'g');
      await add('Padre\n  figlio\n<Moduli', group: 'g');
      await add('<Altro', group: 'g', id: 'd2');
      expect(entities.store.values.map((e) => e.groupId).toSet(), {'g'});
      expect(entities.store.values.map((e) => e.title), containsAll(['Padre', 'figlio', 'Altro']));
    });

    test('interrupted at the tasks: the retry adds only what is missing', () async {
      entity('x', 'Aperta');
      tasks.fails = true;
      final first = await add('? Perché?\n[ ] Fare');
      expect((first.isIncomplete, first.isDone), (true, false));
      tasks.fails = false;
      final second = await add('? Perché?\n[ ] Fare', retry: true);
      expect(second.isDone, isTrue);
      expect(entities.store['x']!.blocks, hasLength(1));
      expect(tasks.titles('x'), ['Fare']);
    });

    test('a block changes kind and keeps everything else', () async {
      entity('x', 'Aperta', blocks: [
        block('q', 'Testo', kind: BlockKind.question, status: BlockStatus.answered, answer: 'sì', linked: 'z'),
        block('o', _old),
      ]);
      await change(CaptureField.block, typed('Testo', '= '), block: 'q');
      final b = entities.store['x']!.blocks;
      expect((b[0].id, b[0].kind, b[0].content), ('q', BlockKind.decision, 'Testo'));
      expect((b[0].status, b[0].answer, b[0].linkedEntityId), (BlockStatus.answered, 'sì', 'z'));
      expect((b[1].content, b[1].kind, b[1].updatedAt), (_old, BlockKind.text, null));
    });

    test('a block turned into a task goes only when the task is stored', () async {
      entity('x', 'Aperta', blocks: [block('b', 'Fare')]);
      tasks.fails = true;
      expect((await change(CaptureField.block, typed('Fare', '[ ] '), block: 'b')).isDone, isFalse);
      expect(entities.store['x']!.blocks.single.content, 'Fare');
      tasks.fails = false;
      expect((await change(CaptureField.block, typed('Fare', '[ ] '), block: 'b', retry: true)).isDone, isTrue);
      expect(entities.store['x']!.blocks, isEmpty);
      expect(tasks.titles('x'), ['Fare']);
    });

    test('one with a child or an answer stays beside the task', () async {
      entity('x', 'Aperta', blocks: [block('b', 'Fare', linked: 'z')]);
      await change(CaptureField.block, typed('Fare', '[ ] '), block: 'b');
      expect(entities.store['x']!.blocks.single.linkedEntityId, 'z');
      expect(tasks.titles('x'), ['Fare']);
    });

    test('old symbols in every field are stored back as they were', () async {
      for (final field in CaptureField.values) {
        entity('x', 'Aperta', blocks: [block('b', _old, kind: BlockKind.question, answer: _old)]);
        final w = WrittenText.saved(_old).edited('$_old!', cursor: _old.length + 1);
        await change(field, w, block: 'b');
        final x = entities.store['x']!;
        final now = switch (field) {
          CaptureField.title => x.title,
          CaptureField.description => x.description,
          CaptureField.block => x.blocks.single.content,
          CaptureField.answer => x.blocks.single.answer,
          CaptureField.note => ResumeNote.readFrom(x.customMetadata)?.text,
        };
        expect(now, '$_old!', reason: '$field');
        expect((x.semanticRole, x.properties.length, x.blocks.length), (SemanticRole.seed, 0, 1), reason: '$field');
      }
      expect(entities.store.keys, ['x']);
      expect(tasks.byEntity, isEmpty);
      expect(relations.store, isEmpty);
    });

    test('an answer keeps its words, typed lines also go on the entity', () async {
      entity('x', 'Aperta', blocks: [block('b', 'Q', kind: BlockKind.question, status: BlockStatus.open)]);
      await change(CaptureField.answer, typed('', 'Sì\n[ ] Fare'), block: 'b');
      final b = entities.store['x']!.blocks.single;
      expect((b.answer, b.status), ('Sì', BlockStatus.answered));
      expect(tasks.titles('x'), ['Fare']);
    });

    test('a chosen name of several words is linked once', () async {
      entity('x', 'Aperta');
      entity('l', 'Life OS');
      const m = SeedMention(
          entityId: 'l', entityTitle: 'Life OS', role: SemanticRole.seed, relationType: RelationType.relatesTo, isLeadingTag: false);
      final r = await add('vedi @Life OS e basta', mentions: [m]);
      await add('ancora @Life OS', mentions: [m], id: 'd2');
      expect(r.unresolvedNames, isEmpty);
      expect(relations.store, hasLength(1));
    });
  });
}
