import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:solducci/core/markdown/widgets/advanced_markdown_viewer.dart';
import 'package:solducci/core/markdown/widgets/line_modifier_dialog.dart';

void main() {
  group('A3: Markdown style & data source dialog', () {
    testWidgets(
      'does not open LineModifierDialog on long press when no persistence callback is wired',
      (tester) async {
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: AdvancedMarkdownViewer(
                markdown: '- [ ] Voce di prova',
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.longPress(find.byType(GestureDetector).first);
        await tester.pumpAndSettle();

        expect(find.byType(LineModifierDialog), findsNothing);
      },
    );
  });
}
