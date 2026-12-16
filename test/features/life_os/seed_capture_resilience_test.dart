import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/presentation/controllers/life_os_center_cubit.dart';
import 'package:solducci/features/life_os/presentation/widgets/chained_capture_overlay.dart';
import 'package:solducci/features/life_os/presentation/widgets/dynamic_capture_bar.dart';
import 'package:solducci/features/life_os/presentation/widgets/seed_capture_flow.dart';
import 'package:solducci/features/life_os/presentation/widgets/structured_capture_sheet.dart';

import 'seed_capture_fakes.dart';

void main() {
  late FakeServer server;
  final project = entity('project', title: 'Progetto');
  final send = find.byIcon(Icons.arrow_upward_rounded);

  setUp(() => server = FakeServer()..entities[project.id] = project);

  Future<void> show(WidgetTester tester, Widget child) =>
      tester.pumpWidget(MaterialApp(home: Scaffold(body: child)));

  Widget flow({
    String? groupId,
    ValueChanged<bool>? onClose,
    ValueChanged<String>? onTextSyncedBack,
    VoidCallback? onSavedAfterClose,
  }) =>
      SeedCaptureFlow(
        initialText: '',
        anchorTop: 100,
        availableEntities: [project],
        entityRepository: server.entityRepository,
        relationRepository: server.relationRepository,
        targetUserId: 'user-1',
        targetGroupId: groupId,
        onTextSyncedBack: onTextSyncedBack ?? (_) {},
        onSavedAfterClose: onSavedAfterClose,
        onClose: onClose ?? (_) {},
      );

  group('SeedCaptureFlow', () {
    testWidgets('keeps text and mentions when saving fails, then stores them once',
        (tester) async {
      server.answer = (_, __) => Answer.offline;
      await show(tester, flow(groupId: 'group-1'));
      await tester.enterText(find.byType(TextField), '@Prog');
      await tester.pump();
      await tester.tap(find.text('Progetto'));
      await tester.pump();
      await tester.enterText(find.byType(TextField), 'Idea importante');
      await tester.tap(send);
      await tester.pumpAndSettle();

      expect(find.text('Idea importante'), findsOneWidget);
      expect(find.text('@Progetto'), findsOneWidget);
      expect(find.textContaining('Non salvato'), findsOneWidget);

      server.answer = (_, __) => Answer.ok;
      await tester.tap(find.text('Riprova'));
      await tester.pumpAndSettle();

      expect(find.byType(ChainedCaptureOverlay), findsOneWidget);
      final seeds = server.entities.values.where((e) => e.id != 'project');
      expect(seeds.single.title, 'Idea importante');
      expect(seeds.single.groupId, 'group-1');
      expect(server.relations.single.relationType, RelationType.partOf);
    });

    testWidgets('a lost response followed by a retry leaves one seed', (tester) async {
      server.answer = (op, _) => op == 'create' ? Answer.lostResponse : Answer.ok;
      await show(tester, flow());
      await tester.enterText(find.byType(TextField), 'Una volta sola');
      await tester.tap(send);
      await tester.pumpAndSettle();
      server.answer = (_, __) => Answer.ok;
      await tester.tap(find.text('Riprova'));
      await tester.pumpAndSettle();
      expect(server.entities, hasLength(2));
    });

    testWidgets('emptying the bar starts a different seed', (tester) async {
      server.answer = (op, _) => op == 'create' ? Answer.lostResponse : Answer.ok;
      await show(tester, flow());
      await tester.enterText(find.byType(TextField), 'Primo');
      await tester.tap(send);
      await tester.pumpAndSettle();

      server.answer = (_, __) => Answer.ok;
      await tester.enterText(find.byType(TextField), '');
      await tester.enterText(find.byType(TextField), 'Secondo');
      await tester.tap(send);
      await tester.pumpAndSettle();
      expect(server.entities.values.map((e) => e.title),
          unorderedEquals(['Progetto', 'Primo', 'Secondo']));
    });

    testWidgets('a missing link is shown in the flow and can be retried', (tester) async {
      server.answer = (op, _) => op == 'link' ? Answer.offline : Answer.ok;
      await show(tester, flow());
      await tester.enterText(find.byType(TextField), '@Prog');
      await tester.pump();
      await tester.tap(find.text('Progetto'));
      await tester.pump();
      await tester.enterText(find.byType(TextField), 'Collegata');
      await tester.tap(send);
      await tester.pumpAndSettle();
      expect(find.textContaining('collegamento manca'), findsOneWidget);

      server.answer = (_, __) => Answer.ok;
      await tester.tap(find.text('Riprova'));
      await tester.pumpAndSettle();
      expect(find.textContaining('collegamento manca'), findsNothing);
      expect(server.relations, hasLength(1));
    });

    testWidgets('closing during the save still reports the outcome', (tester) async {
      var savedAfterClose = false;
      String? handedBack;
      await show(
        tester,
        flow(
          onTextSyncedBack: (text) => handedBack = text,
          onSavedAfterClose: () => savedAfterClose = true,
        ),
      );
      await tester.enterText(find.byType(TextField), 'In corsa');
      await tester.tap(send);
      await tester.tap(find.byTooltip('Chiudi'));
      await show(tester, const SizedBox());
      await tester.pumpAndSettle();
      expect(handedBack, 'In corsa');
      expect(savedAfterClose, isTrue);
    });
  });

  testWidgets('DynamicCaptureBar sends only once while a save is in progress', (tester) async {
    var calls = 0;
    await show(
      tester,
      DynamicCaptureBar(onSubmit: (_) async {
        calls++;
        await Future<void>.delayed(const Duration(seconds: 1));
        return true;
      }),
    );
    await tester.enterText(find.byType(TextField), 'Doppio tocco');
    await tester.tap(send);
    await tester.pump();
    expect(send, findsNothing);
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pump(const Duration(seconds: 2));
    expect(calls, 1);
    expect(find.text('Doppio tocco'), findsNothing);
  });

  group('ChainedCaptureOverlay', () {
    Widget overlay({VoidCallback? onDismiss}) => ChainedCaptureOverlay(
          initialSeed: server.entities['project']!,
          entityRepository: server.entityRepository,
          relationRepository: server.relationRepository,
          onDismiss: onDismiss ?? () {},
        );

    testWidgets('marks a thought that was not stored and retries it', (tester) async {
      server.answer = (_, __) => Answer.offline;
      await show(tester, overlay());
      await tester.enterText(find.byType(TextField), 'Sottopensiero');
      await tester.tap(send);
      await tester.pumpAndSettle();
      expect(find.text('Non salvato.'), findsOneWidget);

      server.answer = (_, __) => Answer.ok;
      await tester.tap(find.text('Riprova'));
      await tester.pumpAndSettle();
      expect(find.text('Non salvato.'), findsNothing);
      expect(server.entities['project']!.blocks, hasLength(1));
    });

    testWidgets('closing right after adding does not interrupt the writes', (tester) async {
      var open = true;
      late StateSetter rebuild;
      await show(
        tester,
        StatefulBuilder(builder: (_, setState) {
          rebuild = setState;
          return open ? overlay(onDismiss: () => rebuild(() => open = false)) : const SizedBox();
        }),
      );
      for (final text in ['uno', 'due', 'tre']) {
        await tester.enterText(find.byType(TextField), text);
        await tester.tap(send);
      }
      await tester.tap(find.text('Fatto'));
      await tester.pumpAndSettle();
      expect(find.byType(ChainedCaptureOverlay), findsNothing);
      expect(server.entities['project']!.blocks.map((b) => b.content), ['uno', 'due', 'tre']);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('a failure after closing is reported and can be retried', (tester) async {
      var open = true;
      late StateSetter rebuild;
      server.answer = (_, __) => Answer.offline;
      await show(
        tester,
        StatefulBuilder(builder: (_, setState) {
          rebuild = setState;
          return open ? overlay(onDismiss: () => rebuild(() => open = false)) : const SizedBox();
        }),
      );
      await tester.enterText(find.byType(TextField), 'perso?');
      await tester.tap(send);
      await tester.tap(find.text('Fatto'));
      await tester.pumpAndSettle();
      expect(find.text('Una modifica al flusso non è stata salvata.'), findsOneWidget);

      server.answer = (_, __) => Answer.ok;
      await tester.tap(find.text('Riprova'));
      await tester.pumpAndSettle();
      expect(server.entities['project']!.blocks.single.content, 'perso?');
    });
  });

  testWidgets('a structured project follows the group and is not duplicated on retry',
      (tester) async {
    server.answer = (op, _) => op == 'link' ? Answer.lostResponse : Answer.ok;
    await show(
      tester,
      StructuredCaptureSheet(
        initialTitle: 'Nuovo',
        groupId: 'group-1',
        entityRepository: server.entityRepository,
        relationRepository: server.relationRepository,
      ),
    );
    await tester.enterText(
        find.widgetWithText(TextField, 'Aggiungi una prima sotto-idea o nota...'), 'Parte');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    await tester.tap(find.text('Crea Progetto con 1 elemento'));
    await tester.pumpAndSettle();
    server.answer = (_, __) => Answer.ok;
    await tester.tap(find.text('Crea Progetto con 1 elemento'));
    await tester.pumpAndSettle();

    final created = server.entities.values.where((e) => e.id != 'project').toList();
    expect(created.map((e) => e.title), ['Nuovo', 'Parte']);
    expect(created.map((e) => e.groupId), everyElement('group-1'));
    expect(server.relations, hasLength(1));
  });

  test('LifeOsCenterCubit retries with the mentions, not only the title', () async {
    final cubit = LifeOsCenterCubit(
      entityRepository: server.entityRepository,
      relationRepository: server.relationRepository,
      currentUserId: 'user-1',
    );
    addTearDown(cubit.close);
    server.answer = (_, __) => Answer.offline;
    expect(await cubit.captureSeedWithMentions('Con legame', [childOf(project)]), isNull);
    server.answer = (_, __) => Answer.ok;
    expect(await cubit.retryLastCapture(), isTrue);
    expect(server.relations.single.targetId, 'project');
    expect(cubit.state.seeds.single.title, 'Con legame');
  });
}
