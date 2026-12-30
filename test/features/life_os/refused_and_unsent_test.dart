import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solducci/core/di/service_locator.dart';
import 'package:solducci/features/life_os/domain/capture/capture_refusal.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/domain/repositories/repositories.dart';
import 'package:solducci/features/life_os/domain/services/seed_capture_service.dart';
import 'package:solducci/features/life_os/external_capture/capture_app.dart';
import 'package:solducci/features/life_os/external_capture/capture_controller.dart';
import 'package:solducci/features/life_os/external_capture/capture_session.dart';
import 'package:solducci/features/life_os/external_capture/capture_store.dart';
import 'package:solducci/features/life_os/external_capture/fixed_infinity.dart';
import 'package:solducci/features/life_os/presentation/controllers/life_os_center_cubit.dart';
import 'package:solducci/features/life_os/presentation/views/life_os_center_view.dart';
import 'package:solducci/features/life_os/presentation/widgets/chained_capture_overlay.dart';
import 'package:solducci/features/life_os/presentation/widgets/keyboard_dock.dart';
import 'package:solducci/features/life_os/presentation/widgets/symbol_dialog.dart';
import 'package:solducci/features/life_os/presentation/widgets/symbol_input.dart';
import 'package:solducci/models/dashboard_config.dart';
import 'package:solducci/widgets/dashboard/context/dashboard_context_scope.dart';
import 'package:solducci/widgets/dashboard/widgets/life_os/life_os_capture_widget.dart';

import 'external_capture_fakes.dart';
import 'support/in_memory_repos.dart';

class _Entities extends InMemoryEntities {
  bool offline = false;
  int writes = 0;

  Future<T> _do<T>(Future<T> Function() run) async => offline ? throw StateError('offline') : run();

  @override
  Future<LifeEntity> createEntity(LifeEntity entity) => _do(() {
        writes++;
        return super.createEntity(entity);
      });

  @override
  Future<LifeEntity> updateEntity(LifeEntity entity) => _do(() {
        writes++;
        return super.updateEntity(entity);
      });

  @override
  Future<List<LifeEntity>> getEntities({
    String? groupId,
    List<String>? groupIds,
    bool isPersonal = false,
    SemanticRole? role,
    LifecycleState? lifecycle,
  }) =>
      _do(() => super.getEntities());
}

class _User implements CaptureIdentity {
  @override
  Future<String?> currentUserId() async => 'user-1';

  @override
  CaptureSessionFailure? get lastFailure => null;

  @override
  void reset() {}
}

const _id = '00000000-0000-4000-8000-000000000001';

LifeEntity _entity(String id, String title, {SemanticRole role = SemanticRole.seed}) => LifeEntity(
      id: id,
      userId: 'user-1',
      title: title,
      semanticRole: role,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );

final _casa = _entity('casa', 'Casa', role: SemanticRole.project);
final _viaggi = _entity('viaggi', 'Viaggi', role: SemanticRole.collection);

