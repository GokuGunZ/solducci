import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solducci/core/di/service_locator.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/domain/repositories/repositories.dart';
import 'package:solducci/features/life_os/domain/services/meta_entities.dart';
import 'package:solducci/features/life_os/domain/services/seed_capture_service.dart';
import 'package:solducci/features/life_os/external_capture/capture_controller.dart';
import 'package:solducci/features/life_os/external_capture/capture_session.dart';
import 'package:solducci/features/life_os/external_capture/capture_store.dart';
import 'package:solducci/features/life_os/external_capture/fixed_infinity.dart';
import 'package:solducci/features/life_os/presentation/views/entity_vitrine_view.dart';
import 'package:solducci/features/life_os/presentation/widgets/capture_symbol_bar.dart';
import 'package:solducci/features/life_os/presentation/widgets/chained_capture_overlay.dart';
import 'package:solducci/features/life_os/presentation/widgets/dynamic_capture_bar.dart';
import 'package:solducci/features/life_os/presentation/widgets/keyboard_dock.dart';
import 'package:solducci/features/life_os/presentation/widgets/life_os_guide.dart';
import 'package:solducci/features/life_os/presentation/widgets/life_os_symbol.dart';
import 'package:solducci/features/life_os/presentation/widgets/living_block_card.dart';
import 'package:solducci/features/life_os/presentation/widgets/meta_entity_access_row.dart';
import 'package:solducci/theme/app_theme.dart';

import '../external_capture_fakes.dart';
import '../seed_capture_fakes.dart';
import 'in_memory_repos.dart';

class _Entities extends FakeEntityRepository {
  _Entities(super.server);

  @override
  Future<List<LifeEntity>> getEntities({
    String? groupId,
    List<String>? groupIds,
    bool isPersonal = false,
    SemanticRole? role,
    LifecycleState? lifecycle,
  }) async =>
      const [];
}

class _User implements CaptureIdentity {
  @override
  Future<String?> currentUserId() async => 'user-1';

  @override
  CaptureSessionFailure? get lastFailure => null;

  @override
  void reset() {}
}

class _NoOverlays implements UserEntityOverlayRepository {
  @override
  Future<UserEntityOverlay?> getOverlay(String entityId) async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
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

/// Draws the symbols without a phone. Not a test: run it by hand, with
/// `flutter test test/features/life_os/support/symbol_preview.dart`.
/// The images go in `docs/life_os/images`.
void main() {
  final root = GlobalKey();
  const suffix = String.fromEnvironment('SUFFIX', defaultValue: '_dopo');

  setUpAll(() async {
    final fonts = '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
    Future<ByteData> read(String name) async =>
        ByteData.sublistView(await File('$fonts/$name').readAsBytes());
    // The theme asks for Inter, which is not bundled: phones show Roboto
    for (final family in ['Roboto', 'Inter']) {
      await (FontLoader(family)
            ..addFont(read('roboto-regular.ttf'))
            ..addFont(read('roboto-bold.ttf')))
          .load();
    }
    await (FontLoader('MaterialIcons')..addFont(read('materialicons-regular.otf'))).load();
  });

  Future<void> show(WidgetTester tester, Size size, Widget page) async {
    debugDisableShadows = false;
    tester.view
      ..physicalSize = size * 2
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(RepaintBoundary(
      key: root,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.darkTheme,
        builder: (context, child) => KeyboardDock(child: child!),
        home: page,
      ),
    ));
  }

