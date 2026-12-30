import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:solducci/core/di/service_locator.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/domain/repositories/repositories.dart';
import 'package:solducci/features/life_os/domain/services/meta_entities.dart';
import 'package:solducci/features/life_os/domain/services/project_hierarchy_service.dart';
import 'package:solducci/features/life_os/presentation/controllers/entity_vitrine_cubit.dart';
import 'package:solducci/features/life_os/presentation/views/entity_vitrine_view.dart';
import 'package:solducci/features/life_os/presentation/views/life_os_explorer_view.dart';
import 'package:solducci/features/life_os/presentation/views/meta_entity_view.dart';
import 'package:solducci/features/life_os/presentation/widgets/chained_capture_overlay.dart';
import 'package:solducci/features/life_os/presentation/widgets/entity_connection_capture_sheet.dart';
import 'package:solducci/features/life_os/presentation/widgets/human_intention_action_sheet.dart';
import 'package:solducci/features/life_os/presentation/widgets/keyboard_dock.dart';
import 'package:solducci/features/life_os/presentation/widgets/living_block_card.dart';
import 'package:solducci/features/life_os/presentation/widgets/project_folder_view.dart';
import 'package:solducci/features/life_os/presentation/widgets/structured_capture_sheet.dart';

import 'support/in_memory_repos.dart';

class _Entities extends InMemoryEntities {
  int writes = 0;
  bool offline = false;

  Future<T> _write<T>(Future<T> Function() store) {
    if (offline) throw StateError('offline');
    writes++;
    return store();
  }

  @override
  Future<LifeEntity> createEntity(LifeEntity entity) => _write(() => super.createEntity(entity));

  @override
  Future<LifeEntity> updateEntity(LifeEntity entity) => _write(() => super.updateEntity(entity));

  LifeEntity named(String title) => store.values.singleWhere((e) => e.title == title);
}