/// Where a seed can be written: how it is opened, and opened again.
enum _Place { center, fixedBar, bubble, bubbleWithoutIcon, homeWidget }

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Entities entities;
  late InMemoryRelations relations;
  late CaptureController controller;
  late FakeNative native;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    entities = _Entities()..store.addAll({'casa': _casa, 'viaggi': _viaggi});
    relations = InMemoryRelations();
    await getIt.reset();
    getIt
      ..registerSingleton<LifeEntityRepository>(entities)
      ..registerSingleton<EntityRelationRepository>(relations);
  });
  tearDown(getIt.reset);

  Future<SeedCaptureResult> capture(String text, {List<SeedMention> mentions = const []}) =>
      SeedCaptureService(entityRepository: entities, relationRepository: relations).capture(
        SeedDraft(seedId: _id, userId: 'user-1', title: text, mentions: mentions),
      );

  SeedMention chip(LifeEntity e, RelationType type) => SeedMention(
        entityId: e.id,
        entityTitle: e.title,
        role: e.semanticRole,
        relationType: type,
        isLeadingTag: true,
      );

  group('what cannot be stored', () {
    test('symbols that say something of nobody: refused, nothing written', () async {
      for (final text in [
        '!idea', '<Viaggi', '<Nuova', '~pratica', '#Stato:Pausa', '#Alta', '#mare', '^2027-01-01', //
        '%50', '@~Casa', '@!Casa', '!idea <Viaggi', '!idea ~pratica ^2027-01-01', '!idea\n#Alta',
      ]) {
        final result = await capture(text);
        expect(result.refusal, CaptureRefusal.noTitle, reason: text);
        expect(result.isDone, isFalse);
      }
      expect(
        (await capture('', mentions: [chip(_viaggi, RelationType.memberOf)])).refusal,
        CaptureRefusal.noTitle,
      );
      expect((await capture('!idea', mentions: [chip(_casa, RelationType.relatesTo)])).refusal,
          CaptureRefusal.noTitle);
      expect(entities.writes, 0);
      expect(relations.store, isEmpty);
    });

    test('a name nobody has: says which', () async {
      for (final text in ['@Nessuno', '@Nessuno #Alta']) {
        final result = await capture(text);
        expect(result.refusal, isNotNull, reason: text);
        expect(result.refusal!.message, contains('"Nessuno"'), reason: text);
      }
      final gone = _entity('via', 'Sparita');
      final result = await capture('#Alta', mentions: [chip(gone, RelationType.partOf)]);
      expect(result.refusal!.message, contains('"Sparita"'));
      expect(entities.writes, 0);
    });

    test('what had a meaning keeps it', () async {
      expect((await capture('@Casa #Stato:Pausa')).appendedTo!.lifecycleState,
          LifecycleState.paused);
      expect((await capture('@Casa')).appendedTo!.id, 'casa');
      expect((await capture('#Alta', mentions: [chip(_casa, RelationType.partOf)])).appendedTo!.id,
          'casa');
      for (final (text, title) in const [
        ('!idea\nTitolo', 'Titolo'),
        ('!idea\n---\nTitolo', 'Titolo'),
        ('!idea\n?Domanda', 'Domanda'),
        ('50%', '50%'),
      ]) {
        entities.store.remove(_id);
        final result = await capture(text);
        expect(result.refusal, isNull, reason: text);
        expect(result.seed!.title, title, reason: text);
      }
      entities.store.remove(_id);
      expect(
        SeedDraft.resolveTitle('', [chip(_casa, RelationType.relatesTo)]),
        'Seme collegato a Casa',
      );
    });

    test('without network: refused if a title is missing, else it is the network', () async {
      entities.offline = true;
      expect((await capture('<Viaggi')).refusal, CaptureRefusal.noTitle);
      for (final text in ['@Casa', 'Titolo']) {
        final result = await capture(text);
        expect(result.status, SeedCaptureStatus.failed);
        expect(result.refusal, isNull, reason: text);
      }
    });
  });

  // --- In every place ------------------------------------------------------

  final field = find.byType(TextField);
  final flow = find.byType(ChainedCaptureOverlay);
  final refusal = find.byKey(const Key('capture_refusal'));
  final send = find.byIcon(Icons.arrow_upward_rounded);

  TextEditingController text(WidgetTester tester) =>
      tester.widget<TextField>(field.last).controller!;

  Future<void> write(WidgetTester tester, String value) async {
    text(tester).value =
        TextEditingValue(text: value, selection: TextSelection.collapsed(offset: value.length));
    await tester.pumpAndSettle();
  }

  Future<void> submit(WidgetTester tester) async {
    await tester.tap(send.last);
    await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester, _Place place) async {
    tester.view
      // The test font is too wide for the headings of the Center
      ..physicalSize = Size(place == _Place.center ? 800 : 412, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    switch (place) {
      case _Place.center:
        final cubit = LifeOsCenterCubit(entityRepository: entities, relationRepository: relations);
        addTearDown(cubit.close);
        await tester.pumpWidget(
            MaterialApp(home: LifeOsCenterView(cubit: cubit, showContextSwitcher: false)));
      case _Place.homeWidget:
        await tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 400,
                height: 60,
                child: DashboardContextScope(
                  tabContext: ExpenseContext.personal(),
                  child: LifeOsCaptureWidget(
                    def: BentoWidgetDef(
                      id: 'c',
                      type: 'life_os_capture',
                      size: const BentoWidgetSize(4, 1),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ));
      case _Place.fixedBar:
        final bridge = AppCaptureBridge();
        controller = CaptureController(
          session: _User(),
          store: CaptureStore.app(),
          destinationRepository: FakeDestinations(),
          entityRepository: entities,
          relationRepository: relations,
          bridge: bridge,
        );
        final navigatorKey = GlobalKey<NavigatorState>();
        await tester.pumpWidget(MaterialApp(
          navigatorKey: navigatorKey,
          builder: (_, child) => KeyboardDock(
            child: FixedInfinityFrame(
              navigatorKey: navigatorKey,
              routeChanges: ValueNotifier('/home'),
              currentPath: () => '/home',
              controller: () => controller,
              bridge: bridge,
              openEntity: (_) {},
              child: child!,
            ),
          ),
          home: const Scaffold(),
        ));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('fixed_infinity_field')));
      case _Place.bubble:
      case _Place.bubbleWithoutIcon:
        native = FakeNative()..install();
        if (place == _Place.bubble) {
          native.anchor = {'onRight': true, 'height': 0.4, 'x': 352, 'y': 340};
        }
        controller = CaptureController(
          session: _User(),
          store: CaptureStore(),
          destinationRepository: FakeDestinations(),
          entityRepository: entities,
          relationRepository: relations,
        );
        await tester.pumpWidget(CaptureApp(controller: controller));
        await controller.start();
    }
    await tester.pumpAndSettle();
  }

  /// Android takes the window away when it is asked to.
  Future<void> left(WidgetTester tester, _Place place) async {
    await tester.pumpAndSettle();
    if (place == _Place.bubble || place == _Place.bubbleWithoutIcon) {
      expect(native.calls, contains('close'));
      await controller.closed();
      await tester.pumpAndSettle();
    }
    expect(flow, findsNothing);
  }

  /// The bar again, after the flow was left.
  Future<void> reopen(WidgetTester tester, _Place place) async {
    switch (place) {
      case _Place.center:
        break;
      case _Place.homeWidget:
        // "Salvato" is in its place for a while
        await tester.pump(const Duration(seconds: 3));
        await tester.tap(send);
      case _Place.fixedBar:
        await tester.tap(find.byKey(const Key('fixed_infinity_field')));
      case _Place.bubble:
      case _Place.bubbleWithoutIcon:
        await controller.open();
    }
    await tester.pumpAndSettle();
  }

  final exits = <String, Future<void> Function(WidgetTester)>{
    '"Fatto"': (tester) => tester.tap(find.text('Fatto')),
    'back': (tester) => tester.binding.handlePopRoute(),
    'a tap outside': (tester) => tester.tapAt(const Offset(6, 450)),
  };

  for (final place in _Place.values) {
    group(place.name, () {
      testWidgets('only symbols: says what is missing, and goes on from there', (tester) async {
        await open(tester, place);
        await write(tester, '!idea <Viaggi');
        text(tester).selection = const TextSelection.collapsed(offset: 5);
        await submit(tester);
        expect(refusal, findsOneWidget);
        expect(find.textContaining('Manca un titolo'), findsOneWidget);
        expect(find.textContaining('rete'), findsNothing);
        expect(find.byIcon(Icons.wifi_off_rounded), findsNothing);
        expect(entities.writes, 0);
        expect(text(tester).text, '!idea <Viaggi');
        expect(text(tester).selection, const TextSelection.collapsed(offset: 5));
        expect(tester.widget<TextField>(field.last).focusNode!.hasFocus, isTrue);

        await write(tester, '!idea <Viaggi\nGrecia');
        expect(refusal, findsNothing);
        await submit(tester);
        final seed = entities.store.values.singleWhere((e) => e.title == 'Grecia');
        expect(seed.semanticRole, SemanticRole.idea);
        expect(relations.store.single.targetId, 'viaggi');
      });

      testWidgets('the network missing is still said as such', (tester) async {
        await open(tester, place);
        await write(tester, 'Grecia\n?Quando');
        entities.offline = true;
        await submit(tester);
        expect(refusal, findsNothing);
        expect(find.byIcon(Icons.wifi_off_rounded), findsOneWidget);
        expect(text(tester).text, 'Grecia\n?Quando');
      });

      for (final MapEntry(key: name, value: leave) in exits.entries) {
        testWidgets('$name: the text not sent is in the bar, for the same seed', (tester) async {
          await open(tester, place);
          await write(tester, 'Grecia\n?Quando');
          await submit(tester);
          expect(flow, findsOneWidget);
          final seed = entities.store.values.singleWhere((e) => e.title == 'Grecia');
          await write(tester, '?Quanto costa');
          final writes = entities.writes;
          await leave(tester);
          await left(tester, place);
          expect(entities.writes, writes, reason: 'not sent by itself');

          await reopen(tester, place);
          expect(text(tester).text, '?Quanto costa');
          await submit(tester);
          expect(entities.store, hasLength(3), reason: 'no seed of its own');
          expect(entities.store[seed.id]!.blocks.map((b) => b.content), ['Quando', 'Quanto costa']);

          // Left again with nothing: it does not come back
          await tester.tap(find.text('Fatto'));
          await left(tester, place);
          if (place != _Place.homeWidget) await reopen(tester, place);
          expect(text(tester).text, isEmpty);
        });
      }

      testWidgets('what was sent before leaving is not offered again', (tester) async {
        await open(tester, place);
        await write(tester, 'Grecia\n?Quando');
        await submit(tester);
        await write(tester, 'Un pensiero');
        await submit(tester);
        await tester.tap(find.text('Fatto'));
        await left(tester, place);
        if (place != _Place.homeWidget) await reopen(tester, place);
        expect(text(tester).text, isEmpty);
        expect(entities.store.values.where((e) => e.title == 'Un pensiero'), hasLength(1));
      });
    });
  }

  // --- Where it goes -------------------------------------------------------

  group('where the kept text goes', () {
    late CaptureDraft kept;
    late int dismissed;

    Future<void> flowOf(WidgetTester tester, String seedText, {bool keeps = true}) async {
      tester.view
        ..physicalSize = const Size(412, 900)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      kept = const CaptureDraft();
      dismissed = 0;
      final result = await capture(seedText);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ChainedCaptureOverlay(
            initialSeed: result.seed!,
            captured: result,
            availableEntities: [_casa],
            collections: [_viaggi],
            entityRepository: entities,
            relationRepository: relations,
            keepUnsent: (d) {
              if (keeps) kept = d;
              return keeps || d.isEmpty;
            },
            onDismiss: () => dismissed++,
          ),
        ),
      ));
      await tester.pumpAndSettle();
    }

    List<String> owners() => [for (final m in kept.mentions) m.entityTitle];

    testWidgets('the thought chosen with "Aggiungi dentro", until it is given up', (tester) async {
      await flowOf(tester, 'Grecia');
      await write(tester, 'Atene');
      await submit(tester);
      await tester.tap(find.text('Aggiungi dentro'));
      await tester.pumpAndSettle();
      await write(tester, 'Musei');
      expect(owners(), ['Atene']);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(dismissed, 0);
      expect(owners(), ['Grecia']);
    });

    testWidgets('whom the text names, not what is open', (tester) async {
      await flowOf(tester, 'Grecia');
      await write(tester, '@Casa\n?Domanda');
      expect(owners(), isEmpty, reason: 'the text says it');
      await write(tester, '@Casa\nPensiero');
      expect(owners(), ['Grecia', 'Casa'], reason: 'in both, as sending it does');
      await write(tester, '');
      expect(kept.isEmpty, isTrue);
    });

    testWidgets('no place for it: the flow stays, until it is sent or deleted', (tester) async {
      await flowOf(tester, 'Grecia', keeps: false);
      await write(tester, 'Musei');
      for (final leave in exits.values) {
        await leave(tester);
        await tester.pumpAndSettle();
        expect(dismissed, 0);
      }
      expect(find.text(ChainedCaptureOverlay.unkeptMessage), findsOneWidget);
      expect(text(tester).text, 'Musei');
      await write(tester, '');
      await tester.tap(find.text('Fatto'));
      expect(dismissed, 1);
    });

    testWidgets('a title being changed is saved by "Fatto", as by "Apri"', (tester) async {
      await flowOf(tester, 'Grecia');
      await tester.tap(find.text('Modifica'));
      await tester.pumpAndSettle();
      final title = tester
          .widgetList<TextField>(field)
          .firstWhere((f) => f.controller!.text == 'Grecia')
          .controller!;
      title.text = 'Grecia 2027';
      await tester.tap(find.text('Fatto'));
      await tester.pumpAndSettle();
      expect(dismissed, 1);
      expect(entities.store[_id]!.title, 'Grecia 2027');
    });

    testWidgets('only a collection goes on what is open', (tester) async {
      await flowOf(tester, 'Grecia');
      await write(tester, '<');
      await tester.tap(find.text('Viaggi').last);
      await tester.pumpAndSettle();
      await submit(tester);
      expect(entities.store, hasLength(3));
      expect(relations.store.single.sourceId, _id);
      expect(relations.store.single.targetId, 'viaggi');
    });
  });

  testWidgets('another text in the bar: the icon does not close over the new one', (tester) async {
    await open(tester, _Place.bubble);
    await write(tester, 'nella barra');
    controller.openInFlow(_casa);
    await tester.pumpAndSettle();
    await write(tester, 'nel flusso');
    expect(controller.hasUnkept, isTrue);
    await tester.tap(find.byKey(const Key('capture_bubble')));
    await tester.pumpAndSettle();
    expect(find.text(ChainedCaptureOverlay.unkeptMessage), findsOneWidget);
    expect(find.text('nel flusso'), findsOneWidget);
    expect(controller.draft.text, 'nella barra');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('the window taken away while writing: the text is on the device', (tester) async {
    await open(tester, _Place.bubble);
    await write(tester, 'Grecia');
    await submit(tester);
    await write(tester, 'Musei');
    await tester.pump(const Duration(milliseconds: 400));
    final saved = await CaptureStore().load('user-1');
    expect(saved.draft!.text, 'Musei');
    expect(saved.draft!.mentions.single.entityTitle, 'Grecia');
  });

  testWidgets('home widget: the destination shows, and goes away with the text', (tester) async {
    await open(tester, _Place.homeWidget);
    await write(tester, 'Grecia\n?Quando');
    await submit(tester);
    await write(tester, 'Musei');
    await tester.tap(find.text('Fatto'));
    await tester.pumpAndSettle();
    expect(find.text('@Grecia'), findsOneWidget);
    await write(tester, '');
    expect(find.byKey(const Key('capture_destination')), findsNothing);
  });

  testWidgets('a dialog says what is missing too', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SymbolDialog(
          title: 'Nuova collezione',
          input: () => SymbolInput.create(SymbolSource(load: () async => [_viaggi])),
          store: (s) async {
            final result = await capture(s.text);
            result.throwIfRefused();
            return result.isDone;
          },
          hint: '',
          saveLabel: 'Crea',
        ),
      ),
    ));
    await write(tester, '#Alta');
    await tester.tap(find.text('Crea'));
    await tester.pumpAndSettle();
    expect(refusal, findsOneWidget);
    expect(find.textContaining('riprova'), findsNothing);
  });
}
