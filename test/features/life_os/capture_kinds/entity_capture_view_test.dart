import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solducci/features/life_os/data/capture_kinds/entity_capture_gateway.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/capture_kind.dart';
import 'package:solducci/features/life_os/external_capture/capture_app.dart';
import 'package:solducci/features/life_os/external_capture/capture_bridge.dart';
import 'package:solducci/features/life_os/external_capture/capture_controller.dart';
import 'package:solducci/features/life_os/external_capture/capture_destinations.dart';
import 'package:solducci/features/life_os/external_capture/capture_modes.dart';
import 'package:solducci/features/life_os/external_capture/capture_session.dart';
import 'package:solducci/features/life_os/external_capture/capture_store.dart';
import 'package:solducci/features/life_os/external_capture/fixed_infinity.dart';
import 'package:solducci/features/life_os/presentation/capture_kinds/capture_chip.dart';
import 'package:solducci/features/life_os/presentation/capture_kinds/capture_kind_grid.dart';
import 'package:solducci/features/life_os/presentation/capture_kinds/entity_capture_bar.dart';
import 'package:solducci/features/life_os/presentation/widgets/dynamic_capture_bar.dart';
import 'package:solducci/models/income_category.dart';

import '../external_capture_fakes.dart';
import '../seed_capture_fakes.dart';
import 'fake_rest.dart';