class _NoOverlays implements UserEntityOverlayRepository {
  @override
  Future<UserEntityOverlay?> getOverlay(String entityId) async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Tasks implements CapturedTaskStore {
  final Map<String, List<EntityTaskItem>> byEntity = {};

  @override
  Future<void> storeTasks(String entityId, List<EntityTaskItem> tasks) async =>
      byEntity.putIfAbsent(entityId, () => []).addAll(tasks);
}

/// A text saved before symbols counted there.
const _old = 'Vecchio #Alta ^2026-01-01 @Altro !idea';

void main() {
  late _Entities entities;
  late InMemoryRelations relations;

  LifeEntity add(
    String id, {
    String? title,
    String? description,
    SemanticRole role = SemanticRole.idea,
    List<EntityBlock> blocks = const [],
    String? group,
  }) =>
      entities.store[id] = LifeEntity(
        id: id,
        userId: 'u',
        groupId: group,
        title: title ?? id,
        description: description,
        semanticRole: role,
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
        blocks: blocks,
      );

  EntityBlock block(String id, String text, {BlockKind kind = BlockKind.text, String? answer}) =>
      EntityBlock(
        id: id,
        content: text,
        createdAt: DateTime(2026),
        kind: kind,
        answer: answer,
        status: kind != BlockKind.question
            ? null
            : (answer == null ? BlockStatus.open : BlockStatus.answered),
      );

  setUp(() async {
    entities = _Entities();
    relations = InMemoryRelations();
    await getIt.reset();
    getIt
      ..registerSingleton<LifeEntityRepository>(entities)
      ..registerSingleton<EntityRelationRepository>(relations)
      ..registerSingleton<UserEntityOverlayRepository>(_NoOverlays());
  });
  tearDown(getIt.reset);

  Future<void> pump(WidgetTester tester, Widget home) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      builder: (_, child) => KeyboardDock(child: child!),
      home: home,
    ));
    await tester.pumpAndSettle();
  }

  Finder field(String hint) => find.widgetWithText(TextField, hint);

  /// Types [added] at [at] (at the end by default), keeping line breaks.
  Future<void> type(WidgetTester tester, Finder finder, String added, {int? at}) async {
    final inside = find.descendant(of: finder, matching: find.byType(TextField));
    final widget = tester.widget<TextField>(inside.evaluate().isEmpty ? finder : inside);
    widget.focusNode!.requestFocus();
    await tester.pump();
    final controller = widget.controller!;
    for (var i = 0; i < added.length; i++) {
      final place = (at ?? controller.text.length - i) + i;
      controller.value = TextEditingValue(
        text: controller.text.replaceRange(place, place, added[i]),
        selection: TextSelection.collapsed(offset: place + 1),
      );
    }
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  group('the page of an entity', () {
    Future<void> open(WidgetTester tester, String id) =>
        pump(tester, EntityVitrineView(entityId: id, showContextSwitcher: false));

    testWidgets('the composer adds what the symbols say, and tells it before', (tester) async {
      add('x', title: 'Giardino');
      await open(tester, 'x');
      final composer = field('Aggiungi qualcosa a questa entità...');
      await type(tester, composer, 'Una nota\n? Quando?\n= Subito\n^2027-02-01');
      expect(
        tester.widget<Text>(find.byKey(const Key('capture_preview'))).data,
        startsWith('Aggiunta a Giardino'),
      );
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await tester.pumpAndSettle();

      final saved = entities.store['x']!;
      expect(saved.blocks.map((b) => (b.kind, b.content)), [
        (BlockKind.text, 'Una nota'),
        (BlockKind.question, 'Quando?'),
        (BlockKind.decision, 'Subito'),
      ]);
      expect(saved.properties.single.key, 'deadline');
      expect(entities.store, hasLength(1));
      expect(tester.widget<TextField>(composer).controller!.text, isEmpty);
    });

    testWidgets('offline the text stays, and the retry adds it once', (tester) async {
      add('x');
      await open(tester, 'x');
      final composer = field('Aggiungi qualcosa a questa entità...');
      await type(tester, composer, '? Quando?');
      entities.offline = true;
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await tester.pumpAndSettle();
      expect(field('? Quando?'), findsOneWidget);
      entities.offline = false;
      // The message goes away from the button
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tap(tester, find.byIcon(Icons.arrow_upward_rounded));
      expect(entities.store['x']!.blocks.single.content, 'Quando?');
    });

    testWidgets('description: an old text only gains what is written now', (tester) async {
      final before = add('x', description: _old);
      await open(tester, 'x');
      final description = field(_old);
      await type(tester, description, '');
      FocusManager.instance.primaryFocus!.unfocus();
      await tester.pumpAndSettle();
      expect(entities.writes, 0);

      await type(tester, description, '\n%40');
      FocusManager.instance.primaryFocus!.unfocus();
      await tester.pumpAndSettle();
      final after = entities.store['x']!;
      expect(after.description, _old);
      expect(after.properties.map((p) => (p.key, p.value)), [('progress', 40)]);
      expect(after.semanticRole, before.semanticRole);
      expect(relations.store, isEmpty);
    });

    testWidgets('description: written and left at once, it is stored', (tester) async {
      add('x', description: 'Prima');
      await pump(tester, const Scaffold(body: Text('casa')));
      final context = tester.element(find.text('casa'));
      Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => const EntityVitrineView(entityId: 'x', showContextSwitcher: false),
      ));
      await tester.pumpAndSettle();
      await type(tester, field('Prima'), ' e dopo');
      Navigator.of(context).pop();
      await tester.pumpAndSettle();
      expect(entities.store['x']!.description, 'Prima e dopo');
    });

    testWidgets('a block: opened and saved nothing changes, a ? makes it a question',
        (tester) async {
      add('x', blocks: [block('b', _old)]);
      await open(tester, 'x');
      Future<void> edit() async {
        await tap(
          tester,
          find.descendant(
            of: find.byType(LivingBlockCard),
            matching: find.byIcon(Icons.more_vert_rounded),
          ),
        );
        await tap(tester, find.text('Modifica blocco'));
      }

      await edit();
      await tap(tester, find.text('Salva'));
      expect(entities.writes, 0);
      expect(find.text('Salva'), findsNothing);

      await edit();
      await type(tester, field(_old), '? ', at: 0);
      tester.view.viewInsets = const FakeViewPadding(bottom: 1200);
      await tester.pumpAndSettle();
      expect(field('Aggiungi qualcosa a questa entità...'), findsNothing,
          reason: 'it would cover the block');
      expect(find.text('Salva').hitTestable(), findsOneWidget);
      expect(find.text('Diventa una domanda'), findsOneWidget);
      await tap(tester, find.text('Salva'));
      final saved = entities.store['x']!.blocks.single;
      expect((saved.id, saved.kind, saved.content), ('b', BlockKind.question, _old));
      expect(entities.store['x']!.properties, isEmpty);
    });
  });

  testWidgets('the name: a tag goes on the entity, and picking a nature closes only the sheet',
      (tester) async {
    add('x', title: 'Orto');
    final cubit = EntityVitrineCubit(
      entityId: 'x',
      entityRepository: entities,
      relationRepository: relations,
      overlayRepository: _NoOverlays(),
      currentUserId: 'u',
    );
    addTearDown(cubit.close);
    await cubit.load();
    SemanticRole? picked;
    await pump(tester, const Scaffold(body: Text('casa')));
    EntityIdentityAndRoleSheet.show(
      tester.element(find.text('casa')),
      currentTitle: 'Orto',
      currentRole: SemanticRole.idea,
      onRename: cubit.write,
      onSelectRole: (role) => picked = role,
      source: cubit.symbolSource,
    );
    await tester.pumpAndSettle();
    await type(tester, field('Orto'), ' grande ^2027-02-01');
    await tap(tester, find.text('Progetto'));
    expect(picked, SemanticRole.project);
    expect(find.text('casa'), findsOneWidget);
    expect(find.byType(EntityIdentityAndRoleSheet), findsNothing);
    final saved = entities.store['x']!;
    expect((saved.title, saved.properties.single.key), ('Orto grande', 'deadline'));
  });

  testWidgets('questions: the kind is implicit, = wins; an unchanged answer writes nothing',
      (tester) async {
    add('x', blocks: [block('q', 'Come?', kind: BlockKind.question, answer: _old)]);
    final cubit = EntityVitrineCubit(
      entityId: 'x',
      entityRepository: entities,
      relationRepository: relations,
      overlayRepository: _NoOverlays(),
      currentUserId: 'u',
    );
    addTearDown(cubit.close);
    await cubit.load();
    await pump(
      tester,
      BlocProvider.value(value: cubit, child: const MetaEntityView(kind: MetaEntityKind.questions)),
    );
    await type(tester, find.byKey(const Key('meta_composer')), 'Quando\n= Domani');
    await tap(tester, find.byKey(const Key('meta_composer_send')));
    expect(entities.store['x']!.blocks.skip(1).map((b) => (b.kind, b.content)), [
      (BlockKind.question, 'Quando'),
      (BlockKind.decision, 'Domani'),
    ]);

    final writes = entities.writes;
    await tap(tester, find.byKey(const Key('question_filter_all')));
    Future<void> answer() async {
      await tap(
        tester,
        find.descendant(
          of: find.byKey(const Key('meta_item_q')),
          matching: find.byIcon(Icons.more_vert_rounded),
        ),
      );
      await tap(tester, find.text('Rispondi').last);
    }

    await answer();
    await tap(tester, find.byKey(const Key('answer_save')));
    expect(find.byKey(const Key('answer_field')), findsNothing);
    expect(entities.writes, writes);

    await answer();
    entities.offline = true;
    await type(tester, find.byKey(const Key('answer_field')), '!');
    await tap(tester, find.byKey(const Key('answer_save')));
    expect(find.byKey(const Key('answer_field')), findsOneWidget, reason: 'the text stays');
    entities.offline = false;
    await tap(tester, find.byKey(const Key('answer_save')));
    expect(entities.store['x']!.blocks.first.answer, '$_old!');
  });

  group('the flow', () {
    late _Tasks tasks;

    Future<void> open(WidgetTester tester, {String? group}) async {
      tasks = _Tasks();
      final root = add('root', title: 'Radice', role: SemanticRole.seed, group: group);
      await pump(
        tester,
        Scaffold(
          body: ChainedCaptureOverlay(
            initialSeed: root,
            entityRepository: entities,
            relationRepository: relations,
            taskStore: tasks,
            collections: const [],
            onDismiss: () {},
          ),
        ),
      );
    }

    Future<void> think(WidgetTester tester, String text) async {
      await type(tester, field('Aggiungi un pensiero al flusso evolutivo...'), text);
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await tester.pumpAndSettle();
    }

    testWidgets('a thought with symbols is a child with everything in it', (tester) async {
      await open(tester, group: 'g');
      await think(tester, '!progetto <Spese Comprare i semi\n? Dove?\n[ ] Andare');
      final child = entities.named('Comprare i semi');
      expect((child.semanticRole, child.groupId), (SemanticRole.project, 'g'));
      expect(child.blocks.single.content, 'Dove?');
      expect(tasks.byEntity[child.id]!.single.title, 'Andare');
      expect(entities.named('Spese').semanticRole, SemanticRole.collection);
      expect(
        relations.store.map((r) => (r.sourceId, r.relationType, r.targetId)),
        containsAll([
          (child.id, RelationType.partOf, 'root'),
          (child.id, RelationType.memberOf, entities.named('Spese').id),
        ]),
      );
      expect(entities.store['root']!.blocks.single.linkedEntityId, child.id);
      expect(find.text('Comprare i semi'), findsOneWidget);
    });

    testWidgets('a cancelled symbol is stored without its backslash', (tester) async {
      await open(tester);
      await think(tester, r'\#1 in classifica');
      final child = entities.named('#1 in classifica');
      expect(child.properties, isEmpty);
      expect(entities.store['root']!.blocks.single.content, '#1 in classifica');
    });

    testWidgets('without a title it goes on the seed, and it is told', (tester) async {
      await open(tester);
      await think(tester, '? Dove?\n[ ] Andare');
      expect(entities.store, hasLength(1));
      expect(entities.store['root']!.blocks.single.content, 'Dove?');
      expect(tasks.byEntity['root']!.single.title, 'Andare');
      expect(find.text('Aggiunta a Radice, 1 domanda, 1 task'), findsOneWidget);

      // What is added after does not take it away
      await think(tester, 'Un figlio');
      expect(entities.store['root']!.blocks.map((b) => b.content), ['Dove?', 'Un figlio']);
    });

    testWidgets('offline it is told on the seed, and the retry completes it', (tester) async {
      await open(tester);
      entities.offline = true;
      await think(tester, '? Dove?');
      expect(find.text('Riprova'), findsOneWidget);
      entities.offline = false;
      await tap(tester, find.text('Riprova'));
      expect(find.text('Riprova'), findsNothing);
      expect(entities.store['root']!.blocks.single.content, 'Dove?');
    });

    testWidgets('an edited title: unchanged writes nothing, a new symbol counts', (tester) async {
      await open(tester);
      await tap(tester, find.text('Modifica'));
      await tap(tester, find.text('Salva'));
      expect(entities.writes, 0);
      await tap(tester, find.text('Modifica'));
      await type(tester, field('Radice'), ' nuova ^2027-02-01');
      await tap(tester, find.text('Salva'));
      final saved = entities.store['root']!;
      expect((saved.title, saved.properties.single.key), ('Radice nuova', 'deadline'));
      expect(find.text('Radice nuova'), findsOneWidget);
    });
  });

  testWidgets('folders: the new element with its note', (tester) async {
    final root = add('p', title: 'Casa', role: SemanticRole.project);
    await pump(
      tester,
      Scaffold(
        body: ProjectFolderView(
          rootProject: root,
          entityRepository: entities,
          relationRepository: relations,
          hierarchyService: ProjectHierarchyService(
            entityRepository: entities,
            relationRepository: relations,
          ),
        ),
      ),
    );
    await tap(tester, find.byIcon(Icons.add).first);
    await type(tester, field('Titolo del nuovo elemento...'), 'Tetto\n? Chi?');
    await type(tester, field('Nota o contesto iniziale (opzionale)...'), 'Perde\n= Rifarlo');
    entities.offline = true;
    await tap(tester, find.text('Aggiungi Seme'));
    expect(field('Tetto\n? Chi?'), findsOneWidget);
    entities.offline = false;
    await tap(tester, find.text('Aggiungi Seme'));
    final child = entities.named('Tetto');
    expect(child.description, 'Perde');
    expect(child.blocks.map((b) => b.content), ['Chi?', 'Rifarlo']);
    expect(relations.store.single.targetId, 'p');
    expect(find.text('Titolo del nuovo elemento...'), findsNothing);
  });

  testWidgets('structured project: typed ideas go on it', (tester) async {
    await pump(
      tester,
      Scaffold(
        body: StructuredCaptureSheet(
          initialTitle: 'Festa ^2027-02-01',
          groupId: 'g',
          entityRepository: entities,
          relationRepository: relations,
        ),
      ),
    );
    final idea = field('Aggiungi una prima sotto-idea o nota...');
    for (final text in ['Musica #Alta', '? Dove?']) {
      await type(tester, idea, text);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
    }
    await tap(tester, find.text('Crea Progetto con 2 elementi'));
    final project = entities.named('Festa');
    expect((project.semanticRole, project.groupId), (SemanticRole.project, 'g'));
    expect(project.blocks.where((b) => b.isQuestion).single.content, 'Dove?');
    expect(relations.store.single.sourceId, entities.named('Musica').id);
    expect(entities.store, hasLength(2));
  });

  testWidgets('connect to: what is created has its contents', (tester) async {
    add('x', title: 'Orto');
    final cubit = EntityVitrineCubit(
      entityId: 'x',
      entityRepository: entities,
      relationRepository: relations,
      overlayRepository: _NoOverlays(),
      currentUserId: 'u',
    );
    addTearDown(cubit.close);
    await cubit.load();
    await pump(tester, const Scaffold(body: Text('casa')));
    EntityConnectionCaptureSheet.show(
      tester.element(find.text('casa')),
      parentEntity: entities.store['x']!,
      candidateEntities: const [],
      roleTemplates: const [],
      source: cubit.symbolSource,
      onCreate: (r) => cubit.createAndConnectEntity(
        title: r.newTitle!,
        submission: r.submission,
        role: r.newRole,
        relationType: r.option.relationType,
        metadata: r.option.metadata,
      ),
    );
    await tester.pumpAndSettle();
    await type(tester, find.byKey(const Key('connection_capture_input')), 'Pozzo\n? Quanto?');
    await tap(tester, find.byKey(const Key('connection_capture_submit')));
    final created = entities.named('Pozzo');
    expect(created.blocks.single.content, 'Quanto?');
    expect((relations.store.single.sourceId, relations.store.single.targetId), ('x', created.id));
    expect(find.byKey(const Key('connection_capture_input')), findsNothing);
  });

  testWidgets('a new collection, with its contents', (tester) async {
    await pump(
      tester,
      LifeOsExplorerView(entityRepository: entities, relationRepository: relations),
    );
    await tap(tester, find.byKey(const Key('explorer_new_collection')));
    await type(tester, find.byKey(const Key('new_collection_title')), 'Da leggere\n? Quali?');
    expect(find.text('Nuova collezione, 1 domanda'), findsOneWidget);
    await tap(tester, find.byKey(const Key('new_collection_save')));
    final created = entities.named('Da leggere');
    expect((created.semanticRole, created.currentMode), (SemanticRole.collection, null));
    expect(created.blocks.single.content, 'Quali?');
    expect(find.byKey(const Key('new_collection_title')), findsNothing);
  });
}
