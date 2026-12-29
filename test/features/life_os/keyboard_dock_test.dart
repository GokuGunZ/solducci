import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:solducci/features/life_os/presentation/widgets/capture_symbol_bar.dart';
import 'package:solducci/features/life_os/presentation/widgets/dynamic_capture_bar.dart';
import 'package:solducci/features/life_os/presentation/widgets/keyboard_dock.dart';

/// The symbols are part of the keyboard: on its top edge, wherever the field is.
void main() {
  final symbols = find.byKey(const Key('capture_symbol_bar'));
  final container = find.byKey(const ValueKey('capture_container'));

  /// A phone 400 × 800 with the bar at the top or at the bottom of a page.
  Future<void> open(WidgetTester tester, {bool atBottom = false}) async {
    tester.view
      ..physicalSize = const Size(800, 1600)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => KeyboardDock(child: child!),
      home: Scaffold(
        body: Column(
          mainAxisAlignment: atBottom ? MainAxisAlignment.end : MainAxisAlignment.start,
          children: [
            const DynamicCaptureBar(),
            if (!atBottom) const TextField(key: Key('other')),
          ],
        ),
      ),
    ));
  }

  Finder field() => find.descendant(of: container, matching: find.byType(TextField));

  Future<void> keyboard(WidgetTester tester, double height) async {
    tester.view.viewInsets = FakeViewPadding(bottom: height * 2);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
  }

  for (final atBottom in [false, true]) {
    testWidgets('full width on the keyboard, following it (field at bottom: $atBottom)',
        (tester) async {
      await open(tester, atBottom: atBottom);
      expect(symbols, findsNothing);
      await tester.tap(field());
      await tester.pumpAndSettle();
      expect(symbols, findsNothing, reason: 'nothing without a keyboard');

      for (final height in [300.0, 360.0, 240.0]) {
        await keyboard(tester, height);
        expect(tester.getRect(symbols), Rect.fromLTRB(0, 752 - height, 400, 800 - height));
        expect(tester.getRect(container).bottom, lessThanOrEqualTo(752 - height));
      }

      await tester.enterText(field(), '!idea Prova\n?Domanda');
      await tester.pumpAndSettle();
      final feedback = tester.getRect(find.byKey(const Key('capture_feedback')));
      expect(feedback.bottom, lessThanOrEqualTo(tester.getRect(container).top));

      await keyboard(tester, 0);
      expect(symbols, findsNothing);
    });
  }

  testWidgets('comes out with the first points of the keyboard', (tester) async {
    await open(tester);
    await tester.tap(field());
    await tester.pumpAndSettle();
    await keyboard(tester, 20);
    expect(tester.getTopLeft(symbols).dy, 760, reason: '20 of keyboard, 20 of symbols');
  });

  testWidgets('leaves when another field takes the keyboard', (tester) async {
    await open(tester);
    await tester.tap(field());
    await keyboard(tester, 300);
    expect(symbols, findsOneWidget);
    await tester.tap(find.byKey(const Key('other')));
    await tester.pumpAndSettle();
    expect(symbols, findsNothing);
  });

  testWidgets('a key writes in the field and leaves it the focus; held, it explains itself',
      (tester) async {
    await open(tester);
    await tester.tap(field());
    await keyboard(tester, 300);
    await tester.tap(find.byKey(const Key('capture_symbol_?')));
    await tester.pumpAndSettle();
    final text = tester.widget<TextField>(field());
    expect(text.controller!.text, '?');
    expect(text.focusNode!.hasFocus, isTrue);

    await tester.longPress(find.byKey(const Key('capture_symbol_=')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text(CaptureSymbols.all.firstWhere((s) => s.symbol == '=').help), findsOneWidget);
  });

  testWidgets('without a keyboard on the screen it sits at the bottom', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      await open(tester, atBottom: true);
      await tester.tap(field());
      await tester.pumpAndSettle();
      expect(tester.getRect(symbols), const Rect.fromLTRB(0, 752, 400, 800));
      expect(tester.getRect(container).bottom, lessThanOrEqualTo(752));
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('a page going away takes its symbols with it', (tester) async {
    await open(tester);
    await tester.tap(field());
    await keyboard(tester, 300);
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => KeyboardDock(child: child!),
      home: const Scaffold(key: Key('new')),
    ));
    await tester.pumpAndSettle();
    expect(symbols, findsNothing);
    expect(tester.takeException(), isNull);
  });
}
