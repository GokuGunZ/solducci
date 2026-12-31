import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solducci/features/feedback/feedback.dart';
import 'package:solducci/features/feedback/feedback_board_view.dart';
import 'package:solducci/features/feedback/feedback_origin.dart';
import 'package:solducci/features/life_os/external_capture/capture_app.dart';
import 'package:solducci/features/life_os/external_capture/capture_controller.dart';
import 'package:solducci/features/life_os/external_capture/capture_modes.dart';
import 'package:solducci/features/life_os/external_capture/capture_session.dart';
import 'package:solducci/features/life_os/external_capture/capture_store.dart';
import 'package:solducci/features/life_os/external_capture/fixed_infinity.dart';
import 'package:solducci/features/life_os/presentation/widgets/keyboard_dock.dart';

import '../life_os/external_capture_fakes.dart';
import '../life_os/seed_capture_fakes.dart';

class _Sender implements FeedbackSender {
  final sent = <(FeedbackDraft, Map<String, Object?>)>[];
  final attempts = <String>[];
  bool offline = false;

  @override
  Future<void> send(FeedbackDraft feedback, Map<String, Object?> context) async {
    attempts.add(feedback.id);
    if (offline) throw Exception('offline');
    sent.add((feedback, context));
  }
}

class _User implements CaptureIdentity {
  @override
  Future<String?> currentUserId() async => 'user-1';
  @override
  CaptureSessionFailure? get lastFailure => null;
  @override
  void reset() {}
}

class _Board implements FeedbackBoard {
  bool allowed = true;
  bool offline = false;
  final open = <ReceivedFeedback>[];
  final done = <ReceivedFeedback>[];

  @override
  Future<bool> canRead() async => allowed;

  @override
  Future<List<ReceivedFeedback>> list({required bool resolved, required int limit}) async =>
      List.of(resolved ? done : open);

  @override
  Future<void> setResolved(String id, bool resolved) async {
    if (offline) throw Exception('offline');
    final (from, to) = resolved ? (open, done) : (done, open);
    to.add(from.firstWhere((f) => f.id == id));
    from.removeWhere((f) => f.id == id);
  }
}

class KitchenPage extends StatelessWidget {
  const KitchenPage({super.key});
  @override
  Widget build(BuildContext context) => const Scaffold(
        body: IndexedStack(index: 1, children: [OvenView(), FridgeView()]),
      );
}

class OvenView extends StatelessWidget {
  const OvenView({super.key});
  @override
  Widget build(BuildContext context) => const Text('forno');
}

class FridgeView extends StatelessWidget {
  const FridgeView({super.key});
  @override
  Widget build(BuildContext context) => ListView(children: const [Text('frigo')]);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Sender sender;
  late CaptureController controller;

