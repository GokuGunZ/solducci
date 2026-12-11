import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solducci/features/space/models/space_connection.dart';
import 'package:solducci/features/space/services/cross_space_link_service.dart';
import 'package:solducci/features/space/views/parallel_space_world_view.dart';
import 'package:solducci/features/space/widgets/linked_space_summary_cards.dart';
import 'package:solducci/features/space/widgets/space_ring_icon.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class MockCrossSpaceLinkService extends Mock implements CrossSpaceLinkService {}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://example.supabase.co',
      anonKey: 'test-anon-key-placeholder',
    );
  });

  group('Cross-Space data contracts (Track C)', () {
    test('SpaceOrigin.forTimeScenario builds Unix nested folder paths for Viaggi, Serate, Evento', () {
      final tripOrigin = SpaceOrigin.forTimeScenario(
        sourceDocumentId: 'doc-trip-1',
        scenarioType: 'trip',
        scenarioTitle: 'Lisbona',
      );
      final outingOrigin = SpaceOrigin.forTimeScenario(
        sourceDocumentId: 'doc-out-1',
        scenarioType: 'outing',
        scenarioTitle: 'Aperitivo Navigli',
      );
      final eventOrigin = SpaceOrigin.forTimeScenario(
        sourceDocumentId: 'doc-evt-1',
        scenarioType: 'event',
        scenarioTitle: 'Festa',
      );

      expect(tripOrigin.folderPath, 'Time Management/Viaggi/Lisbona');
      expect(outingOrigin.folderPath, 'Time Management/Serate/Aperitivo Navigli');
      expect(eventOrigin.folderPath, 'Time Management/Evento/Festa');
      expect(tripOrigin.pathSegments, ['Time Management', 'Viaggi', 'Lisbona']);
    });

    test('LinkedSpaceDocument.fromDocumentRow parses space_origin and detailRoute', () {
      final doc = LinkedSpaceDocument.fromDocumentRow({
        'id': 'note-42',
        'title': 'Itinerario Giorno 1',
        'description': 'Alfama e tram 28',
        'document_type': 'note',
        'updated_at': '2026-12-04T02:00:00Z',
        'metadata': {
          'space_origin': {
            'source_document_id': 'doc-trip-1',
            'source_space': 'Time Management',
            'source_category': 'Viaggi',
            'source_title': 'Lisbona',
            'virtual_path': 'Time Management > Viaggi > Lisbona',
          },
        },
      });

      expect(doc, isNotNull);
      expect(doc!.spaceType, SolducciSpaceType.notes);
      expect(doc.detailRoute, '/space/notes/detail/note-42');
      // Legacy `>` paths normalize cleanly to Unix `/` folder paths
      expect(doc.origin.folderPath, 'Time Management/Viaggi/Lisbona');
    });

    test('CrossSpaceLinkService groups by virtualPath and SpaceType', () {
      final now = DateTime.utc(2026, 12, 4);
      final origin = SpaceOrigin.forTimeScenario(
        sourceDocumentId: 'doc-1',
        scenarioType: 'trip',
        scenarioTitle: 'Lisbona',
      );
      final note = LinkedSpaceDocument(
        id: 'n1',
        title: 'Nota 1',
        spaceType: SolducciSpaceType.notes,
        origin: origin,
        updatedAt: now,
      );
      final task = LinkedSpaceDocument(
        id: 't1',
        title: 'Task 1',
        spaceType: SolducciSpaceType.tasks,
        origin: origin,
        updatedAt: now,
      );

      final byPath = CrossSpaceLinkService.groupByVirtualPath([note, task]);
      expect(byPath['Time Management/Viaggi/Lisbona']?.length, 2);

      final tree = CrossSpaceLinkService.buildNestedFolderTree([note, task]);
      expect(tree['Time Management']?['Viaggi']?['Lisbona']?.length, 2);

      final bySpace = CrossSpaceLinkService.groupBySpaceType([note, task]);
      expect(bySpace[SolducciSpaceType.notes]?.length, 1);
      expect(bySpace[SolducciSpaceType.tasks]?.length, 1);
    });
  });

  group('Cross-Space UI widgets (Track C)', () {
    testWidgets('LinkedSpaceSummaryCards hides when empty and renders dynamic cards when populated',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LinkedSpaceSummaryCards(
              linkedDocuments: const [],
              onAddForSpace: (_) {},
              onOpenDocument: (_) {},
            ),
          ),
        ),
      );
      expect(find.byKey(const Key('linked_space_card_notes')), findsNothing);

      final now = DateTime.utc(2026, 12, 4);
      final origin = SpaceOrigin.forTimeScenario(
        sourceDocumentId: 'doc-1',
        scenarioType: 'trip',
        scenarioTitle: 'Lisbona',
      );
      LinkedSpaceDocument? opened;
      final note = LinkedSpaceDocument(
        id: 'n1',
        title: 'Ristoranti consigliati',
        spaceType: SolducciSpaceType.notes,
        origin: origin,
        updatedAt: now,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LinkedSpaceSummaryCards(
              linkedDocuments: [note],
              onAddForSpace: (_) {},
              onOpenDocument: (d) => opened = d,
            ),
          ),
        ),
      );

      expect(find.byKey(const Key('linked_space_card_notes')), findsOneWidget);
      expect(find.text('Note collegate'), findsOneWidget);
      expect(find.text('Ristoranti consigliati'), findsOneWidget);

      await tester.tap(find.byKey(const Key('linked_doc_n1')));
      expect(opened?.id, 'n1');
    });

    testWidgets('SpaceRingIcon and ParallelSpaceWorldView render virtual folder tree',
        (tester) async {
      final mockService = MockCrossSpaceLinkService();
      final now = DateTime.utc(2026, 12, 4);
      final origin = SpaceOrigin.forTimeScenario(
        sourceDocumentId: 'doc-trip-1',
        scenarioType: 'trip',
        scenarioTitle: 'Lisbona',
      );
      final note = LinkedSpaceDocument(
        id: 'n1',
        title: 'Check-in volo',
        spaceType: SolducciSpaceType.notes,
        origin: origin,
        updatedAt: now,
      );

      when(() => mockService.getParallelWorldByPath(SolducciSpaceType.notes))
          .thenAnswer((_) async => {origin.virtualPath: [note]});

      await tester.pumpWidget(
        MaterialApp(
          home: ParallelSpaceWorldView(
            spaceType: SolducciSpaceType.notes,
            service: mockService,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(SpaceRingIcon), findsOneWidget);
      expect(find.text('Time Management'), findsOneWidget);
      expect(find.text('Viaggi'), findsOneWidget);
      expect(find.text('Lisbona'), findsOneWidget);
      expect(find.text('Check-in volo'), findsOneWidget);
    });
  });
}
