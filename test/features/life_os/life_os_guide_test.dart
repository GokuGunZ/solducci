import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:solducci/features/life_os/domain/capture/capture_plan.dart';
import 'package:solducci/features/life_os/domain/capture/capture_reader.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/presentation/widgets/capture_symbol_bar.dart';
import 'package:solducci/features/life_os/presentation/widgets/dynamic_capture_bar.dart';
import 'package:solducci/features/life_os/presentation/widgets/keyboard_dock.dart';
import 'package:solducci/features/life_os/presentation/widgets/life_os_guide.dart';
import 'package:solducci/features/life_os/presentation/widgets/life_os_symbol.dart';

void main() {
  final now = DateTime(2026, 12, 29);
  CapturePlan plan(String text) => CapturePlan.of(CaptureReader.read(text), now: now);
  String written(String title) =>
      LifeOsGuide.structure.firstWhere((l) => l.title == title).written;

  group('what the guide says is what the reader does:', () {
    test('the example of each symbol', () {
      String example(LifeOsSymbol s) => s.example;
      final head = CaptureReader.read([
        for (final s in [
          LifeOsSymbol.link,
          LifeOsSymbol.collection,
          LifeOsSymbol.nature,
          LifeOsSymbol.posture,
          LifeOsSymbol.progress,
          LifeOsSymbol.date,
          LifeOsSymbol.property,
        ])
          example(s),
        'T',
        for (final s in [
          LifeOsSymbol.question,
          LifeOsSymbol.decision,
          LifeOsSymbol.task,
          LifeOsSymbol.source,
          LifeOsSymbol.expense,
        ])
          example(s),
      ].join('\n'));
      expect(head.title, 'T');
      expect(head.owner!.name, 'Solducci');
      expect(head.collections.single.name, 'Moduli');
      expect(head.nature, SemanticRole.project);
      expect(head.posture, OperationMode.execution);
      expect(head.progress, 40);
      expect(head.entityDate, 'domani');
      expect(head.tags, hasLength(3));
      expect(head.body.map((l) => l.kind), [
        CaptureLineKind.question,
        CaptureLineKind.decision,
        CaptureLineKind.task,
        CaptureLineKind.source,
        CaptureLineKind.expense,
      ]);
      expect(LifeOsSymbol.values, hasLength(12), reason: 'a new symbol needs its check here');
    });

    test('the lines', () {
      expect(plan(written('Righe rientrate')).items,
          const [PlannedChild('Voli'), PlannedChild('Albergo')]);
      expect(plan(written('Risposta')).items, const [
        PlannedBlock(BlockKind.question, 'Dove andiamo',
            status: BlockStatus.answered, answer: 'In Grecia'),
      ]);
      expect(plan(written('Sotto-task')).items, const [
        PlannedTask('Prenotare', subtasks: [PlannedTask('Voli')]),
      ]);
      expect(CaptureReader.readAll(written('Più semi insieme')).map((r) => r.title),
          ['Spese', 'Tempo']);
      final addition = plan(written('Aggiungere a ciò che c\'è'));
      expect(addition.isAddition, isTrue);
      expect(addition.reading.owner!.name, 'Solducci');
      final escaped = plan(written('Annullare un simbolo'));
      expect(escaped.title, '#1 in classifica');
      expect(escaped.reading.tags, isEmpty);
    });

    test('the whole example', () {
      final example = plan(LifeOsGuide.example);
      expect(example.title, 'Viaggio in Grecia');
      expect(example.reading.nature, SemanticRole.project);
      expect(example.deadline, DateTime(2027, 6, 30));
      expect(example.items, [
        const PlannedBlock(BlockKind.question, 'Quando partiamo',
            status: BlockStatus.answered, answer: 'A giugno'),
        const PlannedBlock(BlockKind.decision, 'Andiamo in traghetto'),
        PlannedTask('Prenotare',
            dueDate: DateTime(2027, 1, 1), subtasks: const [PlannedTask('Scegliere la cabina')]),
        const PlannedChild('Tappe', [PlannedChild('Atene'), PlannedChild('Creta')]),
      ]);
    });
  });

  for (final width in [320.0, 412.0, 900.0]) {
    testWidgets('every symbol, line and command is there, $width wide', (tester) async {
      tester.view
        ..physicalSize = Size(width, 6000)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: LifeOsGuide(now: now))),
      ));
      for (final s in LifeOsSymbol.values) {
        final row = find.byKey(Key('guide_${s.name}'));
        for (final text in [s.glyph, s.label, s.does]) {
          expect(find.descendant(of: row, matching: find.text(text)), findsOneWidget);
        }
      }
      for (final line in LifeOsGuide.structure) {
        expect(find.text(line.result), findsOneWidget);
      }
      for (final command in CaptureReader.commands.keys) {
        expect(find.textContaining('/$command', findRichText: true), findsWidgets);
      }
      final result = find.byKey(const Key('guide_result'));
      for (final text in ['Viaggio in Grecia', 'Risolta: A giugno', 'Scegliere la cabina', 'Creta']) {
        expect(find.descendant(of: result, matching: find.text(text)), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    });
  }

  group('from the keyboard', () {
    final guide = find.byKey(const Key('capture_guide'));
    final newLine = find.byKey(const Key('capture_new_line'));
    final symbols = find.byKey(const Key('capture_symbol_bar'));
    final container = find.byKey(const ValueKey('capture_container'));
    final sent = <String>[];

    Future<void> open(
      WidgetTester tester, {
      double height = 800,
      double keyboard = 300,
      bool atBottom = false,
    }) async {
      sent.clear();
      tester.view
        ..physicalSize = Size(400, height)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        builder: (context, child) => KeyboardDock(child: child!),
        home: Scaffold(
          body: Align(
            alignment: atBottom ? Alignment.bottomCenter : Alignment.topCenter,
            child: DynamicCaptureBar(
              onCaptureWithMentions: (text, _) async => sent.add(text),
            ),
          ),
        ),
      ));
      await tester.tap(find.byType(TextField));
      tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
      await tester.pumpAndSettle();
    }

    TextField field(WidgetTester tester) => tester.widget(find.byType(TextField));

    testWidgets('it covers neither the field, its chips nor the send button', (tester) async {
      await open(tester, atBottom: true);
      final controller = field(tester).controller!;
      for (final text in ['', '!idea Prova\n?Domanda', List.filled(40, 'riga').join('\n')]) {
        controller.text = text;
        await tester.pumpAndSettle();
        final area = tester.getRect(guide);
        expect(area.size, const Size(48, 48));
        expect(area.right, greaterThan(390));
        expect(area.bottom, tester.getRect(symbols).top);
        expect(tester.getRect(container).bottom, lessThanOrEqualTo(area.top));
      }
    });

    testWidgets('on a very small screen it is a key of the bar', (tester) async {
      await open(tester, height: 400, keyboard: 220);
      expect(find.descendant(of: symbols, matching: guide), findsOneWidget);
      await tester.tap(guide);
      await tester.pumpAndSettle();
      expect(find.byType(LifeOsGuide), findsOneWidget);
    });

    testWidgets('closing it gives back text, cursor and keyboard', (tester) async {
      await open(tester);
      field(tester).controller!.value = const TextEditingValue(
        text: 'Viaggio\n?Dove',
        selection: TextSelection(baseOffset: 2, extentOffset: 5),
      );
      await tester.pumpAndSettle();
      for (final close in ['button', 'back']) {
        await tester.tap(guide);
        await tester.pumpAndSettle();
        expect(find.byType(LifeOsGuide), findsOneWidget);
        expect(symbols, findsNothing);
        if (close == 'button') {
          await tester.tap(find.byKey(const Key('life_os_guide_close')));
        } else {
          await tester.binding.handlePopRoute();
        }
        await tester.pumpAndSettle();
        expect(find.byType(LifeOsGuide), findsNothing);
        expect(field(tester).controller!.text, 'Viaggio\n?Dove');
        expect(field(tester).controller!.selection,
            const TextSelection(baseOffset: 2, extentOffset: 5));
        expect(field(tester).focusNode!.hasFocus, isTrue);
        expect(tester.testTextInput.isVisible, isTrue);
        expect(symbols, findsOneWidget);
      }
      expect(sent, isEmpty);
    });

    testWidgets('↵ breaks the line where the cursor is, and typing goes on', (tester) async {
      await open(tester);
      final controller = field(tester).controller!;
      controller.value = const TextEditingValue(
        text: 'UnoDue',
        selection: TextSelection.collapsed(offset: 3),
      );
      await tester.pumpAndSettle();
      await tester.tap(newLine);
      await tester.pumpAndSettle();
      expect(controller.text, 'Uno\nDue');
      expect(controller.selection, const TextSelection.collapsed(offset: 4));
      expect(field(tester).maxLines, isNull);
      expect(field(tester).focusNode!.hasFocus, isTrue);
      expect(tester.testTextInput.isVisible, isTrue);
      expect(sent, isEmpty);

      tester.testTextInput.updateEditingValue(const TextEditingValue(
        text: 'Uno\nXDue',
        selection: TextSelection.collapsed(offset: 5),
      ));
      await tester.pump();
      expect(controller.text, 'Uno\nXDue');

      await tester.testTextInput.receiveAction(TextInputAction.send);
      await tester.pumpAndSettle();
      expect(sent, ['Uno\nXDue']);
    });

    testWidgets('Tab indents where the cursor is, and typing goes on', (tester) async {
      await open(tester);
      final controller = field(tester).controller!;
      controller.value = const TextEditingValue(
        text: 'Uno\nDue',
        selection: TextSelection.collapsed(offset: 5),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('capture_indent')));
      await tester.pumpAndSettle();
      expect(controller.text, 'Uno\n  Due');
      expect(controller.selection, const TextSelection.collapsed(offset: 7));
      expect(field(tester).focusNode!.hasFocus, isTrue);
      expect(tester.testTextInput.isVisible, isTrue);
      expect(sent, isEmpty);
    });

    for (final width in [360.0, 390.0, 412.0]) {
      testWidgets('closed phone, $width wide: a symbol cut in half says there is more',
          (tester) async {
        await open(tester);
        tester.view.physicalSize = Size(width, 800);
        await tester.pumpAndSettle();
        final edge = tester.getRect(find.byKey(const Key('capture_symbols_scroll'))).right;
        Rect key(CaptureSymbol s) => tester.getRect(find.byKey(Key('capture_symbol_${s.symbol}')));
        final cut = CaptureSymbols.all.map(key).where((r) => r.left < edge && r.right > edge);
        expect(cut, hasLength(1));
        expect(edge - cut.single.left, inInclusiveRange(12, 32));
        expect(CaptureSymbols.all.map(key).where((r) => r.right <= edge).length,
            greaterThanOrEqualTo(5));

        await tester.drag(find.byKey(const Key('capture_symbol_#')), const Offset(-300, 0));
        await tester.pumpAndSettle();
        expect(key(CaptureSymbols.all.last).right, lessThanOrEqualTo(edge));
        await tester.tap(find.byKey(const Key('capture_symbol_^')));
        expect(field(tester).controller!.text, '^');
      });
    }

    testWidgets('↵ stays put while the symbols scroll', (tester) async {
      await open(tester);
      final before = tester.getRect(newLine);
      expect(before.size.shortestSide, greaterThanOrEqualTo(47));
      await tester.drag(find.byKey(const Key('capture_symbol_#')), const Offset(-200, 0));
      await tester.pumpAndSettle();
      expect(tester.getRect(newLine), before);
      expect(before.right, lessThanOrEqualTo(400));
    });
  });

  group('indent', () {
    TextEditingValue at(String text, int base, [int? extent]) => TextEditingValue(
          text: text,
          selection: TextSelection(baseOffset: base, extentOffset: extent ?? base),
        );

    test('the line of the cursor, at its start, middle and end', () {
      expect(CaptureSymbols.indent(at('A\nBcd\nE', 2)), at('A\n  Bcd\nE', 4));
      expect(CaptureSymbols.indent(at('A\nBcd\nE', 3)), at('A\n  Bcd\nE', 5));
      expect(CaptureSymbols.indent(at('A\nBcd\nE', 5)), at('A\n  Bcd\nE', 7));
      expect(CaptureSymbols.indent(at('A', 0)), at('  A', 2));
      expect(CaptureSymbols.indent(at('  A', 3)), at('    A', 5));
      expect(CaptureSymbols.indent(at('A\n', 2)), at('A\n  ', 4));
      expect(CaptureSymbols.indent(TextEditingValue.empty), at('  ', 2));
      expect(CaptureSymbols.indent(const TextEditingValue(text: 'A\nB')), at('A\n  B', 5));
    });

    test('every line selected, in either direction', () {
      expect(CaptureSymbols.indent(at('Ab\nCd\nEf', 1, 4)), at('  Ab\n  Cd\nEf', 3, 8));
      expect(CaptureSymbols.indent(at('Ab\nCd\nEf', 4, 1)), at('  Ab\n  Cd\nEf', 8, 3));
      expect(CaptureSymbols.indent(at('Ab\nCd\nEf', 0, 8)), at('  Ab\n  Cd\n  Ef', 2, 14));
      expect(CaptureSymbols.indent(at('Ab\nCd', 0, 3)), at('  Ab\nCd', 2, 5),
          reason: 'nothing of the second line is selected');
    });
  });

  group('new line', () {
    TextEditingValue at(String text, int start, [int? end]) => TextEditingValue(
          text: text,
          selection: TextSelection(baseOffset: start, extentOffset: end ?? start),
        );

    test('in the middle, over a selection, without a cursor', () {
      expect(CaptureSymbols.newLine(at('abcd', 2)), at('ab\ncd', 3));
      expect(CaptureSymbols.newLine(at('abcd', 1, 3)), at('a\nd', 2));
      expect(CaptureSymbols.newLine(at('abcd', 3, 1)), at('a\nd', 2), reason: 'selected backwards');
      expect(CaptureSymbols.newLine(const TextEditingValue(text: 'ab')), at('ab\n', 3));
      expect(CaptureSymbols.newLine(TextEditingValue.empty), at('\n', 1));
    });

    test('keeps the indentation of its line', () {
      expect(CaptureSymbols.newLine(at('A\n  B', 5)), at('A\n  B\n  ', 8));
      expect(CaptureSymbols.newLine(at('A\n\tB', 4)), at('A\n\tB\n\t', 6));
      expect(CaptureSymbols.newLine(at('  A\nB', 5)), at('  A\nB\n', 6));
      expect(CaptureSymbols.newLine(at('A\n    B', 4)).text, 'A\n  \n    B',
          reason: 'only what is before the cursor');
    });
  });
}
