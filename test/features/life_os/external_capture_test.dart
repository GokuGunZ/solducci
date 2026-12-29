import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/domain/services/seed_capture_service.dart';
import 'package:solducci/features/life_os/domain/services/seed_flow_writer.dart';
import 'package:solducci/features/life_os/external_capture/capture_app.dart';
import 'package:solducci/features/life_os/external_capture/capture_controller.dart';
import 'package:solducci/features/life_os/external_capture/capture_destinations.dart';
import 'package:solducci/features/life_os/external_capture/capture_session.dart';
import 'package:solducci/features/life_os/external_capture/capture_store.dart';

import 'external_capture_fakes.dart';
import 'seed_capture_fakes.dart';

/// The shared fake has no listing.
class _ListingEntities extends FakeEntityRepository {
  _ListingEntities(super.server);

  @override
  Future<List<LifeEntity>> getEntities({
    String? groupId,
    List<String>? groupIds,
    bool isPersonal = false,
    SemanticRole? role,
    LifecycleState? lifecycle,
  }) async =>
      server.entities.values.where((e) => e.groupId == groupId).toList();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeNative native;
  late FakeServer server;
  late FakeDestinations destinations;
  String? signedInUser;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    signedInUser = 'user-1';
    native = FakeNative()
      ..install()
      ..main = (_) => signedInUser == null
          ? {'who': 'main', 'status': 'signedOut'}
          : {'who': 'main', 'status': 'signedIn', 'userId': signedInUser, 'token': 'T'};
    server = FakeServer();
    destinations = FakeDestinations(const [CaptureDestination(groupId: 'g1', name: 'Casa')]);
  });

  /// A new controller is what a new process sees: only the device storage survives.
  CaptureController newProcess() => CaptureController(
        session: CaptureSession(config: config),
        store: CaptureStore(),
        destinationRepository: destinations,
        entityRepository: _ListingEntities(server),
        relationRepository: server.relationRepository,
      );

  Future<CaptureController> show(WidgetTester tester) async {
    final controller = newProcess();
    await tester.pumpWidget(CaptureApp(key: UniqueKey(), controller: controller));
    await controller.start();
    await tester.pumpAndSettle();
    return controller;
  }

  Future<void> type(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField).first, text);
    await tester.pump(const Duration(milliseconds: 400)); // the draft is saved
  }

  Future<void> send(WidgetTester tester) async {
    await tester.tap(find.byIcon(Icons.arrow_upward_rounded).first);
    await tester.pumpAndSettle();
  }

  Future<void> reopen(WidgetTester tester) async {
    await native.send('closed');
    await tester.pumpAndSettle();
    await native.send('opened');
    await tester.pumpAndSettle();
  }

  testWidgets('a seed is personal by default and opens its flow', (tester) async {
    await show(tester);
    expect(find.text('Personale'), findsOneWidget);
    await type(tester, 'Idea');
    await send(tester);

    expect(server.entities.values.single.title, 'Idea');
    expect(server.entities.values.single.groupId, isNull);
    expect(server.entities.values.single.userId, 'user-1');
    expect(find.text('Flusso del Seme'), findsOneWidget);
    expect(native.calls, contains('seedsChanged'));

    await reopen(tester);
    expect(find.text('Idea'), findsNothing);
  });

  testWidgets('a failed seed survives the process and is stored once', (tester) async {
    server.answer = (_, __) => Answer.lostResponse;
    await show(tester);
    await type(tester, 'Idea');
    await send(tester);
    expect(find.textContaining('Il testo è al sicuro'), findsOneWidget);

    server.answer = (_, __) => Answer.ok;
    await show(tester); // killed and opened again
    expect(find.text('Idea'), findsOneWidget);
    await send(tester);
    expect(server.entities.values.map((e) => e.title), ['Idea']);
    expect(find.text('Flusso del Seme'), findsOneWidget);
  });

  testWidgets('closing keeps text and links for the next time', (tester) async {
    server.entities['p'] = entity('p', title: 'Progetto');
    await show(tester);
    await type(tester, '@Prog');
    await tester.tap(find.text('Progetto'));
    await tester.pumpAndSettle();
    await type(tester, 'Dettaglio');

    await show(tester);
    expect(find.text('Dettaglio'), findsOneWidget);
    expect(find.text('@Progetto'), findsOneWidget);
    await send(tester);
    expect(server.relations.single.targetId, 'p');
  });

  testWidgets('thoughts not stored yet resume in a new process', (tester) async {
    await show(tester);
    await type(tester, 'Radice');
    await send(tester);
    server.answer = (_, __) => Answer.offline;
    for (final thought in ['uno', 'due', 'tre']) {
      await tester.enterText(find.byType(TextField).last, thought);
      await tester.pump();
      await tester.tap(find.byIcon(Icons.arrow_upward_rounded).last);
      await tester.pumpAndSettle();
    }
    expect(server.entities, hasLength(1));

    server.answer = (_, __) => Answer.ok;
    await show(tester);
    final root = server.entities.values.firstWhere((e) => e.title == 'Radice');
    expect(root.blocks.map((b) => b.content), ['uno', 'due', 'tre']);
    expect(server.relations, hasLength(3));
    expect((await CaptureStore().load('user-1')).flows, isEmpty);
  });

  testWidgets('unstored thoughts of an earlier flow are announced', (tester) async {
    await show(tester);
    await type(tester, 'Radice');
    await send(tester);
    server.answer = (_, __) => Answer.offline;
    await tester.enterText(find.byType(TextField).last, 'uno');
    await tester.pump();
    await tester.tap(find.byIcon(Icons.arrow_upward_rounded).last);
    await tester.pumpAndSettle();

    await reopen(tester);
    expect(find.textContaining('flusso precedente non è salvata'), findsOneWidget);
    server.answer = (_, __) => Answer.ok;
    await tester.tap(find.text('Riprova'));
    await tester.pumpAndSettle();
    expect(find.textContaining('flusso precedente'), findsNothing);
    expect(server.entities, hasLength(2));
  });

  testWidgets('changing destination keeps the text and drops the links', (tester) async {
    server.entities['p'] = entity('p', title: 'Progetto');
    await show(tester);
    await type(tester, '@Prog');
    await tester.tap(find.text('Progetto'));
    await tester.pumpAndSettle();
    await type(tester, 'Spesa');

    await tester.tap(find.text('Personale'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Casa'));
    await tester.pumpAndSettle();
    expect(find.text('@Progetto'), findsNothing);
    expect(find.textContaining('Collegamenti rimossi'), findsOneWidget);

    await send(tester);
    expect(server.entities.values.firstWhere((e) => e.title == 'Spesa').groupId, 'g1');

    await reopen(tester);
    expect(find.text('Personale'), findsOneWidget);
  });

  testWidgets('a group the user left never gets the seed, nor does Personal silently',
      (tester) async {
    final controller = await show(tester);
    await controller.moveTo('g1');
    await tester.pumpAndSettle();
    await type(tester, 'Spesa');
    destinations.groups = const [];
    await send(tester);

    expect(server.entities, isEmpty);
    expect(find.text('Spesa'), findsOneWidget);
    expect(find.text('Personale'), findsOneWidget);
    expect(find.textContaining('Non fai più parte di "Casa"'), findsOneWidget);
  });

  testWidgets('a project can be opened from its confirmation, above the keyboard', (tester) async {
    await show(tester);
    await type(tester, 'Progetto');
    await tester.longPress(find.byIcon(Icons.arrow_upward_rounded).first);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Crea Progetto'));
    await tester.tap(find.text('Crea Progetto'));
    const keyboard = 900.0;
    tester.view.viewInsets = const FakeViewPadding(bottom: keyboard);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();

    final visibleBottom =
        (tester.view.physicalSize.height - keyboard) / tester.view.devicePixelRatio;
    expect(tester.getRect(find.text('Apri')).bottom, lessThan(visibleBottom));
    await tester.tap(find.text('Apri'));
    await tester.pumpAndSettle();
    expect(native.calls, contains('openEntity'));
  });

  testWidgets('a long text stays above the keyboard, the cursor in sight', (tester) async {
    await show(tester);
    tester.view.viewInsets = const FakeViewPadding(bottom: 900);
    addTearDown(tester.view.resetViewInsets);
    await type(tester, List.filled(30, 'riga').join('\n'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('capture_new_line')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final field = tester.state<EditableTextState>(find.byType(EditableText));
    final cursor = field.renderEditable.localToGlobal(field.renderEditable
        .getLocalRectForCaret(field.textEditingValue.selection.extent)
        .bottomCenter);
    expect(cursor.dy,
        lessThanOrEqualTo(tester.getRect(find.byKey(const Key('capture_symbol_bar'))).top));
  });

  testWidgets('nobody signed in: no bar, only the way to the app', (tester) async {
    signedInUser = null;
    await show(tester);
    expect(find.byType(TextField), findsNothing);
    await tester.tap(find.text('Accedi a Solducci'));
    expect(native.calls, contains('openApp'));
  });

  testWidgets('another account sees and keeps nothing of the previous one', (tester) async {
    await show(tester);
    await type(tester, 'Segreto');
    signedInUser = 'user-2';
    await reopen(tester);
    expect(find.text('Segreto'), findsNothing);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getKeys().map((k) => '${prefs.get(k)}').join(), isNot(contains('Segreto')));
  });

  test('opening the app keeps what was just typed', () async {
    final controller = newProcess();
    await controller.start();
    // Before the delay that would save it anyway
    controller.draftChanged(const CaptureDraft(text: 'Appena scritto'));
    await controller.openApp();
    expect(native.calls, contains('openApp'));
    expect((await CaptureStore().load('user-1')).draft?.text, 'Appena scritto');
  });

  test('a seed stored after closing is not offered again', () async {
    final controller = newProcess();
    await controller.start();
    controller.draftChanged(const CaptureDraft(text: 'Idea'));
    final saving = controller.capture(
      const SeedDraft(seedId: 'seed-1', userId: 'user-1', title: 'Idea'),
      isRetry: false,
    );
    await native.send('closed');
    expect((await saving).seed, isNotNull);
    expect((await CaptureStore().load('user-1')).draft, isNull);
  });

  test('a resumed flow does not undo what changed meanwhile', () async {
    final root = entity('root', title: 'Radice');
    server.entities['root'] = root;
    server.answer = (_, __) => Answer.offline;
    Map<String, dynamic>? kept;
    final writer = SeedFlowWriter(
      root: root,
      entityRepository: server.entityRepository,
      relationRepository: server.relationRepository,
      onPersist: (snapshot) async => kept = snapshot,
    )..addChild(entity('c1'), parentId: 'root', orderIndex: 1);
    await writer.drain();

    server.answer = (_, __) => Answer.ok;
    server.entities['root'] = root.copyWith(title: 'Rinominata altrove');
    final resumed = SeedFlowWriter.restore(
      jsonDecode(jsonEncode(kept)) as Map<String, dynamic>,
      entityRepository: server.entityRepository,
      relationRepository: server.relationRepository,
      onPersist: (snapshot) async => kept = snapshot,
    );
    await resumed.retryFailed();

    expect(server.entities['root']!.title, 'Rinominata altrove');
    expect(server.entities['root']!.blocks.single.linkedEntityId, 'c1');
    expect(kept, isNull);
  });

  test('a resumed flow whose parent was deleted keeps the thought', () async {
    final root = entity('root');
    server.answer = (_, __) => Answer.offline;
    Map<String, dynamic>? kept;
    final writer = SeedFlowWriter(
      root: root,
      entityRepository: server.entityRepository,
      relationRepository: server.relationRepository,
      onPersist: (snapshot) async => kept = snapshot,
    )..addChild(entity('c1'), parentId: 'root', orderIndex: 1);
    await writer.drain();

    server.answer = (_, __) => Answer.ok;
    final resumed = SeedFlowWriter.restore(
      jsonDecode(jsonEncode(kept)) as Map<String, dynamic>,
      entityRepository: server.entityRepository,
      relationRepository: server.relationRepository,
    );
    await resumed.retryFailed();
    expect(resumed.hasFailures, isFalse);
    expect(server.entities.keys, ['c1']);
  });
}
