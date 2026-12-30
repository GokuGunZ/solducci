import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/domain/services/entity_export_formatter.dart';
import 'package:solducci/features/life_os/presentation/widgets/entity_copy_modal.dart';
import 'package:solducci/features/life_os/presentation/widgets/living_block_card.dart';

void main() {
  final now = DateTime(2026, 12, 17);

  final sampleEntity = LifeEntity(
    id: 'ent-1',
    userId: 'u1',
    title: 'Progetto Solducci',
    description: 'Descrizione di prova',
    semanticRole: SemanticRole.project,
    properties: const [
      EntityProperty(
        key: 'goal',
        label: 'Obiettivo',
        value: 'Rilascio v1.07.00',
        type: PropertyType.text,
      ),
    ],
    blocks: [
      EntityBlock(
        id: 'blk-1',
        content: 'Testo del blocco evolutivo',
        createdAt: now,
      ),
    ],
    createdAt: now,
    updatedAt: now,
  );

  group('EntityExportFormatter', () {
    test('formats JSON, YAML, Markdown, and PlainText and respects selection', () {
      final jsonStr = EntityExportFormatter.format(
        sampleEntity,
        format: EntityExportFormat.json,
        selection: const EntityExportSelection(includeSchema: true),
      );
      final decoded = jsonDecode(jsonStr) as Map<String, dynamic>;
      expect(decoded['title'], 'Progetto Solducci');
      expect(decoded['properties']['goal']['value'], 'Rilascio v1.07.00');
      expect(decoded['schema']['entity_type'], 'project');

      final yamlStr = EntityExportFormatter.format(
        sampleEntity,
        format: EntityExportFormat.yaml,
      );
      expect(yamlStr, contains('title: Progetto Solducci'));
      expect(yamlStr, contains('Obiettivo'));

      final mdStr = EntityExportFormatter.format(
        sampleEntity,
        format: EntityExportFormat.markdown,
      );
      expect(mdStr, contains('# Progetto Solducci'));
      expect(mdStr, contains('## Proprietà'));
      expect(mdStr, contains('Testo del blocco evolutivo'));

      final filteredText = EntityExportFormatter.format(
        sampleEntity,
        format: EntityExportFormat.plainText,
        selection: const EntityExportSelection(
          includeMetadata: false,
          includeProperties: false,
          includeBlocks: false,
        ),
      );
      expect(filteredText, contains('Progetto Solducci'));
      expect(filteredText, isNot(contains('Obiettivo')));
      expect(filteredText, isNot(contains('Testo del blocco evolutivo')));
    });
  });

  group('Copy UI in LifeOS', () {
    testWidgets('LivingBlockCard 3-dot menu copies block text to clipboard',
        (tester) async {
      String? copiedText;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copiedText = (call.arguments as Map)['text'] as String?;
          }
          return null;
        },
      );
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LivingBlockCard(
              block: sampleEntity.blocks.first,
              onSave: (_) async => true,
              onDelete: () {},
            ),
          ),
        ),
      );

      await tester.tap(find.byIcon(Icons.more_vert_rounded));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Copia contenuto'));
      await tester.pumpAndSettle();

      expect(copiedText, 'Testo del blocco evolutivo');
    });

    testWidgets(
        'LivingBlockCard with linkedEntity opens EntityCopyModal for elaborated entity',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LivingBlockCard(
              block: sampleEntity.blocks.first,
              linkedEntity: sampleEntity,
              onSave: (_) async => true,
              onDelete: () {},
            ),
          ),
        ),
      );

      await tester.tap(find.byIcon(Icons.more_vert_rounded));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Copia contenuto'));
      await tester.pumpAndSettle();

      expect(find.text('Copia "Progetto Solducci"'), findsOneWidget);
      expect(find.byKey(const Key('entity_copy_advanced_btn')), findsOneWidget);
    });

    testWidgets(
        'EntityCopyModal switches format, opens advanced selection, and copies',
        (tester) async {
      String? copiedText;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copiedText = (call.arguments as Map)['text'] as String?;
          }
          return null;
        },
      );
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () => EntityCopyModal.show(ctx, entity: sampleEntity),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      // Switch to YAML
      await tester.tap(find.byKey(const Key('copy_format_yaml')));
      await tester.pumpAndSettle();

      // Open advanced selection modal & enable schema
      await tester.tap(find.byKey(const Key('entity_copy_advanced_btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('entity_advanced_selection_modal')),
          findsOneWidget);

      await tester.tap(find.byKey(const Key('advanced_toggle_schema')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('entity_advanced_apply_btn')));
      await tester.pumpAndSettle();

      // Copy content
      await tester.tap(find.byKey(const Key('entity_copy_confirm_btn')));
      await tester.pumpAndSettle();

      expect(copiedText, isNotNull);
      expect(copiedText, contains('title: Progetto Solducci'));
      expect(copiedText, contains('schema:'));
    });
  });
}
