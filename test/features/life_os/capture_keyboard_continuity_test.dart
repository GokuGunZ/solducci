import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/presentation/widgets/dynamic_capture_bar.dart';
import 'package:solducci/features/life_os/presentation/widgets/entity_mention_picker.dart';

/// The keyboard must stay open while the bar changes shape under the finger.
void main() {
  final entities = [
    LifeEntity(
      id: 'entity-proj-1',
      title: 'Solducci Redesign',
      semanticRole: SemanticRole.project,
      lifecycleState: LifecycleState.active,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    ),
  ];

  const short = 'Una riga';
  const long = 'Un pensiero abbastanza lungo da andare su due righe';

  Future<void> pumpBar(WidgetTester tester, {void Function(String, List<SeedMention>)? onCapture}) {
    return tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: DynamicCaptureBar(
          availableEntities: entities,
          onCaptureWithMentions: onCapture ?? (_, __) {},
        ),
      ),
    ));
  }

  EditableTextState field(WidgetTester tester) =>
      tester.state<EditableTextState>(find.byType(EditableText));

  Future<void> type(WidgetTester tester, String text) async {
    tester.testTextInput.updateEditingValue(TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('going from one line to two keeps the same field and the keyboard', (tester) async {
    await pumpBar(tester);
    await tester.showKeyboard(find.byType(TextField));
    await type(tester, short);
    final before = field(tester);

    await type(tester, long);

    expect(find.text('Raccogli seme '), findsOneWidget, reason: 'the bar is now on two lines');
    expect(field(tester), same(before));
    expect(field(tester).widget.focusNode.hasFocus, isTrue);
    expect(tester.testTextInput.hasAnyClients, isTrue);
    expect(tester.testTextInput.isVisible, isTrue);
  });

  testWidgets('going back from two lines to one keeps the keyboard', (tester) async {
    await pumpBar(tester);
    await tester.showKeyboard(find.byType(TextField));
    await type(tester, long);
    final before = field(tester);

    await type(tester, short);

    expect(find.text('Raccogli seme '), findsNothing);
    expect(field(tester), same(before));
    expect(tester.testTextInput.hasAnyClients, isTrue);
    expect(tester.testTextInput.isVisible, isTrue);
  });

  testWidgets('choosing an @ entity keeps the keyboard', (tester) async {
    await pumpBar(tester);
    await tester.showKeyboard(find.byType(TextField));
    await type(tester, 'Idea @Sol');
    final before = field(tester);

    await tester.tap(find.descendant(
      of: find.byType(EntityMentionPicker),
      matching: find.text('Solducci Redesign'),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(field(tester), same(before));
    expect(tester.testTextInput.hasAnyClients, isTrue);
    expect(tester.testTextInput.isVisible, isTrue);
  });

  testWidgets('sending a thought with the keyboard leaves it open for the next one', (tester) async {
    final captured = <String>[];
    await pumpBar(tester, onCapture: (text, _) => captured.add(text));
    await tester.showKeyboard(find.byType(TextField));
    await type(tester, short);

    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pump();

    expect(captured, [short]);
    expect(field(tester).widget.controller.text, isEmpty);
    expect(field(tester).widget.focusNode.hasFocus, isTrue);
    expect(tester.testTextInput.isVisible, isTrue);
  });
}