class _User implements CaptureIdentity {
  @override
  Future<String?> currentUserId() async => 'user-1';
  @override
  CaptureSessionFailure? get lastFailure => null;
  @override
  void reset() {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeNative native;
  late FakeServer server;
  late FakeRest rest;

  final bubble = find.byKey(const Key('capture_bubble'));
  final grid = find.byType(CaptureKindGrid);
  final linkBar = find.byType(EntityCaptureBar);
  final field = find.descendant(of: linkBar, matching: find.byType(TextField));
  final link = find.byKey(const ValueKey('capture_kind_resource'));

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    native = FakeNative()..install();
    server = FakeServer();
    rest = FakeRest()..addList('l1', 'Da leggere');
  });

  CaptureController newController([AppCaptureBridge? bridge]) => CaptureController(
        session: _User(),
        store: bridge == null ? CaptureStore() : CaptureStore.app(),
        destinationRepository:
            FakeDestinations([const CaptureDestination(groupId: 'g1', name: 'Casa')]),
        entityRepository: server.entityRepository,
        relationRepository: server.relationRepository,
        gateway: EntityCaptureGateway(rest.client),
        bridge: bridge ?? const CaptureBridge(),
      );

  void screen(WidgetTester tester, Size size) {
    tester.view
      ..physicalSize = size * 2
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
  }

  Future<CaptureController> open(
    WidgetTester tester, {
    double y = 300,
    Size size = const Size(400, 800),
  }) async {
    screen(tester, size);
    native.anchor = {
      'onRight': true,
      'height': y / (size.height - 48),
      'x': ((size.width - 48) * 2).round(),
      'y': (y * 2).round(),
    };
    final controller = newController();
    await tester.pumpWidget(CaptureApp(controller: controller));
    await controller.start();
    await tester.pumpAndSettle();
    return controller;
  }

  Future<void> hold(WidgetTester tester, Finder icon) async {
    final gesture = await tester.startGesture(tester.getCenter(icon));
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 300));
    await gesture.up();
    await tester.pumpAndSettle();
  }

  Finder kindInGrid(CaptureKind kind) => find.byKey(ValueKey('capture_kind_${kind.name}'));

  Future<CaptureController> openOn(WidgetTester tester, CaptureKind kind, {double y = 300}) async {
    final controller = await open(tester, y: y);
    await hold(tester, bubble);
    await tester.tap(kindInGrid(kind));
    await tester.pumpAndSettle();
    return controller;
  }

  Future<CaptureController> openOnLink(WidgetTester tester, {double y = 300}) =>
      openOn(tester, CaptureKind.resource, y: y);

  /// One key at a time, as from a keyboard.
  Future<void> type(WidgetTester tester, String text) async {
    for (var i = 0; i < text.length; i++) {
      final now = tester.widget<TextField>(field).controller!.text;
      tester.testTextInput.updateEditingValue(TextEditingValue(
        text: '$now${text[i]}',
        selection: TextSelection.collapsed(offset: now.length + 1),
      ));
      await tester.pump();
    }
    await tester.pump(const Duration(milliseconds: 400)); // the draft is kept
  }

  Future<void> paste(WidgetTester tester, String text) async {
    tester.testTextInput.updateEditingValue(TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    ));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 400));
  }

  String text(WidgetTester tester) => tester.widget<TextField>(field).controller!.text;
  Finder chip(String label) => find.widgetWithText(CaptureChip, label);

  final title = find.byKey(const Key('capture_title'));
  final wheel = find.byKey(const Key('capture_mode_wheel'));

  testWidgets('a tap on the label shows only the kinds, with the text and the keyboard',
      (tester) async {
    final controller = await open(tester);
    tester.testTextInput.updateEditingValue(const TextEditingValue(text: 'Chiamare Marco'));
    await tester.pumpAndSettle();
    await tester.tap(title);
    await tester.pumpAndSettle();
    expect(grid, findsOneWidget);
    expect(wheel, findsNothing);
    expect(tester.testTextInput.isVisible, isTrue);
    expect(native.calls, isNot(contains('openApp')));

    await tester.tap(title);
    await tester.pumpAndSettle();
    expect(grid, findsNothing);

    await tester.tap(title);
    await tester.pumpAndSettle();
    await tester.tap(kindInGrid(CaptureKind.task));
    await tester.pumpAndSettle();
    expect(controller.kind, CaptureKind.task);
    expect(text(tester), 'Chiamare Marco');
    expect(grid, findsNothing);
  });

  group('held and slid to a kind', () {
    Future<TestGesture> press(WidgetTester tester, Finder icon) async {
      final gesture = await tester.startGesture(tester.getCenter(icon));
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 300));
      return gesture;
    }

    testWidgets('sideways first: letting go on a kind chooses it', (tester) async {
      final controller = await open(tester, y: 600);
      final gesture = await press(tester, bubble);
      await gesture.moveBy(const Offset(-30, 4));
      await tester.pump();
      await gesture.moveTo(tester.getCenter(kindInGrid(CaptureKind.expense)));
      await tester.pumpAndSettle();
      expect(controller.kind, CaptureKind.seed);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(controller.kind, CaptureKind.expense);
      expect(wheel, findsNothing);
      expect(linkBar, findsOneWidget);
    });

    testWidgets('let go outside: nothing changes, wheel and kinds stay', (tester) async {
      final controller = await open(tester, y: 600);
      final gesture = await press(tester, bubble);
      await gesture.moveBy(const Offset(-30, 4));
      await tester.pump();
      await gesture.moveTo(tester.getCenter(kindInGrid(CaptureKind.expense)));
      await tester.pump();
      await gesture.moveTo(tester.getCenter(bubble) - const Offset(80, 0));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(controller.kind, CaptureKind.seed);
      expect(wheel, findsOneWidget);
      expect(link.hitTestable(), findsOneWidget);
    });

    testWidgets('up or down first: the wheel turns, and no kind is taken', (tester) async {
      final controller = await open(tester, y: 600);
      final gesture = await press(tester, bubble);
      await gesture.moveBy(const Offset(4, -30));
      await tester.pump();
      await gesture.moveBy(const Offset(0, -30));
      await tester.pump();
      await gesture.moveBy(const Offset(-200, 0));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(controller.kind, CaptureKind.seed);
      expect(wheel, findsOneWidget); // a mode, with its panel
      expect(find.byType(CaptureModePanel), findsOneWidget);
      expect(grid, findsNothing);
    });
  });

  testWidgets('event: the day and the hour go to their chips, and a chip changes the day',
      (tester) async {
    final controller = await openOn(tester, CaptureKind.event, y: 600);
    await type(tester, 'Cena domani alle 20:30');
    expect(chip('Domani'), findsOneWidget);
    expect(chip('20:30'), findsOneWidget);
    await tester.tap(chip('Domani'));
    await tester.pumpAndSettle();
    await tester.tap(chip('Oggi'));
    await tester.pumpAndSettle();
    expect(text(tester).contains('domani'), isFalse);
    expect(controller.entity.event.day, isNotNull);

    await tester.ensureVisible(chip('Luogo'));
    await tester.tap(chip('Luogo'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('event_place_field')), 'Da Gino');
    await tester.tap(find.text('Ok'));
    await tester.pumpAndSettle();
    expect(chip('Da Gino'), findsOneWidget);
    await tester.tap(find.byKey(const Key('entity_send')));
    await tester.pumpAndSettle();
    expect(rest.documents.last['title'], 'Cena');
    expect(rest.events.single['location'], 'Da Gino');
    expect(tester.takeException(), isNull);
  });

  testWidgets('income: its own categories, and nobody to divide it with', (tester) async {
    rest.addWallet('w1', 'Conto');
    await openOn(tester, CaptureKind.income, y: 600);
    await type(tester, '1200 stipendio');
    expect(find.byKey(const Key('category_chip')), findsOneWidget);
    await tester.tap(chip(IncomeCategory.stipendio.label));
    await tester.pumpAndSettle();
    await tester.ensureVisible(chip(IncomeCategory.rimborso.label));
    await tester.tap(chip(IncomeCategory.rimborso.label));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('entity_send')));
    await tester.pumpAndSettle();
    expect(rest.incomes.single['category'], 'rimborso');
    expect(tester.takeException(), isNull);
  });

  testWidgets('from the bubble what was stored opens in the app', (tester) async {
    await openOnLink(tester);
    await paste(tester, 'https://a.it/x');
    await tester.tap(find.byKey(const Key('entity_send')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apri'));
    await tester.pumpAndSettle();
    expect(native.calls, contains('openCaptured'));
  });

  testWidgets('the kinds never push out the label that closes them', (tester) async {
    for (final y in [250.0, 330.0]) {
      await open(tester, y: y);
      for (final kind in [CaptureKind.resource, CaptureKind.seed]) {
        final label = find.descendant(
          of: find.byWidgetPredicate((w) =>
              w.key == const Key('capture_title') || w.key == const Key('capture_kind_pill')),
          matching: find.byIcon(Icons.arrow_drop_down_rounded),
        );
        await tester.tap(label);
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(find.byIcon(Icons.arrow_drop_up_rounded)).dy, greaterThan(0));
        await tester.ensureVisible(kindInGrid(kind));
        await tester.pumpAndSettle();
        await tester.tap(kindInGrid(kind));
        await tester.pumpAndSettle();
      }
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('beside the label there is still a way to the app', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const Key('open_app_link')));
    await tester.pumpAndSettle();
    expect(native.calls, contains('openApp'));
  });

  testWidgets('the label held shows the wheel, and turned it changes mode', (tester) async {
    await open(tester);
    await hold(tester, title);
    expect(wheel, findsOneWidget);
    await tester.tap(bubble);
    await tester.pumpAndSettle();
    expect(wheel, findsNothing);

    final gesture = await tester.startGesture(tester.getCenter(title));
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    await gesture.moveBy(const Offset(0, -60));
    await tester.pump(const Duration(milliseconds: 300));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(title.hitTestable(), findsNothing, reason: 'another mode');
  });

  testWidgets('the label of a kind does the same', (tester) async {
    await openOn(tester, CaptureKind.task);
    final pill = find.descendant(
      of: find.byKey(const Key('capture_kind_pill')),
      matching: find.text('Task'),
    );
    await tester.tap(pill);
    await tester.pumpAndSettle();
    expect(grid, findsOneWidget);
    expect(wheel, findsNothing);
    await tester.tap(kindInGrid(CaptureKind.task));
    await tester.pumpAndSettle();
    await hold(tester, pill);
    expect(wheel, findsOneWidget);
  });

  testWidgets('fixed in a narrow screen the header still fits', (tester) async {
    await open(tester, size: const Size(320, 600));
    await tester.tap(title);
    await tester.pumpAndSettle();
    expect(grid, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('tasks', () {
    final send = find.byKey(const Key('entity_send'));
    Finder card(String title) =>
        find.descendant(of: find.byKey(const Key('task_chain')), matching: find.text(title));
    Finder inside(CaptureController c, String title) =>
        find.byKey(ValueKey('add_inside_${c.tasks.firstWhere((t) => t.title == title).id}'));

    Future<void> add(WidgetTester tester, String text) async {
      await paste(tester, text);
      await tester.tap(send);
      await tester.pumpAndSettle();
    }

    testWidgets('one after the other, and inside the one chosen', (tester) async {
      rest.addList('t1', 'Casa', type: 'todo');
      final c = await openOn(tester, CaptureKind.task, y: 600);
      await add(tester, 'Trasloco');
      expect(card('Trasloco'), findsOneWidget);
      expect(find.text('1 salvata in Casa'), findsOneWidget);
      expect(text(tester), isEmpty);
      expect(tester.testTextInput.isVisible, isTrue);

      await tester.tap(inside(c, 'Trasloco'));
      await tester.pumpAndSettle();
      expect(chip('Dentro: Trasloco'), findsOneWidget);
      await add(tester, 'Scatole');
      await add(tester, 'Furgone');
      await tester.tap(find.byTooltip('Aggiungi fuori da Trasloco'));
      await tester.pumpAndSettle();
      await add(tester, 'Banca');

      final id = rest.tasks.first['id'];
      expect([for (final t in rest.tasks) (t['title'], t['parent_task_id'])],
          [('Trasloco', null), ('Scatole', id), ('Furgone', id), ('Banca', null)]);
      expect(tester.getTopLeft(card('Scatole')).dx,
          greaterThan(tester.getTopLeft(card('Trasloco')).dx));
      expect(tester.takeException(), isNull);
    });

    testWidgets('the card just written is in sight, with many of them and a keyboard',
        (tester) async {
      await openOn(tester, CaptureKind.task, y: 600);
      tester.view.viewInsets = const FakeViewPadding(bottom: 600);
      await tester.pumpAndSettle();
      for (var i = 1; i <= 8; i++) {
        await add(tester, 'Cosa $i');
      }
      expect(card('Cosa 8').hitTestable(), findsOneWidget);
      expect(field.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a pasted list says how many it is, and the day goes to its chip', (tester) async {
      await openOn(tester, CaptureKind.task, y: 600);
      await paste(tester, 'Spesa\n- latte\n- uova');
      expect(chip('3 task, 2 dentro altre'), findsOneWidget);
      await paste(tester, 'Chiamare Marco domani');
      expect(chip('Domani'), findsOneWidget);
      await tester.tap(find.byTooltip('Fa parte del testo: domani'));
      await tester.pumpAndSettle();
      expect(chip('Scadenza'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 400)); // the draft is kept
    });

    testWidgets('day and priority are chosen in the row, with the keyboard open', (tester) async {
      await openOn(tester, CaptureKind.task, y: 600);
      await paste(tester, 'Bolletta');
      await tester.tap(chip('Scadenza'));
      await tester.pumpAndSettle();
      await tester.tap(chip('Domani'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(chip('Priorità'));
      await tester.tap(chip('Priorità'));
      await tester.pumpAndSettle();
      await tester.tap(chip('Alta'));
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, isTrue);
      await tester.tap(send);
      await tester.pumpAndSettle();
      expect(rest.tasks.single['priority'], 'high');
      expect(rest.tasks.single['due_date'], isNotNull);
      expect(find.text('Domani · Priorità alta'), findsOneWidget);
      expect(chip('Scadenza'), findsOneWidget, reason: 'the next one starts clean');
    });

    testWidgets('a card can be renamed and deleted, asking when others go with it', (tester) async {
      await openOn(tester, CaptureKind.task, y: 600);
      await add(tester, 'Spesa\n- latte');
      await tester.tap(find.byTooltip('Modifica latte'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('task_title_field')), 'latte intero');
      await tester.tap(find.byTooltip('Salva il titolo'));
      await tester.pumpAndSettle();
      expect(rest.tasks.last['title'], 'latte intero');

      await tester.tap(find.byTooltip('Elimina Spesa'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Annulla'));
      await tester.pumpAndSettle();
      expect(rest.tasks, hasLength(2));
      await tester.tap(find.byTooltip('Elimina Spesa'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Elimina'));
      await tester.pumpAndSettle();
      expect(rest.tasks, isEmpty);
      expect(find.byKey(const Key('task_chain')), findsNothing);
    });

    testWidgets('a card held and dropped on another goes inside it', (tester) async {
      final c = await openOn(tester, CaptureKind.task, y: 600);
      await add(tester, 'Trasloco\nScatole');
      final gesture = await tester.startGesture(tester.getCenter(card('Scatole')));
      await tester.pump(const Duration(milliseconds: 400));
      await gesture.moveTo(tester.getCenter(find.byKey(ValueKey('task_${c.tasks.first.id}'))));
      await tester.pump();
      expect(find.text('Dentro "Trasloco"'), findsOneWidget);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(rest.tasks.last['parent_task_id'], c.tasks.first.id);
      expect(find.byKey(const Key('task_title_field')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('"Fatto" closes', (tester) async {
      await openOn(tester, CaptureKind.task, y: 600);
      await add(tester, 'Banca');
      await tester.tap(find.byKey(const Key('task_chain_done')));
      await tester.pumpAndSettle();
      expect(native.calls, contains('close'));
    });
  });

  testWidgets('held, the grid is there on Cattura, can be tapped, and goes with the wheel',
      (tester) async {
    await open(tester);
    expect(grid, findsNothing);
    final gesture = await tester.startGesture(tester.getCenter(bubble));
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    await tester.pumpAndSettle();
    expect(link.hitTestable(), findsOneWidget);

    await gesture.moveBy(const Offset(0, -60));
    await tester.pumpAndSettle();
    expect(grid, findsNothing);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.text(CaptureMode.recent.purpose), findsOneWidget);
  });

  testWidgets('a tap on Link: its bar, with the keyboard open', (tester) async {
    await openOnLink(tester);
    expect(linkBar, findsOneWidget);
    expect(find.byType(DynamicCaptureBar), findsNothing);
    expect(chip('Nessun link'), findsOneWidget);
    expect(chip('Da leggere'), findsOneWidget);
    expect(tester.testTextInput.isVisible, isTrue);
    await type(tester, 'ciao');
    expect(text(tester), 'ciao');
  });

  testWidgets('a pasted link leaves the text for its chip; the cross puts it back', (tester) async {
    await openOnLink(tester);
    await paste(tester, 'Guarda https://a.it/x bello');
    expect(text(tester), 'Guarda bello');
    expect(chip('a.it/x'), findsOneWidget);
    expect(
        tester.getRect(chip('a.it/x')).bottom,
        lessThanOrEqualTo(
            tester.getRect(find.byKey(const ValueKey('entity_capture_container'))).top));

    await tester.tap(find.byTooltip('Rimetti nel testo a.it/x'));
    await tester.pumpAndSettle();
    expect(text(tester), 'Guarda https://a.it/x bello');
    await type(tester, ' !');
    expect(text(tester), 'Guarda https://a.it/x bello !');
    expect(chip('Nessun link'), findsOneWidget);
  });

  testWidgets('a written link leaves only once it is finished', (tester) async {
    await openOnLink(tester);
    await type(tester, 'vedi negozio.com');
    expect(chip('Nessun link'), findsOneWidget);
    await type(tester, ' domani');
    await tester.pumpAndSettle();
    expect(text(tester), 'vedi domani');
    expect(chip('negozio.com'), findsOneWidget);
  });

  testWidgets('two links pasted at once are two chips', (tester) async {
    await openOnLink(tester);
    await paste(tester, 'a.it/x b.com/y');
    expect(text(tester), isEmpty);
    expect(chip('a.it/x'), findsOneWidget);
    expect(chip('b.com/y'), findsOneWidget);
  });

  testWidgets('sent from the keyboard: confirmed, empty, still open; undo', (tester) async {
    await openOnLink(tester);
    await paste(tester, 'https://a.it/x');
    await type(tester, 'Ricetta');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pumpAndSettle();
    expect(rest.resources.single['title'], 'Ricetta');
    expect(find.text('Ricetta in Da leggere'), findsOneWidget);
    expect(text(tester), isEmpty);
    expect(tester.testTextInput.isVisible, isTrue);

    await tester.tap(find.text('Annulla'));
    await tester.pumpAndSettle();
    expect(rest.resources, isEmpty);
    expect(find.text('Ricetta in Da leggere'), findsNothing);
  });

  testWidgets('the confirmation goes away by itself', (tester) async {
    await openOnLink(tester);
    await type(tester, 'Libro');
    await tester.tap(find.byKey(const Key('entity_send')));
    await tester.pumpAndSettle();
    expect(find.text('Libro in Da leggere'), findsOneWidget);
    await tester.pump(const Duration(seconds: 7));
    expect(find.text('Libro in Da leggere'), findsNothing);
  });

  testWidgets('offline the text and the link stay, and can be sent again', (tester) async {
    await openOnLink(tester);
    await paste(tester, 'Ricetta a.it/x');
    rest.offline = true;
    await tester.tap(find.byKey(const Key('entity_send')));
    await tester.pumpAndSettle();
    expect(find.textContaining('al sicuro'), findsOneWidget);
    expect(chip('a.it/x'), findsOneWidget);
    rest.offline = false;
    await tester.tap(find.text('Riprova'));
    await tester.pumpAndSettle();
    expect(rest.resources, hasLength(1));
  });

  testWidgets('nothing to send: says what is missing', (tester) async {
    await openOnLink(tester);
    await tester.tap(find.byKey(const Key('entity_send')));
    await tester.pumpAndSettle();
    expect(find.text('Incolla un link o scrivi un titolo.'), findsOneWidget);
    expect(rest.resources, isEmpty);
  });

  testWidgets('the empty chip pastes from the clipboard', (tester) async {
    var copied = 'solo parole';
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform,
        (call) async => call.method == 'Clipboard.getData' ? {'text': copied} : null);
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));
    await openOnLink(tester);
    await tester.tap(chip('Nessun link'));
    await tester.pumpAndSettle();
    expect(find.text('Negli appunti non c\'è un link.'), findsOneWidget);
    copied = 'https://a.it/x';
    await tester.tap(chip('Nessun link'));
    await tester.pumpAndSettle();
    expect(chip('a.it/x'), findsOneWidget);
  });

  testWidgets('another list, or a new one, from its chip', (tester) async {
    rest.addList('l2', 'Video');
    await openOnLink(tester);
    await tester.tap(chip('Da leggere'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Video'));
    await tester.pumpAndSettle();
    expect(chip('Video'), findsOneWidget);
    expect(tester.testTextInput.isVisible, isTrue);

    await tester.tap(chip('Video'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nuova lista'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('new_capture_list')), 'Ricette');
    await tester.tap(find.text('Usa'));
    await tester.pumpAndSettle();
    expect(chip('Nuova: Ricette'), findsOneWidget);
    expect(rest.documents, hasLength(2), reason: 'created only on sending');
  });

  testWidgets('products: a chip each, changed from the chip without losing the keyboard',
      (tester) async {
    rest
      ..addList('s1', 'Casa', type: 'shopping_list')
      ..tables['shopping_list_items']!
          .add({'id': 'a', 'document_id': 's1', 'name': 'Latte', 'is_bought': false});
    await openOn(tester, CaptureKind.product);
    await type(tester, 'latte, 2 uova');
    expect(chip('Casa'), findsOneWidget);
    expect(chip('latte ×1 · già in lista'), findsOneWidget);
    expect(chip('uova ×2'), findsOneWidget);
    expect(find.byKey(const Key('link_chip_empty')), findsNothing);

    await tester.ensureVisible(chip('uova ×2'));
    await tester.tap(find.text('uova ×2'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Più uova'));
    await tester.pumpAndSettle();
    expect(text(tester), 'latte, uova x3');
    await tester.ensureVisible(find.text('conf'));
    await tester.tap(find.text('conf'));
    await tester.pumpAndSettle();
    expect(text(tester), 'latte, uova x3 conf');
    await tester.tap(find.byTooltip('Fatto'));
    await tester.pumpAndSettle();
    expect(chip('uova 3 conf'), findsOneWidget);
    expect(tester.testTextInput.isVisible, isTrue);

    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pumpAndSettle();
    expect(rest.tables['shopping_list_items'], hasLength(3));
    expect(find.text('2 prodotti in Casa'), findsOneWidget);
    expect(find.text('Apri'), findsNothing); // no page for it
  });

  testWidgets('a number that is part of the name: the cross leaves it there', (tester) async {
    await openOn(tester, CaptureKind.product);
    await type(tester, '7 up');
    expect(chip('up ×7'), findsOneWidget);
    await tester.tap(find.byTooltip('Il numero fa parte del nome: 7 up'));
    await tester.pumpAndSettle();
    expect(chip('7 up ×1'), findsOneWidget);
    expect(text(tester), '7 up');
    await tester.tap(find.byKey(const Key('entity_send')));
    await tester.pumpAndSettle();
    expect(rest.tables['shopping_list_items']!.single['name'], '7 up');
  });

  testWidgets('a note is made of lines, goes in a folder, and is stored by the button',
      (tester) async {
    rest.addList('n1', 'Vecchia', type: 'note', folder: 'Progetti');
    await openOn(tester, CaptureKind.note);
    expect(tester.widget<TextField>(field).textInputAction, TextInputAction.newline);
    await tester.tap(chip('Nessuna cartella'));
    await tester.pumpAndSettle();
    expect(find.text('Nuova cartella'), findsOneWidget);
    await tester.tap(find.text('Progetti'));
    await tester.pumpAndSettle();
    expect(chip('Progetti'), findsOneWidget);
    await type(tester, 'Idea\ntesto');
    await tester.tap(find.byTooltip('Salva Nota'));
    await tester.pumpAndSettle();
    expect(find.text('Idea in Progetti'), findsOneWidget);
    expect(rest.tables['note_items']!.single['content'], 'testo');
  });

  testWidgets('from a kind to another the text stays and the keyboard too', (tester) async {
    await openOnLink(tester);
    await type(tester, 'parlare di soldi');
    await tester.tap(find.text('Link'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(kindInGrid(CaptureKind.asterisk));
    await tester.pumpAndSettle();
    await tester.tap(kindInGrid(CaptureKind.asterisk));
    await tester.pumpAndSettle();
    expect(text(tester), 'parlare di soldi');
    expect(chip('Nuova: Asterischi'), findsOneWidget);
    expect(tester.testTextInput.isVisible, isTrue);
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pumpAndSettle();
    expect(rest.tables['asterisk_items'], hasLength(1));
  });

  group('expense', () {
    Finder keyed(String key) => find.byKey(Key(key));
    String labelOf(WidgetTester tester, String key) => tester
        .widget<CaptureChip>(find.ancestor(
            of: find.descendant(of: keyed(key), matching: find.byType(Text)),
            matching: find.byType(CaptureChip)))
        .label;

    Future<void> tapShown(WidgetTester tester, Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    setUp(() {
      rest
        ..addWallet('w1', 'Conto')
        ..addWallet('wg', 'Cassa', group: 'g1')
        ..addMembers('g1', {'user-1': 'Ale', 'u2': 'Bea', 'u3': 'Carlo'});
    });

    testWidgets('typed, shown in the chips, sent; the text never moves', (tester) async {
      await openOn(tester, CaptureKind.expense);
      expect(labelOf(tester, 'amount_chip_empty'), 'Importo');
      await type(tester, '12,50 pizza ieri');
      expect(text(tester), '12,50 pizza ieri');
      expect(chip('12,50 €'), findsOneWidget);
      expect(labelOf(tester, 'day_chip'), 'Ieri');
      expect(labelOf(tester, 'category_chip'), 'Altro');
      expect(labelOf(tester, 'wallet_chip'), 'Conto');
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await tester.pumpAndSettle();
      expect(rest.expenses.single['description'], 'pizza');
      expect(find.text('pizza 12,50 € in Personale'), findsOneWidget);
      expect(text(tester), isEmpty);
    });

    testWidgets('between two numbers it asks, and waits', (tester) async {
      await openOn(tester, CaptureKind.expense);
      await type(tester, 'iphone 15 800');
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await tester.pumpAndSettle();
      expect(rest.expenses, isEmpty);
      expect(find.textContaining('Quale di questi'), findsOneWidget);

      await tester.tap(chip('800 €?'));
      await tester.pumpAndSettle();
      expect(chip('800 €'), findsOneWidget);
      expect(tester.testTextInput.isVisible, isTrue);
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await tester.pumpAndSettle();
      final row = rest.expenses.single;
      expect((row['description'], row['amount']), ('iphone 15', 800));
    });

    testWidgets('category, day and wallet are chosen with the keyboard open', (tester) async {
      await openOn(tester, CaptureKind.expense);
      await type(tester, '12 pizza ieri');
      await tapShown(tester, keyed('category_chip'));
      expect(chip('Investimento'), findsNothing);
      await tapShown(tester, chip('Ristorante'));
      expect(labelOf(tester, 'category_chip'), 'Ristorante');

      await tapShown(tester, keyed('day_chip'));
      await tapShown(tester, chip('Oggi'));
      expect(labelOf(tester, 'day_chip'), 'Oggi');
      expect(text(tester).trim(), '12 pizza');

      await tapShown(tester, keyed('wallet_chip'));
      await tapShown(tester, chip('Nessuno'));
      expect(labelOf(tester, 'wallet_chip'), 'Nessun portafoglio');
      expect(tester.testTextInput.isVisible, isTrue);

      await tester.testTextInput.receiveAction(TextInputAction.send);
      await tester.pumpAndSettle();
      final row = rest.expenses.single;
      expect((row['type'], row.containsKey('wallet_id')), ('ristorante', false));
    });

    testWidgets('in a group: the share is shown, and the sheet changes who pays', (tester) async {
      final controller = await openOn(tester, CaptureKind.expense);
      await type(tester, '10 cena');
      await controller.moveTo('g1');
      await tester.pumpAndSettle();
      expect(labelOf(tester, 'split_chip'), startsWith('Io · in 3 · 3,3'));

      await tapShown(tester, keyed('split_chip'));
      expect(find.text('Chi ha pagato'), findsOneWidget);
      await tapShown(tester, find.byKey(const ValueKey('sharer_u3')));
      await tapShown(tester, find.widgetWithText(ChoiceChip, 'Bea'));
      await tapShown(tester, find.text('Fatto'));
      expect(labelOf(tester, 'split_chip'), 'Bea · in 2 · 5 €');
      expect(keyed('wallet_chip'), findsNothing);

      expect(tester.testTextInput.isVisible, isTrue);
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await tester.pumpAndSettle();
      expect(rest.expenses.single['paid_by'], 'u2');
      expect({for (final s in rest.splits) s['user_id']: s['amount']}, {'user-1': 5.0, 'u2': 5.0});
    });
  });

  for (final kind in CaptureKind.values.skip(1)) {
    testWidgets('${kind.name}: every control has a name and is large enough, also in large text',
        (tester) async {
      final semantics = tester.ensureSemantics();
      await openOn(tester, kind);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await type(tester, '2 uova');
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      if (kind == CaptureKind.product) {
        await tester.ensureVisible(find.text('uova ×2'));
        await tester.tap(find.text('uova ×2'));
        await tester.pumpAndSettle();
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      }
      expect(tester.takeException(), isNull);
      semantics.dispose();
    });
  }

  testWidgets('back and the cross return to the seed, with everything in the text', (tester) async {
    await openOnLink(tester);
    await paste(tester, 'Guarda a.it/x');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    final seed = tester.widget<TextField>(
        find.descendant(of: find.byType(DynamicCaptureBar), matching: find.byType(TextField)));
    expect(seed.controller!.text, 'Guarda a.it/x');
    expect(tester.testTextInput.isVisible, isTrue);
    expect(native.calls, isNot(contains('close')));

    // And from the seed, the link is found again
    await hold(tester, bubble);
    await tester.tap(link);
    await tester.pumpAndSettle();
    expect(chip('a.it/x'), findsOneWidget);
    await tester.tap(find.byTooltip('Torna al seme'));
    await tester.pumpAndSettle();
    expect(find.byType(DynamicCaptureBar), findsOneWidget);
  });

  testWidgets('the name of the kind opens the grid without the wheel', (tester) async {
    await openOnLink(tester);
    await tester.tap(find.text('Link'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('capture_kinds')).hitTestable(), findsOneWidget);
    expect(find.byKey(const Key('capture_mode_wheel')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('capture_kind_seed')));
    await tester.pumpAndSettle();
    expect(find.byType(DynamicCaptureBar), findsOneWidget);
  });

  testWidgets('outside the bar closes, and the draft waits', (tester) async {
    final controller = await openOnLink(tester);
    await paste(tester, 'Guarda a.it/x');
    await tester.tapAt(const Offset(100, 700));
    await tester.pumpAndSettle();
    expect(native.calls, contains('close'));
    expect(controller.kind, CaptureKind.resource);
  });

  testWidgets('with the icon at the top the chips go under the field', (tester) async {
    await openOnLink(tester, y: 60);
    expect(tester.getTopLeft(chip('Nessun link')).dy,
        greaterThan(tester.getCenter(find.byKey(const ValueKey('entity_capture_container'))).dy));
  });

  testWidgets('a small screen with the keyboard and large text: nothing overflows', (tester) async {
    await open(tester, y: 200, size: const Size(360, 480));
    // The seed's header, in the square letters of the tests
    tester.takeException();
    await hold(tester, bubble);
    await tester.ensureVisible(link);
    await tester.pumpAndSettle();
    await tester.tap(link);
    await tester.pumpAndSettle();
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    tester.view.viewInsets = const FakeViewPadding(bottom: 440);
    await tester.pumpAndSettle();
    await paste(tester, 'Un titolo abbastanza lungo da occupare più righe https://a.it/x');
    await tester.tap(find.byTooltip('Salva Link'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(rest.resources, hasLength(1));
  });

  testWidgets('every control has a name and is large enough', (tester) async {
    final semantics = tester.ensureSemantics();
    await openOnLink(tester);
    await paste(tester, 'Guarda a.it/x');
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    expect(find.bySemanticsLabel('Lista Da leggere, predefinita'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('from the bar fixed in the app: same grid, and the list can be opened',
      (tester) async {
    screen(tester, const Size(400, 800));
    final bridge = AppCaptureBridge();
    final controller = newController(bridge);
    final navigatorKey = GlobalKey<NavigatorState>();
    final opened = <(CaptureKind, String)>[];
    await tester.pumpWidget(MaterialApp(
      navigatorKey: navigatorKey,
      builder: (context, child) => FixedInfinityFrame(
        navigatorKey: navigatorKey,
        routeChanges: ValueNotifier(0),
        currentPath: () => '/home',
        controller: () => controller,
        bridge: bridge,
        openEntity: (_) {},
        openList: (kind, id) => opened.add((kind, id)),
        child: child!,
      ),
      home: const Scaffold(body: SizedBox.expand()),
    ));
    await tester.pumpAndSettle();
    await hold(tester, find.byKey(const Key('fixed_infinity_icon')));
    expect(link.hitTestable(), findsOneWidget);
    await tester.tap(link);
    await tester.pumpAndSettle();
    await paste(tester, 'https://a.it/x');

    // Closed with a draft: the bar at rest shows what it is
    await tester.tap(bubble);
    await tester.pumpAndSettle();
    final rested = find.byKey(const Key('fixed_infinity_field'));
    expect(find.descendant(of: rested, matching: find.byIcon(Icons.link_rounded)), findsOneWidget);
    expect(find.descendant(of: rested, matching: find.text('https://a.it/x')), findsOneWidget);

    await tester.tap(rested);
    await tester.pumpAndSettle();
    expect(chip('a.it/x'), findsOneWidget);
    await tester.tap(find.byKey(const Key('entity_send')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apri'));
    await tester.pumpAndSettle();
    expect(opened, [(CaptureKind.resource, 'l1')]);
    expect(linkBar, findsNothing);
  });
}