  Future<void> save(WidgetTester tester, String name) async {
    await tester.pumpAndSettle();
    final boundary = root.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      await (await File('docs/life_os/images/$name.png').create(recursive: true))
          .writeAsBytes(png!.buffer.asUint8List());
    });
    debugDisableShadows = true;
  }

  testWidgets('capture', (tester) async {
    await show(
      tester,
      const Size(412, 560),
      const Scaffold(
        body: Padding(
          padding: EdgeInsets.fromLTRB(16, 60, 16, 0),
          child: DynamicCaptureBar(),
        ),
      ),
    );
    await tester.tap(find.byType(TextField));
    tester.widget<TextField>(find.byType(TextField)).controller!.text =
        '!progetto ^ven\nCena\n?Dove andiamo';
    // The keyboard itself is drawn by the phone: here only its room
    tester.view.viewInsets = const FakeViewPadding(bottom: 360);
    await tester.pumpAndSettle();
    final press =
        await tester.startGesture(tester.getCenter(find.byKey(const Key('capture_symbol_?'))));
    await tester.pump(const Duration(milliseconds: 200));
    await save(tester, 'simboli_barra');
    await press.cancel();
  });

  testWidgets('fixed bar', (tester) async {
    SharedPreferences.setMockInitialValues({});
    debugDisableShadows = false;
    tester.view
      ..physicalSize = const Size(824, 1400)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final server = FakeServer();
    final bridge = AppCaptureBridge();
    final controller = CaptureController(
      session: _User(),
      store: CaptureStore.app(),
      destinationRepository: FakeDestinations(),
      entityRepository: _Entities(server),
      relationRepository: server.relationRepository,
      bridge: bridge,
    );
    final navigatorKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(RepaintBoundary(
      key: root,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.darkTheme,
        navigatorKey: navigatorKey,
        builder: (context, child) => KeyboardDock(
          child: FixedInfinityFrame(
            navigatorKey: navigatorKey,
            routeChanges: ValueNotifier(0),
            currentPath: () => '/home',
            controller: () => controller,
            bridge: bridge,
            openEntity: (_) {},
            child: child!,
          ),
        ),
        home: const Scaffold(),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('fixed_infinity_field')));
    await tester.pumpAndSettle();
    tester.widget<TextField>(find.byType(TextField)).controller!.text =
        '<Viaggi\nGrecia\n[ ] Prenotare ^ven\n  [ ] Volo';
    tester.view.viewInsets = const FakeViewPadding(bottom: 480);
    await save(tester, 'barra_fissa');
  });

  testWidgets('page of an entity', (tester) async {
    final entities = InMemoryEntities();
    EntityBlock block(String id, String text, {BlockKind kind = BlockKind.text}) =>
        EntityBlock(id: id, content: text, createdAt: DateTime(2026), kind: kind);
    entities.store['x'] = LifeEntity(
      id: 'x',
      userId: 'u',
      title: 'Orto',
      description: 'Dietro casa',
      semanticRole: SemanticRole.idea,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
      blocks: [block('a', 'Serve più acqua'), block('b', 'Provare i pomodori')],
    );
    await getIt.reset();
    addTearDown(getIt.reset);
    getIt
      ..registerSingleton<LifeEntityRepository>(entities)
      ..registerSingleton<EntityRelationRepository>(InMemoryRelations())
      ..registerSingleton<UserEntityOverlayRepository>(_NoOverlays());
    await show(
      tester,
      const Size(412, 920),
      const EntityVitrineView(entityId: 'x', showContextSwitcher: false),
    );
    await tester.pumpAndSettle();
    final composer = find.widgetWithText(TextField, 'Aggiungi qualcosa a questa entità...');
    await tester.tap(composer);
    tester.view.viewInsets = const FakeViewPadding(bottom: 600);
    await tester.pumpAndSettle();
    tester.widget<TextField>(composer).controller!.text = '?Quando seminare\n[ ] Comprare la terra ^ven';
    await save(tester, 'vetrina_aggiungi');

    tester.widget<TextField>(composer).controller!.clear();
    FocusManager.instance.primaryFocus!.unfocus();
    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.pumpAndSettle();
    final menu = find
        .descendant(
          of: find.byType(LivingBlockCard),
          matching: find.byIcon(Icons.more_vert_rounded),
        )
        .first;
    await tester.ensureVisible(menu);
    await tester.pumpAndSettle();
    await tester.tap(menu);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Modifica blocco'));
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 600);
    await tester.pumpAndSettle();
    tester.widget<TextField>(find.widgetWithText(TextField, 'Serve più acqua')).controller!.value =
        const TextEditingValue(
      text: '?Serve più acqua',
      selection: TextSelection.collapsed(offset: 1),
    );
    await save(tester, 'vetrina_blocco');
  });

  testWidgets('flow after a capture', (tester) async {
    final entities = InMemoryEntities();
    final relations = InMemoryRelations();
    final tasks = _Tasks();
    final service = SeedCaptureService(
      entityRepository: entities,
      relationRepository: relations,
      taskGateway: tasks,
    );
    final result = await service.capture(const SeedDraft(
      seedId: '00000000-0000-4000-8000-000000000001',
      userId: 'u',
      title: '!progetto ~esecuzione %40 <Viaggi\n'
          'Viaggio in Grecia #Importante #estate ^2027-06-15\n'
          'Meglio il traghetto dell\'aereo\n'
          '?Quando partiamo\n'
          '?Quanto costa\n  Circa 800 euro\n'
          '=Andiamo in due\n'
          '"Guida Routard\n'
          '[ ] Prenotare ^2027-02-01\n  [x] Scegliere la cabina\n  [ ] Pagare\n'
          'Tappe\n  Atene',
    ));
    Future<void> scene(
      String name,
      Size size, {
      required SeedCaptureResult result,
      List<String> thoughts = const [],
    }) async {
      await show(
        tester,
        size,
        Scaffold(
          body: ChainedCaptureOverlay(
            key: ValueKey(name),
            initialSeed: result.seed!,
            captured: result,
            entityRepository: entities,
            relationRepository: relations,
            taskStore: tasks,
            collections: const [],
            onDismiss: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> think(String text) async {
        tester.widget<TextField>(find.byType(TextField)).controller!.text = text;
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(Icons.arrow_upward_rounded));
        await tester.pumpAndSettle();
      }

      for (final text in thoughts) {
        await think(text);
      }
      await save(tester, name);
    }

    // The outer screen of a closed phone
    await scene('flusso_telefono_chiuso$suffix', const Size(412, 400), result: result);
    await scene('flusso_nuovo$suffix', const Size(412, 1000), result: result);
    await scene('flusso$suffix', const Size(412, 1500), result: result, thoughts: const [
      '!idea Noleggiare uno scooter #Alta\n?Serve la patente\n[ ] Chiedere il prezzo ^2027-03-01',
      '?Chi guarda il gatto\n[ ] Fare la valigia',
    ]);
    final added = await service.capture(const SeedDraft(
      seedId: '00000000-0000-4000-8000-000000000002',
      userId: 'u',
      title: '@"Viaggio in Grecia"\n?Che tempo fa a giugno\n[ ] Comprare la crema solare',
    ));
    await scene('flusso_aggiunta$suffix', const Size(412, 560), result: added);
  });


  /// A project with things in it, inside another entity.
  Future<({InMemoryEntities entities, InMemoryRelations relations, _Tasks tasks, SeedCaptureService service})>
      project() async {
    final entities = InMemoryEntities();
    final relations = InMemoryRelations();
    final tasks = _Tasks();
    final service = SeedCaptureService(
      entityRepository: entities,
      relationRepository: relations,
      taskGateway: tasks,
    );
    Future<void> store(int id, String text) => service.capture(
        SeedDraft(seedId: '00000000-0000-4000-8000-00000000000$id', userId: 'u', title: text));
    await store(1, '!entità\nFamiglia');
    await store(2, '!collezione\nViaggi');
    await store(3, '!collezione\nLibri di casa');
    await store(
      4,
      '@Famiglia\n!progetto ~esecuzione <Viaggi\nViaggio in Grecia #Alta ^2027-06-15\n'
      'Meglio il traghetto dell\'aereo\n?Quando partiamo\n?Quanto costa\n  Circa 800 euro\n'
      '=Andiamo in due\n[ ] Prenotare\n  [x] Scegliere la cabina\nTappe\n  Atene',
    );
    return (entities: entities, relations: relations, tasks: tasks, service: service);
  }

  testWidgets('added to a project', (tester) async {
    final p = await project();
    final target = p.entities.store['00000000-0000-4000-8000-000000000004']!;
    // The name was picked from the list, as one does
    final mention = SeedMention(
      entityId: target.id,
      entityTitle: target.title,
      role: target.semanticRole,
      relationType: RelationType.partOf,
      isLeadingTag: true,
    );
    final result = await p.service.capture(SeedDraft(
      seedId: '00000000-0000-4000-8000-000000000009',
      userId: 'u',
      title: '?Che tempo fa\n  Caldo a giugno\n[ ] Fare la valigia\n  [ ] Comprare la crema',
      mentions: [mention],
    ));
    for (final (name, size, more) in const [
      ('aggiunta_progetto', Size(412, 900), <String>[]),
      ('aggiunta_progetto_ancora', Size(412, 900), ['=Partiamo il 3', 'Musei da vedere']),
      ('aggiunta_progetto_chiuso', Size(412, 400), <String>[]),
    ]) {
      await show(
        tester,
        size,
        Scaffold(
          body: ChainedCaptureOverlay(
            key: ValueKey(name),
            initialSeed: result.seed!,
            initialMentions: [mention],
            captured: result,
            availableEntities: p.entities.store.values.toList(),
            entityRepository: p.entities,
            relationRepository: p.relations,
            taskStore: p.tasks,
            collections: const [],
            onDismiss: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final text in more) {
        tester.widget<TextField>(find.byType(TextField)).controller!.text = text;
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(Icons.arrow_upward_rounded));
        await tester.pumpAndSettle();
      }
      await save(tester, '$name$suffix');
    }
  });

  testWidgets('lists to choose from', (tester) async {
    final p = await project();
    final all = p.entities.store.values.toList();
    for (final (name, text) in const [
      ('collezione', '<'),
      ('natura', '!'),
      ('postura', '~'),
      ('proprieta', 'Grecia #'),
      ('priorita', 'Grecia #Priorità:'),
    ]) {
      await show(
        tester,
        const Size(412, 700),
        Scaffold(
          body: Padding(
            padding: const EdgeInsets.fromLTRB(16, 40, 16, 0),
            child: DynamicCaptureBar(
              key: ValueKey(name),
              suggestionsBelow: true,
              availableEntities: all,
              collections: [for (final e in all) if (e.isCollection) e],
            ),
          ),
        ),
      );
      await tester.tap(find.byType(TextField));
      tester.widget<TextField>(find.byType(TextField)).controller!.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
      tester.view.viewInsets = const FakeViewPadding(bottom: 360);
      await save(tester, 'lista_$name$suffix');
    }
  });

  testWidgets('one line without a home', (tester) async {
    final p = await project();
    final result = await p.service.capture(const SeedDraft(
      seedId: '00000000-0000-4000-8000-000000000008',
      userId: 'u',
      title: '[ ] Comprare le pile ^2027-01-15',
    ));
    await show(
      tester,
      const Size(412, 420),
      Scaffold(
        body: ChainedCaptureOverlay(
          initialSeed: result.seed!,
          captured: result,
          entityRepository: p.entities,
          relationRepository: p.relations,
          taskStore: p.tasks,
          collections: const [],
          onDismiss: () {},
        ),
      ),
    );
    await save(tester, 'una_riga$suffix');
  });

  testWidgets('guide', (tester) async {
    await show(
      tester,
      const Size(412, 3600),
      Scaffold(
        backgroundColor: const Color(0xFF09090B),
        body: SingleChildScrollView(child: LifeOsGuide(now: DateTime(2026, 12, 29))),
      ),
    );
    // As tall as the guide, to have it whole
    final height = tester.getSize(find.byType(LifeOsGuide)).height;
    tester.view.physicalSize = Size(412, height) * 2;
    await save(tester, 'guida');
  });

  testWidgets('every symbol', (tester) async {
    const samples = {
      LifeOsSymbol.link: '@Solducci\nT',
      LifeOsSymbol.collection: '<Moduli\nT',
      LifeOsSymbol.property: 'T #Urgente',
      LifeOsSymbol.nature: '!progetto\nT',
      LifeOsSymbol.posture: '~esecuzione\nT',
      LifeOsSymbol.question: 'T\n?Come si fa',
      LifeOsSymbol.decision: 'T\n=Si fa così',
      LifeOsSymbol.task: 'T\n[ ] Prenotare',
      LifeOsSymbol.date: 'T ^domani',
      LifeOsSymbol.source: 'T\n"Un libro"',
      LifeOsSymbol.expense: 'T\n\$20 cena',
      LifeOsSymbol.progress: '%40\nT',
    };
    await show(
      tester,
      const Size(412, 940),
      Scaffold(
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              for (final MapEntry(key: symbol, value: text) in samples.entries)
                SizedBox(
                  height: 64,
                  child: Row(
                    children: [
                      SizedBox(width: 48, child: Center(child: SymbolBadge(symbol))),
                      SizedBox(width: 100, child: Text(symbol.label)),
                      Expanded(
                        child: CaptureFeedback(text: text, onEscape: (_) {}),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 16),
              MetaEntityAccessRow(
                summary: const MetaEntitySummary(
                    openQuestions: 3, decisions: 5, sources: 4, openTasks: 2),
                onOpen: (_) {},
                onAdd: (_) {},
              ),
            ],
          ),
        ),
      ),
    );
    await save(tester, 'simboli_tutti');
  });
}