  final field = find.byKey(const Key('feedback_field'));
  final send = find.widgetWithText(FilledButton, 'Invia');

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppTrail.instance.clear();
    sender = _Sender();
  });

  void phone(WidgetTester tester, [Size size = const Size(400, 800)]) {
    tester.view
      ..physicalSize = size * 2
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
  }

  /// Holds the icon and turns the wheel to the feedback.
  Future<void> choose(WidgetTester tester, Finder icon) async {
    final gesture = await tester.startGesture(tester.getCenter(icon));
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 300));
    await gesture.moveBy(Offset(0, -60.0 * CaptureMode.feedback.index));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
  }

  Future<void> startApp(WidgetTester tester, {Size size = const Size(400, 800)}) async {
    phone(tester, size);
    FakeNative().install();
    final server = FakeServer();
    final bridge = AppCaptureBridge();
    controller = CaptureController(
      session: _User(),
      store: CaptureStore.app(),
      destinationRepository: FakeDestinations(),
      entityRepository: server.entityRepository,
      relationRepository: server.relationRepository,
      bridge: bridge,
      feedbackSender: sender,
      feedbackOrigin:
          AppFeedbackOrigin(activeContext: () => {'name': 'Casa', 'group_id': 'group-1'}),
    );
    final navigatorKey = GlobalKey<NavigatorState>();
    final path = ValueNotifier('/home');
    addTearDown(path.dispose);
    await tester.pumpWidget(MaterialApp(
      navigatorKey: navigatorKey,
      builder: (context, child) => KeyboardDock(
        child: FixedInfinityFrame(
          navigatorKey: navigatorKey,
          routeChanges: path,
          currentPath: () => path.value,
          controller: () => controller,
          bridge: bridge,
          openEntity: (_) {},
          child: child!,
        ),
      ),
      home: const KitchenPage(),
    ));
    path.value = '/kitchen';
    await tester.pumpAndSettle();
    await choose(tester, find.byKey(const Key('fixed_infinity_icon')));
  }

  testWidgets('from the fixed bar: says which page, tab and group it comes from', (tester) async {
    await startApp(tester);
    expect(tester.widget<FilledButton>(send).onPressed, isNull, reason: 'nothing written yet');

    await tester.tap(find.text('Idea'));
    await tester.enterText(field, '  Un frigo più grande ');
    await tester.pump();
    await tester.tap(send);
    await tester.pumpAndSettle();

    expect(find.text('Inviato, grazie!'), findsOneWidget);
    final (feedback, context) = sender.sent.single;
    expect(feedback.kind, FeedbackKind.idea);
    expect(feedback.message, '  Un frigo più grande ');
    expect(context['source'], 'app');
    expect(context['path'], '/kitchen');
    expect(context['screens'], ['KitchenPage', 'FridgeView'], reason: 'not the hidden tab');
    expect([for (final step in context['trail'] as List) step['place']], ['/home (feed)', '/kitchen']);
    expect(context['context'], {'name': 'Casa', 'group_id': 'group-1'});
    expect(context['capture'], {'kind': 'Seme', 'destination': 'Personale', 'has_draft': false});

    await tester.tap(find.text('Scrivine un altro'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field).controller!.text, isEmpty);
  });

  testWidgets('offline the text stays, and sending again keeps its identity', (tester) async {
    await startApp(tester);
    sender.offline = true;
    await tester.enterText(field, 'Si blocca');
    await tester.pump();
    await tester.tap(send);
    await tester.pumpAndSettle();
    expect(find.textContaining('Il testo è ancora qui'), findsOneWidget);
    expect(find.text('Si blocca'), findsOneWidget);

    sender.offline = false;
    await tester.tap(send);
    await tester.pumpAndSettle();
    expect(sender.attempts, hasLength(2));
    expect(sender.attempts.toSet(), hasLength(1));
    expect(sender.sent, hasLength(1));
  });

  testWidgets('changed after a failure it is another one: the change is not lost', (tester) async {
    await startApp(tester);
    sender.offline = true;
    await tester.enterText(field, 'Si blocca');
    await tester.pump();
    await tester.tap(send);
    await tester.pumpAndSettle();
    sender.offline = false;
    await tester.enterText(field, 'Si blocca sempre');
    await tester.pump();
    await tester.tap(send);
    await tester.pumpAndSettle();
    expect(sender.attempts.toSet(), hasLength(2));
    expect(sender.sent.single.$1.message, 'Si blocca sempre');
  });

  testWidgets('closing the window does not lose what was written', (tester) async {
    await startApp(tester);
    await tester.enterText(field, 'A metà');
    await tester.pump();
    await tester.tap(find.byKey(const Key('capture_bubble')));
    await tester.pumpAndSettle();
    expect(field, findsNothing);
    await choose(tester, find.byKey(const Key('fixed_infinity_icon')));
    expect(find.text('A metà'), findsOneWidget);
  });

  testWidgets('one can see what is sent', (tester) async {
    await startApp(tester);
    await tester.tap(find.text('Quali dati invio?'));
    await tester.pumpAndSettle();
    expect(find.text('/kitchen'), findsOneWidget);
    expect(find.text('Casa · group-1'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('with the keyboard open, field and button can both be reached', (tester) async {
    // The folded phone, the lowest there is
    await startApp(tester, size: const Size(412, 480));
    await tester.showKeyboard(field);
    tester.view.viewInsets = const FakeViewPadding(bottom: 440);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(tester.widget<EditableText>(find.descendant(of: field, matching: find.byType(EditableText))).focusNode.hasFocus, isTrue);
    await tester.enterText(field, 'Si vede?');
    await tester.pumpAndSettle();
    expect(field.hitTestable(), findsOneWidget);
    expect(tester.getRect(field).bottom, lessThanOrEqualTo(260), reason: 'above the keyboard');
    final sendInField = find.byTooltip('Invia il feedback');
    expect(sendInField.hitTestable(), findsOneWidget);
    await tester.tap(sendInField);
    await tester.pumpAndSettle();
    expect(sender.sent, hasLength(1));
  });

  testWidgets('from the bubble: the last pages of the app, and the version', (tester) async {
    phone(tester);
    AppTrail.instance.visit('/life_os');
    final native = FakeNative()
      ..install()
      ..anchor = {'onRight': true, 'height': 0.4, 'x': 704, 'y': 600}
      ..main = (_) => {'who': 'main', 'status': 'signedIn', 'userId': 'user-1', 'token': 'T'};
    native.info = {'version': '1.09.00', 'package': 'p', 'device': 'razr', 'system': 'Android 16'};
    final server = FakeServer();
    controller = CaptureController(
      session: CaptureSession(config: config),
      store: CaptureStore(),
      destinationRepository: FakeDestinations(),
      entityRepository: server.entityRepository,
      relationRepository: server.relationRepository,
      feedbackSender: sender,
      feedbackOrigin: const BubbleFeedbackOrigin(),
    );
    await tester.pumpWidget(CaptureApp(controller: controller));
    await controller.start();
    await tester.pumpAndSettle();
    await choose(tester, find.byKey(const Key('capture_bubble')));
    await tester.enterText(field, 'Dalla bolla');
    await tester.pump();
    await tester.ensureVisible(send);
    await tester.pumpAndSettle();
    await tester.tap(send);
    await tester.pumpAndSettle();

    final context = sender.sent.single.$2;
    expect(context['source'], 'bubble');
    expect((context['trail'] as List).single['place'], '/life_os');
    expect((context['app'] as Map)['version'], '1.09.00');
    expect((context['device'] as Map)['model'], 'razr');
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  test('the trail keeps the last eight, and the tab of the home page', () async {
    final trail = AppTrail();
    for (var i = 0; i < 10; i++) {
      trail.visit('/p$i');
    }
    trail.homeTab('spazio');
    trail.visit('/home');
    expect(trail.steps, hasLength(8));
    expect(trail.steps.last['place'], '/home (spazio)');
    expect((await AppTrail.stored()).last['place'], '/home (spazio)');
    await trail.clear();
    expect(await AppTrail.stored(), isEmpty);
  });

  test('details not understood are left out', () {
    expect(feedbackDetails(const {}), isEmpty);
    expect(feedbackDetails(const {'trail': 'x', 'app': 3, 'screens': 1, 'source': 'y'}), isEmpty);
  });

  group('the board', () {
    late _Board board;
    setUp(() {
      board = _Board()
        ..open.add(ReceivedFeedback(
          id: 'f1',
          sender: 'Alice · a@x.it',
          kind: FeedbackKind.problem,
          message: 'Non va',
          context: const {'source': 'app', 'path': '/kitchen'},
          createdAt: DateTime(2026, 12, 31, 10),
        ));
    });

    Future<void> show(WidgetTester tester) async {
      phone(tester);
      await tester.pumpWidget(
        MaterialApp(theme: ThemeData.dark(), home: FeedbackBoardView(board: board)),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('shows who, what and where; one resolved moves', (tester) async {
      await show(tester);
      expect(find.text('Non va'), findsOneWidget);
      expect(find.text('Alice · a@x.it'), findsOneWidget);
      await tester.tap(find.text('Dettagli'));
      await tester.pumpAndSettle();
      expect(find.text('/kitchen'), findsOneWidget);

      await tester.tap(find.text('Segna come risolta'));
      await tester.pumpAndSettle();
      expect(find.text('Nessuna segnalazione da vedere.'), findsOneWidget);
      await tester.tap(find.text('Risolte'));
      await tester.pumpAndSettle();
      expect(find.text('Non va'), findsOneWidget);
      expect(find.text('Riapri'), findsOneWidget);
    });

    testWidgets('a failure leaves it where it was', (tester) async {
      board.offline = true;
      await show(tester);
      await tester.tap(find.text('Segna come risolta'));
      await tester.pumpAndSettle();
      expect(find.text('Non va'), findsOneWidget);
      expect(find.text('Non salvato. Riprova.'), findsOneWidget);
    });

    testWidgets('nothing for other accounts', (tester) async {
      board.allowed = false;
      await show(tester);
      expect(find.text('Questa pagina è riservata.'), findsOneWidget);
      expect(find.text('Non va'), findsNothing);
    });
  });
}
