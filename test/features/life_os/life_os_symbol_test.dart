import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/domain/services/meta_entities.dart';
import 'package:solducci/features/life_os/presentation/widgets/capture_symbol_bar.dart';
import 'package:solducci/features/life_os/presentation/widgets/life_os_role_style.dart';
import 'package:solducci/features/life_os/presentation/widgets/life_os_symbol.dart';
import 'package:solducci/features/life_os/presentation/widgets/living_block_card.dart';
import 'package:solducci/features/life_os/presentation/widgets/meta_entity_access_row.dart';

/// One identity for each symbol, the same wherever it appears.
void main() {
  /// A capture that uses the symbol.
  const written = {
    LifeOsSymbol.link: '@Solducci\nTitolo',
    LifeOsSymbol.collection: '<Moduli\nTitolo',
    LifeOsSymbol.property: 'Titolo #Urgente',
    LifeOsSymbol.nature: '!progetto\nTitolo',
    LifeOsSymbol.posture: '~esecuzione\nTitolo',
    LifeOsSymbol.question: 'Titolo\n?Come',
    LifeOsSymbol.decision: 'Titolo\n=Così',
    LifeOsSymbol.task: 'Titolo\n[ ] Fare',
    LifeOsSymbol.date: 'Titolo ^domani',
    LifeOsSymbol.source: 'Titolo\n"Un libro"',
    LifeOsSymbol.expense: 'Titolo\n\$20 cena',
    LifeOsSymbol.progress: '%40\nTitolo',
  };

  Future<void> pump(WidgetTester tester, Widget child) =>
      tester.pumpWidget(MaterialApp(home: Scaffold(body: child)));

  /// Border, glow and glyph found under [finder], all in the color of [symbol].
  void expectNeon(WidgetTester tester, Finder finder, LifeOsSymbol symbol) {
    final decorations = tester
        .widgetList<Container>(find.descendant(of: finder, matching: find.byType(Container)))
        .map((c) => c.decoration)
        .whereType<BoxDecoration>()
        .where((d) => d.boxShadow != null);
    expect(decorations, isNotEmpty, reason: '${symbol.name}: glow');
    for (final d in decorations) {
      expect(d.boxShadow!.single.color.withValues(alpha: 1), symbol.color);
      expect((d.border! as Border).top.color.withValues(alpha: 1), symbol.color);
    }
    final colors = <Color?>[];
    for (final text in tester
        .widgetList<RichText>(find.descendant(of: finder, matching: find.byType(RichText)))) {
      text.text.visitChildren((span) {
        if (span is TextSpan && (span.text?.startsWith(symbol.glyph) ?? false)) {
          colors.add(span.style?.color);
        }
        return true;
      });
    }
    expect(colors, contains(symbol.color), reason: '${symbol.name}: glyph');
  }

  test('no two symbols share a color, and all read on the dark surfaces', () {
    expect(LifeOsSymbol.values.map((s) => s.color).toSet(), hasLength(LifeOsSymbol.values.length));
    for (final s in LifeOsSymbol.values) {
      final contrast = (s.color.computeLuminance() + 0.05) /
          (const Color(0xFF18181B).computeLuminance() + 0.05);
      expect(contrast, greaterThan(3), reason: s.name);
    }
  });

  for (final symbol in LifeOsSymbol.values) {
    testWidgets('${symbol.glyph}: chip while writing', (tester) async {
      await pump(tester, CaptureFeedback(text: written[symbol]!, onEscape: (_) {}));
      expectNeon(tester, find.byType(SymbolChip), symbol);
    });
  }

  for (final key in {...CaptureSymbols.all, ...CaptureSymbols.search}) {
    testWidgets('${key.symbol}: key at rest and pressed', (tester) async {
      final symbol = LifeOsSymbol.of(key.symbol);
      await pump(tester, CaptureSymbolBar(symbols: [key], onInsert: (_) {}));
      final finder = find.byKey(Key('capture_symbol_${key.symbol}'));
      BoxDecoration look() => tester
          .widget<AnimatedContainer>(
              find.descendant(of: finder, matching: find.byType(AnimatedContainer)))
          .decoration! as BoxDecoration;
      expect(look(), symbol.neon());
      final press = await tester.press(finder);
      await tester.pump(const Duration(milliseconds: 150));
      expect(look(), symbol.neon(strong: true));
      await press.up();
      await tester.pumpAndSettle();
      expect(look(), symbol.neon());
    });
  }

  testWidgets('vitrine: the quick accesses', (tester) async {
    await pump(
      tester,
      MetaEntityAccessRow(
        summary: const MetaEntitySummary(openQuestions: 1, decisions: 1, sources: 1, openTasks: 1),
        onOpen: (_) {},
        onAdd: (_) {},
      ),
    );
    for (final kind in MetaEntityKind.values) {
      expectNeon(tester, find.byKey(Key('meta_chip_${kind.name}')), LifeOsSymbol.of(kind.symbol));
    }
  });

  testWidgets('blocks', (tester) async {
    await pump(
      tester,
      LivingBlockCard(
        block: EntityBlock(
          id: 'b',
          content: 'Come?',
          kind: BlockKind.question,
          createdAt: DateTime(2026),
        ),
        onSave: (_) async => true,
        onDelete: () {},
      ),
    );
    expectNeon(tester, find.byType(SymbolBadge), LifeOsSymbol.question);
  });

  test('collections have the color of their symbol', () {
    expect(LifeOsRoleStyle.roleColor(SemanticRole.collection), LifeOsSymbol.collection.color);
  });
}
