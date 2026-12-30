import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/external_capture/capture_controller.dart';
import 'package:solducci/features/life_os/external_capture/capture_modes.dart';
import 'package:solducci/features/life_os/external_capture/capture_session.dart';
import 'package:solducci/features/life_os/external_capture/capture_store.dart';
import 'package:solducci/features/life_os/external_capture/fixed_infinity.dart';
import 'package:solducci/features/life_os/presentation/widgets/dynamic_capture_bar.dart';
import 'package:solducci/features/life_os/presentation/widgets/keyboard_dock.dart';
import 'package:solducci/features/life_os/presentation/widgets/life_os_guide.dart';

import 'external_capture_fakes.dart';
import 'seed_capture_fakes.dart';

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
      server.entities.values.toList();
}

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
  late FakeServer server;
  late AppCaptureBridge bridge;
  late CaptureController controller;
  late ValueNotifier<String> path;
  late List<String> opened;

  final rest = find.byKey(const Key('fixed_infinity'));
  final field = find.byKey(const Key('fixed_infinity_field'));
  final icon = find.byKey(const Key('fixed_infinity_icon'));
  final page = find.byKey(const Key('page'));
  final bar = find.byType(DynamicCaptureBar);
  final wheel = find.byKey(const Key('capture_mode_wheel'));

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    server = FakeServer();
    bridge = AppCaptureBridge();
    path = ValueNotifier('/home');
    opened = [];
  });

  /// A phone 400 × 800, its system bar 24 tall.
  Future<void> start(WidgetTester tester, {Size size = const Size(400, 800)}) async {
    tester.view
      ..physicalSize = size * 2
      ..devicePixelRatio = 2
      ..padding = const FakeViewPadding(bottom: 48);
    addTearDown(tester.view.reset);
    // Here, not in setUp: its futures must belong to the test's clock
    controller = CaptureController(
      session: _User(),
      store: CaptureStore.app(),
      destinationRepository: FakeDestinations(),
      entityRepository: _ListingEntities(server),
      relationRepository: server.relationRepository,
      bridge: bridge,
    );
    final navigatorKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(
      navigatorKey: navigatorKey,
      builder: (context, child) => KeyboardDock(
        child: FixedInfinityFrame(
          navigatorKey: navigatorKey,
          routeChanges: path,
          currentPath: () => path.value,
          controller: () => controller,
          bridge: bridge,
          openEntity: opened.add,
          child: child!,
        ),
      ),
      home: const Scaffold(body: SizedBox.expand(key: Key('page'))),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('at rest the bar sits under every page, above the system bar', (tester) async {
    await start(tester);
    expect(tester.getRect(rest), const Rect.fromLTRB(0, 716, 400, 800));
    // Where the bubble's bar and icon are, docked on the right edge
    expect(tester.getRect(field), const Rect.fromLTRB(12, 720, 344, 768));
    expect(tester.getRect(icon), const Rect.fromLTRB(352, 720, 400, 768));
    expect(tester.getRect(page).bottom, 716, reason: 'nothing of the page under the bar');
    expect(find.text(FixedInfinityBar.hint), findsOneWidget);
    expect(bar, findsNothing, reason: 'no field, no keyboard until touched');
  });

  testWidgets('not before signing in', (tester) async {
    path.value = '/login';
    await start(tester);
    expect(rest.hitTestable(), findsNothing);
    expect(tester.getRect(page).bottom, 800);
    path.value = '/home';
    await tester.pumpAndSettle();
    expect(rest.hitTestable(), findsOneWidget);
  });

  testWidgets('a field of the page has the keyboard: the bar steps aside', (tester) async {
    await start(tester);
    tester.view.viewInsets = const FakeViewPadding(bottom: 600);
    await tester.pumpAndSettle();
    expect(rest.hitTestable(), findsNothing);
  });

  testWidgets('a tap opens the bubble\'s capture on the same spot; closing keeps the draft',
      (tester) async {
    await start(tester);
    await tester.tap(field);
    await tester.pumpAndSettle();
    expect(bar, findsOneWidget);
    expect(find.text('Cattura LifeOS'), findsOneWidget, reason: 'with its header, not a link');
    expect(tester.getTopLeft(find.byKey(const Key('capture_bubble'))), const Offset(352, 720));
    expect(tester.getRect(find.byKey(const ValueKey('capture_container'))).left, 12);
    expect(rest.hitTestable(), findsNothing);

    await tester.enterText(find.byType(TextField), 'A metà');
    await tester.tap(find.byKey(const Key('capture_bubble')));
    await tester.pumpAndSettle();
    expect(bar, findsNothing);
    expect(rest.hitTestable(), findsOneWidget);
    expect(find.text('A metà'), findsOneWidget, reason: 'the draft waits in the bar');
    expect((await CaptureStore.app().load('user-1')).draft?.text, 'A metà');
    expect((await CaptureStore().load('user-1')).draft, isNull,
        reason: 'the bubble\'s store is not touched');

    await tester.tap(field);
    await tester.pumpAndSettle();
    expect(find.descendant(of: bar, matching: find.text('A metà')), findsOneWidget);
  });

  for (final size in const [Size(400, 800), Size(720, 800), Size(412, 480)]) {
    testWidgets('the guide is over the icon, with no empty strip under the field ($size)',
        (tester) async {
      await start(tester, size: size);
      await tester.tap(field);
      await tester.pumpAndSettle();
      tester.view.viewInsets = const FakeViewPadding(bottom: 480);
      tester.view.padding = FakeViewPadding.zero;
      await tester.pumpAndSettle();

      final guide = find.byKey(const Key('capture_guide'));
      final text = tester.widget<TextField>(find.byType(TextField));
      final symbols = tester.getRect(find.byKey(const Key('capture_symbol_bar')));
      final bubble = find.byKey(const Key('capture_bubble'));
      final container = find.byKey(const ValueKey('capture_container'));
      for (final written in ['', 'Viaggio\n?Dove\n[ ] Voli', List.filled(30, 'riga').join('\n')]) {
        text.controller!.text = written;
        await tester.pumpAndSettle();
        final area = tester.getRect(guide);
        final circle = tester.getRect(bubble);
        expect(area.size, const Size(48, 48));
        expect(area.center.dx, moreOrLessEquals(circle.center.dx));
        expect(area.bottom, moreOrLessEquals(circle.top));
        expect(area.top, greaterThanOrEqualTo(0));
        // The margin the bar has under it at rest too, and nothing more
        expect(symbols.top - circle.bottom, moreOrLessEquals(8));
        expect(symbols.top - tester.getRect(container).bottom, lessThanOrEqualTo(8.5));
        expect(tester.getRect(container).overlaps(area), isFalse);
        final feedback = find.byKey(const Key('capture_feedback'));
        if (feedback.evaluate().isNotEmpty) {
          expect(tester.getRect(feedback).overlaps(area), isFalse);
        }
      }

      text.controller!.text = 'Viaggio';
      await tester.pumpAndSettle();
      await tester.tap(guide);
      await tester.pumpAndSettle();
      expect(find.byType(LifeOsGuide), findsOneWidget);
      await tester.tap(find.byKey(const Key('life_os_guide_close')));
      await tester.pumpAndSettle();
      expect(text.controller!.text, 'Viaggio');
      expect(text.focusNode!.hasFocus, isTrue);
      expect(guide.hitTestable(), findsOneWidget);
    });
  }

  testWidgets('back closes it too', (tester) async {
    await start(tester);
    await tester.tap(field);
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(bar, findsNothing);
    expect(rest.hitTestable(), findsOneWidget);
  });

  testWidgets('holding the icon and turning chooses a mode, in one gesture', (tester) async {
    await start(tester);
    final gesture = await tester.startGesture(tester.getCenter(icon));
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    // The capture opens, then its wheel turns up
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(wheel, findsOneWidget);
    await gesture.moveBy(const Offset(0, -60));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.text(CaptureMode.recent.purpose), findsOneWidget);
  });

  testWidgets('a seed sent here is stored, and the bar is empty again', (tester) async {
    await start(tester);
    await tester.tap(field);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Idea dal fondo');
    await tester.tap(find.byIcon(Icons.arrow_upward_rounded).first);
    await tester.pumpAndSettle();
    expect(server.entities.values.map((e) => e.title), contains('Idea dal fondo'));

    await tester.tap(find.byKey(const Key('capture_bubble')));
    await tester.pumpAndSettle();
    expect(bar, findsNothing);
    expect(find.text(FixedInfinityBar.hint), findsOneWidget);
  });
}
