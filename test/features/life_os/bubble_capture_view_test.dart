import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/external_capture/capture_app.dart';
import 'package:solducci/features/life_os/external_capture/capture_controller.dart';
import 'package:solducci/features/life_os/external_capture/capture_modes.dart';
import 'package:solducci/features/life_os/external_capture/capture_session.dart';
import 'package:solducci/features/life_os/external_capture/capture_store.dart';
import 'package:solducci/features/life_os/external_capture/capture_week.dart';
import 'package:solducci/features/life_os/presentation/widgets/dynamic_capture_bar.dart';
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

class _Week implements CaptureWeek {
  final ids = <String>[];

  @override
  Future<List<String>> focusIds(String userId) async => List.of(ids);

  @override
  Future<void> set({required String userId, required String entityId, required bool inWeek}) async =>
      inWeek ? ids.add(entityId) : ids.remove(entityId);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeNative native;
  late FakeServer server;
  late _Week week;

  final bubble = find.byKey(const Key('capture_bubble'));
  final bar = find.byType(DynamicCaptureBar);
  final wheel = find.byKey(const Key('capture_mode_wheel'));
  final container = find.byKey(const ValueKey('capture_container'));

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    native = FakeNative()
      ..install()
      ..main =
          (_) => {'who': 'main', 'status': 'signedIn', 'userId': 'user-1', 'token': 'T'};
    server = FakeServer();
    week = _Week();
  });

  /// A phone 800 tall with the icon at [x], [y].
  Future<CaptureController> open(
    WidgetTester tester, {
    double x = 352,
    double y = 300,
    double width = 400,
    bool settle = true,
  }) async {
    tester.view
      ..physicalSize = Size(width * 2, 1600)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    native.anchor = {'onRight': x > 200, 'height': y / 752, 'x': (x * 2).round(), 'y': (y * 2).round()};
    final controller = CaptureController(
      session: CaptureSession(config: config),
      store: CaptureStore(),
      destinationRepository: FakeDestinations(),
      entityRepository: _ListingEntities(server),
      relationRepository: server.relationRepository,
      week: week,
    );
    await tester.pumpWidget(CaptureApp(controller: controller));
    await controller.start();
    await tester.pump();
    if (settle) await tester.pumpAndSettle();
    return controller;
  }

  Future<TestGesture> hold(WidgetTester tester) async {
    final gesture = await tester.startGesture(tester.getCenter(bubble));
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 300));
    return gesture;
  }

  /// Holds the icon and turns the wheel to [mode] in the same gesture.
  Future<void> choose(WidgetTester tester, CaptureMode mode) async {
    final gesture = await hold(tester);
    await gesture.moveBy(Offset(0, -60.0 * mode.index));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
  }

  testWidgets('the bar slides out of the icon, which never moves', (tester) async {
    await open(tester, settle: false);
    expect(tester.getTopLeft(bubble), const Offset(352, 300));
    final hiddenAt = tester.getTopLeft(container).dx;
    expect(hiddenAt, greaterThanOrEqualTo(376), reason: 'behind the middle of the icon');

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final halfway = tester.getTopLeft(container).dx;
    expect(halfway, inExclusiveRange(12, hiddenAt));
    expect(tester.getTopLeft(bubble), const Offset(352, 300));

    await tester.pumpAndSettle();
    expect(tester.getRect(container), const Rect.fromLTRB(12, 300, 344, 348));
    expect(tester.getTopLeft(bubble), const Offset(352, 300));
    expect(native.calls, contains('bubbleTaken'));
    expect(
      find.descendant(of: bar, matching: find.byIcon(Icons.all_inclusive_rounded)),
      findsNothing,
    );
  });

  testWidgets('"(Life OS)" in the label opens the app', (tester) async {
    await open(tester);
    expect(find.text('Cattura '), findsOneWidget);
    expect(find.text('(Life OS)'), findsOneWidget);
    expect(find.text('Cattura LifeOS'), findsNothing);

    await tester.tap(find.byKey(const Key('open_app_link')));
    await tester.pumpAndSettle();
    expect(native.calls, contains('openApp'));
  });

  testWidgets('on the left side everything is mirrored', (tester) async {
    await open(tester, x: 0);
    expect(tester.getRect(container), const Rect.fromLTRB(56, 300, 388, 348));
  });

  testWidgets('the keyboard never covers the bar, and the icon follows', (tester) async {
    await open(tester, y: 700);
    tester.view.viewInsets = const FakeViewPadding(bottom: 600); // 300 logical
    await tester.pumpAndSettle();
    expect(tester.getRect(container).bottom, lessThanOrEqualTo(500));
    final symbols = tester.getRect(find.byKey(const Key('capture_symbol_bar')));
    expect(symbols, const Rect.fromLTRB(0, 452, 400, 500), reason: 'on the edge of the keyboard');
    expect(tester.getRect(container).bottom, lessThanOrEqualTo(symbols.top));
    expect(tester.getTopLeft(bubble).dy, tester.getTopLeft(container).dy);
  });

  for (final width in [400.0, 720.0]) {
    for (final (x, y) in [(width - 48, 700.0), (0.0, 700.0), (width - 48, 60.0)]) {
      testWidgets('the guide covers nothing and gives the text back ($width wide, icon at $x, $y)',
          (tester) async {
        await open(tester, x: x, y: y, width: width);
        tester.view.viewInsets = const FakeViewPadding(bottom: 600);
        await tester.pumpAndSettle();
        final guide = find.byKey(const Key('capture_guide'));
        final field = find.descendant(of: container, matching: find.byType(TextField));
        for (final text in ['', 'Viaggio\n?Dove\n[ ] Voli', List.filled(30, 'riga').join('\n')]) {
          tester.widget<TextField>(field).controller!.text = text;
          await tester.pumpAndSettle();
          final area = tester.getRect(guide);
          expect(area.size, const Size(48, 48));
          expect(tester.getRect(container).overlaps(area), isFalse);
          expect(tester.getRect(bubble).overlaps(area), isFalse);
          final feedback = find.byKey(const Key('capture_feedback'));
          if (y > 600 && feedback.evaluate().isNotEmpty) {
            expect(tester.getRect(feedback).overlaps(area), isFalse);
          }
        }

        tester.widget<TextField>(field).controller!.text = 'Viaggio';
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('capture_new_line')));
        await tester.pumpAndSettle();
        await tester.tap(guide);
        await tester.pumpAndSettle();
        expect(find.byType(LifeOsGuide), findsOneWidget);
        await tester.tap(find.byKey(const Key('life_os_guide_close')));
        await tester.pumpAndSettle();
        expect(find.byType(LifeOsGuide), findsNothing);
        expect(tester.widget<TextField>(field).controller!.text, 'Viaggio\n');
        expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue);
        expect(native.calls, isNot(contains('close')));
      });
    }
  }

  testWidgets('dragging the icon moves the bar too, and is remembered', (tester) async {
    await open(tester);
    await tester.drag(bubble, const Offset(0, 120));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(bubble).dy, greaterThan(380));
    expect(tester.getTopLeft(container).dy, moreOrLessEquals(tester.getTopLeft(bubble).dy));
    expect(native.calls, contains('moveBubble'));
    expect(native.calls, isNot(contains('close')));
  });

  testWidgets('tapping the icon again closes, after the way back', (tester) async {
    await open(tester);
    await tester.enterText(find.byType(TextField), 'A metà');
    await tester.tap(bubble);
    await tester.pump(const Duration(milliseconds: 100));
    expect(native.calls, isNot(contains('close')));
    await tester.pumpAndSettle();
    expect(native.calls, contains('close'));
    expect((await CaptureStore().load('user-1')).draft?.text, 'A metà');
  });

  testWidgets('a double tap does not close what it has just opened', (tester) async {
    await open(tester, settle: false);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(bubble);
    await tester.pumpAndSettle();
    expect(native.calls, isNot(contains('close')));
  });

  testWidgets('holding the icon opens a wheel that follows the finger', (tester) async {
    await open(tester);
    final gesture = await hold(tester);
    expect(wheel, findsOneWidget);
    expect(find.text(CaptureMode.capture.purpose), findsOneWidget);

    double opacityOf(CaptureMode mode) => tester
        .widget<Opacity>(find
            .ancestor(of: find.text(mode.purpose), matching: find.byType(Opacity))
            .first)
        .opacity;
    final before = opacityOf(CaptureMode.capture);
    await gesture.moveBy(const Offset(0, -20));
    await tester.pump();
    expect(opacityOf(CaptureMode.capture), inExclusiveRange(0, before));
    await gesture.moveBy(const Offset(0, -25));
    await tester.pump();
    expect(opacityOf(CaptureMode.recent), inExclusiveRange(0, 1));

    await gesture.moveBy(const Offset(0, -15));
    await tester.pump();
    expect(find.text(CaptureMode.capture.purpose), findsNothing);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.text(CaptureMode.recent.purpose), findsOneWidget);
    expect(native.calls, isNot(contains('close')));
  });

  testWidgets('let go without turning, the wheel stays and can be tapped', (tester) async {
    await open(tester);
    await (await hold(tester)).up();
    await tester.pumpAndSettle();
    await tester.drag(wheel, const Offset(0, -80));
    await tester.pumpAndSettle();
    await tester.tap(bubble);
    await tester.pumpAndSettle();
    expect(find.text(CaptureMode.recent.purpose), findsOneWidget);
    expect(native.calls, isNot(contains('close')));
  });

  testWidgets('every mode explains itself', (tester) async {
    await open(tester);
    for (final mode in CaptureMode.values.skip(1)) {
      await choose(tester, mode);
      expect(find.text(mode.purpose), findsOneWidget, reason: mode.name);
      expect(find.text(mode.explanation), findsOneWidget, reason: mode.name);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }
    expect(native.calls, isNot(contains('close')));
  });

  testWidgets('what was being written survives a look at another mode', (tester) async {
    await open(tester);
    await tester.enterText(find.byType(TextField), 'A metà');
    await choose(tester, CaptureMode.week);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('A metà').hitTestable(), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).focusNode!.hasFocus, isTrue);
  });

  testWidgets('recents: newest first; a tap opens it in the flow, to write under it',
      (tester) async {
    server.entities['old'] = entity('old', title: 'Vecchio')
        .copyWith(updatedAt: DateTime(2026, 1, 1), semanticRole: SemanticRole.project);
    server.entities['new'] = entity('new', title: 'Nuovo')
        .copyWith(updatedAt: DateTime(2026, 5, 1));
    server.entities['inside'] = entity('inside', title: 'Già dentro');
    server.relations.add(EntityRelation(
      id: 'r0',
      userId: 'user-1',
      sourceId: 'inside',
      targetType: TargetType.entity,
      targetId: 'old',
      relationType: RelationType.partOf,
      createdAt: DateTime(2026),
    ));
    // Room for the row of the flow, whose test font is wider than the real one
    await open(tester, width: 600, x: 552);
    await choose(tester, CaptureMode.recent);
    expect(
      tester.getTopLeft(find.text('Nuovo')).dy,
      lessThan(tester.getTopLeft(find.text('Vecchio')).dy),
    );

    await tester.tap(find.text('Vecchio').hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('Flusso · Progetto'), findsOneWidget);
    expect(find.text('Progetto', findRichText: true), findsOneWidget);
    expect(find.text('Già dentro'), findsOneWidget, reason: 'what it already holds');

    await tester.enterText(find.byType(TextField).last, 'Dettaglio');
    await tester.tap(find.byIcon(Icons.arrow_upward_rounded).last);
    await tester.pumpAndSettle();
    final added = server.entities.values.singleWhere((e) => e.title == 'Dettaglio');
    expect(
      server.relations.where((r) => r.sourceId == added.id).single.targetId,
      'old',
    );
    expect(server.entities['old']!.blocks.single.linkedEntityId, added.id);

    // Back goes to the list it came from
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text(CaptureMode.recent.purpose), findsOneWidget);
    await tester.tap(find.byTooltip('Apri "Nuovo" nell\'app'));
    await tester.pumpAndSettle();
    expect(native.calls, contains('openEntity'));
  });

  testWidgets('favorites: a tap opens it in the flow too', (tester) async {
    server.entities['b'] = entity('b', title: 'Amato').copyWith(isFavorite: true);
    await open(tester, width: 600, x: 552);
    await choose(tester, CaptureMode.favorites);
    await tester.tap(find.text('Amato').hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('Flusso del Seme'), findsOneWidget);
    expect(find.text('Amato'), findsOneWidget);
  });

  testWidgets('raccolta: a few seeds, the oldest first, and they can rest', (tester) async {
    for (var i = 1; i <= 4; i++) {
      server.entities['s$i'] =
          entity('s$i', title: 'Seme $i').copyWith(updatedAt: DateTime(2026, i, 1));
    }
    await open(tester);
    await choose(tester, CaptureMode.review);
    expect(find.text('Seme 1'), findsOneWidget);
    expect(find.text('Seme 3'), findsOneWidget);
    expect(find.text('Seme 4'), findsNothing, reason: 'never a backlog');

    await tester.tap(find.byTooltip('Lascia riposare "Seme 1"'));
    await tester.pumpAndSettle();
    expect(server.entities['s1']!.lifecycleState, LifecycleState.paused);
    expect(find.text('Seme 1'), findsNothing);
    expect(find.text('Seme 4'), findsOneWidget);
  });

  testWidgets('riprendi da qui: a note left on a project', (tester) async {
    server.entities['p'] = entity('p', title: 'Casa')
        .copyWith(semanticRole: SemanticRole.project, customMetadata: {'other': 1});
    await open(tester);
    await choose(tester, CaptureMode.resume);
    expect(find.text('Nessun segno'), findsOneWidget);
    await tester.tap(find.text('Casa').hitTestable());
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('resume_note_field')), 'Manca il preventivo');
    await tester.tap(find.text('Lascia il segno'));
    await tester.pumpAndSettle();

    final metadata = server.entities['p']!.customMetadata;
    expect(ResumeNote.readFrom(metadata)!.text, 'Manca il preventivo');
    expect(ResumeNote.readFrom(metadata)!.by, 'user-1');
    expect(metadata['other'], 1);
    expect(find.text('“Manca il preventivo”'), findsOneWidget);
  });

  testWidgets('riprendi da qui: the symbols of a note go on the project, the old ones stay text',
      (tester) async {
    server.entities['p'] = entity('p', title: 'Casa').copyWith(
      semanticRole: SemanticRole.project,
      customMetadata: ResumeNote.writeInto(const {}, ResumeNote('Visto #Alta', DateTime(2026), 'x')),
    );
    await open(tester);
    await choose(tester, CaptureMode.resume);
    Future<void> openNote() async {
      await tester.tap(find.text('Casa').hitTestable());
      await tester.pumpAndSettle();
    }

    await openNote();
    server.log.clear();
    await tester.tap(find.text('Lascia il segno'));
    await tester.pumpAndSettle();
    expect(server.log, isEmpty);

    await openNote();
    await tester.enterText(find.byKey(const Key('resume_note_field')), 'Visto #Alta\n? Quanto costa');
    await tester.tap(find.text('Lascia il segno'));
    await tester.pumpAndSettle();
    final saved = server.entities['p']!;
    expect(ResumeNote.readFrom(saved.customMetadata)!.text, 'Visto #Alta');
    expect(saved.blocks.single.content, 'Quanto costa');
    expect(saved.properties, isEmpty);
  });

  testWidgets('settimana: the chosen focuses, and a new one', (tester) async {
    server.entities['p'] = entity('p', title: 'Casa').copyWith(semanticRole: SemanticRole.project);
    server.entities['q'] = entity('q', title: 'Corsa').copyWith(semanticRole: SemanticRole.practice);
    week.ids.add('p');
    await open(tester);
    await choose(tester, CaptureMode.week);
    expect(find.text('Casa'), findsOneWidget);
    expect(find.text('Corsa'), findsNothing);

    await tester.tap(find.text('Aggiungi un fuoco'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Corsa').hitTestable());
    await tester.pumpAndSettle();
    expect(week.ids, ['p', 'q']);
    expect(find.text('Corsa'), findsOneWidget);

    await tester.tap(find.byTooltip('Togli "Casa" dai fuochi'));
    await tester.pumpAndSettle();
    expect(week.ids, ['q']);
  });

  testWidgets('favorites: only those, or how to have some', (tester) async {
    await open(tester);
    await choose(tester, CaptureMode.favorites);
    expect(find.textContaining('Nessun preferito'), findsOneWidget);

    server.entities['a'] = entity('a', title: 'Comune');
    server.entities['b'] = entity('b', title: 'Amato').copyWith(isFavorite: true);
    await tester.pumpWidget(const SizedBox());
    await open(tester);
    await choose(tester, CaptureMode.favorites);
    expect(find.text('Amato'), findsOneWidget);
    expect(find.text('Comune'), findsNothing);
  });

  testWidgets('after sending, the icon stays beside the composer of the flow', (tester) async {
    await open(tester);
    await tester.enterText(find.byType(TextField), 'Idea');
    await tester.tap(find.byIcon(Icons.arrow_upward_rounded).first);
    await tester.pumpAndSettle();
    expect(find.text('Flusso del Seme'), findsOneWidget);
    expect(tester.getTopLeft(bubble).dy, moreOrLessEquals(tester.getTopLeft(container).dy));
    expect(tester.getRect(container).right, lessThanOrEqualTo(344));
    await tester.tap(bubble);
    await tester.pumpAndSettle();
    expect(native.calls, contains('close'));
  });

  testWidgets('a very short screen still fits', (tester) async {
    await open(tester, y: 100);
    tester.view.physicalSize = const Size(1600, 800);
    tester.view.viewInsets = const FakeViewPadding(bottom: 440);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await (await hold(tester)).up();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
