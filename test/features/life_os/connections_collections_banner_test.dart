import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/domain/repositories/repositories.dart';
import 'package:solducci/features/life_os/presentation/controllers/entity_vitrine_cubit.dart';
import 'package:solducci/features/life_os/presentation/controllers/entity_vitrine_state.dart';
import 'package:solducci/features/life_os/presentation/widgets/entity_collections_section.dart';
import 'package:solducci/features/life_os/presentation/widgets/entity_connection_capture_sheet.dart';
import 'package:solducci/features/life_os/presentation/widgets/entity_connections_section.dart';
import 'package:solducci/features/life_os/presentation/widgets/entity_genealogy_hero.dart';

class _MockLifeEntityRepo extends Mock implements LifeEntityRepository {}

class _MockEntityRelationRepo extends Mock implements EntityRelationRepository {}

class _MockUserEntityOverlayRepo extends Mock
    implements UserEntityOverlayRepository {}

void main() {
  setUpAll(() {
    registerFallbackValue(
      LifeEntity(
        id: 'fallback',
        userId: 'u1',
        title: 'fallback',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ),
    );
    registerFallbackValue(
      EntityRelation(
        id: 'rel-fallback',
        userId: 'u1',
        sourceId: 'e1',
        targetType: TargetType.entity,
        targetId: 'e2',
        relationType: RelationType.relatesTo,
        createdAt: DateTime(2026),
      ),
    );
  });

  final now = DateTime(2026, 12, 16);

  LifeEntity makeEntity(
    String id,
    String title, {
    SemanticRole role = SemanticRole.project,
    String? groupId,
  }) =>
      LifeEntity(
        id: id,
        userId: 'u1',
        groupId: groupId,
        title: title,
        semanticRole: role,
        createdAt: now,
        updatedAt: now,
      );

  group('EntityConnectionsPropertyRow', () {
    testWidgets('is hidden when connections is empty', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: EntityConnectionsPropertyRow(connections: []),
          ),
        ),
      );
      expect(find.text('Connections'), findsNothing);
    });

    testWidgets('shows connections and property_label badge when present',
        (tester) async {
      final target = makeEntity('e2', 'Design System', role: SemanticRole.concept);
      final item = ConnectedEntityItem(
        entity: target,
        relation: EntityRelation(
          id: 'r1',
          userId: 'u1',
          sourceId: 'e1',
          targetType: TargetType.entity,
          targetId: 'e2',
          relationType: RelationType.relatesTo,
          metadata: const {'property_label': 'Risorse'},
          createdAt: now,
        ),
        isOutgoing: true,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: EntityConnectionsPropertyRow(connections: [item]),
          ),
        ),
      );
      expect(find.text('Connections'), findsOneWidget);
      expect(find.text('Design System'), findsOneWidget);
      expect(find.text('Risorse'), findsOneWidget);
    });
  });

  group('EntityCollectionsSection', () {
    testWidgets('renders grouped collection card and triggers onAddToCollection',
        (tester) async {
      final idea = makeEntity('i1', 'App offline', role: SemanticRole.idea);
      final item = ConnectedEntityItem(
        entity: idea,
        relation: EntityRelation(
          id: 'r2',
          userId: 'u1',
          sourceId: 'p1',
          targetType: TargetType.entity,
          targetId: 'i1',
          relationType: RelationType.relatesTo,
          metadata: const {
            'property_key': 'ideas',
            'property_label': 'Idee',
            'is_collection': true,
            'target_role': 'idea',
          },
          createdAt: now,
        ),
        isOutgoing: true,
      );

      String? triggeredOption;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: EntityCollectionsSection(
              connections: [item],
              roleTemplates: RolePropertyPacks.getSuggestionsForRole(SemanticRole.project),
              onAddToCollection: (opt) => triggeredOption = opt,
            ),
          ),
        ),
      );

      expect(find.byKey(const Key('collection_card_ideas')), findsOneWidget);
      expect(find.text('Idee'), findsOneWidget);
      expect(find.text('App offline'), findsOneWidget);

      await tester.tap(find.text('Aggiungi'));
      await tester.pump();
      expect(triggeredOption, 'prop:ideas');
    });
  });

  group('EntityCurrentAndChildrenHeroSection', () {
    testWidgets('shows semicircle add-connection button and invokes callback',
        (tester) async {
      var tapped = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: EntityCurrentAndChildrenHeroSection(
              currentEntity: makeEntity('p1', 'Solducci'),
              parents: const [],
              children: const [],
              onTapCurrentEntity: () {},
              onAddConnection: () => tapped = true,
            ),
          ),
        ),
      );

      final btn = find.byKey(const Key('hero_add_connection_btn'));
      expect(btn, findsOneWidget);
      await tester.tap(btn);
      await tester.pump();
      expect(tapped, isTrue);
    });

    testWidgets('triggers 3D sibling carousel on parent arrow tap and parent chip long press',
        (tester) async {
      final parent = makeEntity('p0', 'Parent Project');
      final current = makeEntity('c1', 'Child One', role: SemanticRole.idea);
      final sibling2 = makeEntity('c2', 'Child Two', role: SemanticRole.idea);
      final parentItem = ConnectedEntityItem(
        entity: parent,
        relation: EntityRelation(
          id: 'rel-p',
          userId: 'u1',
          sourceId: 'c1',
          targetType: TargetType.entity,
          targetId: 'p0',
          relationType: RelationType.partOf,
          createdAt: now,
        ),
        isOutgoing: true,
      );

      bool active = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => EntityGenealogyHeroColumn(
                currentEntity: current,
                parents: [parentItem],
                children: const [],
                onTapCurrentEntity: () {},
                onLongPressParent: () => setState(() => active = !active),
                siblings: [current, sibling2],
                isSiblingCarouselActive: active,
                onToggleSiblingCarousel: () => setState(() => active = !active),
              ),
            ),
          ),
        ),
      );

      expect(find.byKey(const Key('sibling_3d_carousel')), findsNothing);

      // 1. Tap parent downward arrow -> activates 3D carousel
      await tester.tap(find.byKey(const Key('parent_arrow_carousel_trigger')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('sibling_3d_carousel')), findsOneWidget);
      expect(find.byKey(const Key('carousel_sibling_c2')), findsOneWidget);

      // 2. Long-press parent chip -> toggles it back off
      await tester.longPress(find.text('Parent Project'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('sibling_3d_carousel')), findsNothing);
    });
  });

  group('EntityConnectionCaptureSheet', () {
    testWidgets('lets user pick nature collection type and create connected entity',
        (tester) async {
      final project = makeEntity('p1', 'Solducci');
      ConnectionCaptureResult? result;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () async {
                  result = await EntityConnectionCaptureSheet.show(
                    ctx,
                    parentEntity: project,
                    candidateEntities: const [],
                    roleTemplates:
                        RolePropertyPacks.getSuggestionsForRole(SemanticRole.project),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      // Open type picker from pill
      await tester.tap(find.byKey(const Key('connection_type_pill')));
      await tester.pumpAndSettle();

      // Select "Idee" collection option
      await tester.tap(find.byKey(const Key('connection_option_prop:ideas')));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('connection_capture_input')),
        'Nuova idea lampo',
      );
      await tester.pump();

      await tester.tap(find.byKey(const Key('create_and_connect_btn')));
      await tester.pumpAndSettle();

      expect(result, isNotNull);
      expect(result!.newTitle, 'Nuova idea lampo');
      expect(result!.newRole, SemanticRole.idea);
      expect(result!.option.isCollection, isTrue);
      expect(result!.option.metadata['property_key'], 'ideas');
    });
  });

  group('EntityVitrineCubit.createAndConnectEntity context inheritance', () {
    Future<LifeEntity?> runCreate({String? parentGroupId}) async {
      final entityRepo = _MockLifeEntityRepo();
      final relationRepo = _MockEntityRelationRepo();
      final overlayRepo = _MockUserEntityOverlayRepo();
      final parent = makeEntity('p1', 'Parent', groupId: parentGroupId);

      LifeEntity? createdArg;
      when(() => entityRepo.getEntityById('p1')).thenAnswer((_) async => parent);
      when(() => relationRepo.getRelationsForSource('p1'))
          .thenAnswer((_) async => []);
      when(() => relationRepo.getRelationsForTarget('p1', TargetType.entity))
          .thenAnswer((_) async => []);
      when(() => overlayRepo.getOverlay('p1')).thenAnswer((_) async => null);
      when(() => entityRepo.createEntity(any())).thenAnswer((inv) async {
        createdArg = inv.positionalArguments.first as LifeEntity;
        return createdArg!;
      });
      when(() => relationRepo.createRelation(any()))
          .thenAnswer((inv) async => inv.positionalArguments.first as EntityRelation);

      final cubit = EntityVitrineCubit(
        entityId: 'p1',
        entityRepository: entityRepo,
        relationRepository: relationRepo,
        overlayRepository: overlayRepo,
        initialEntity: parent,
      );
      await cubit.createAndConnectEntity(
        title: 'Nuovo figlio',
        role: SemanticRole.idea,
      );
      await cubit.close();
      return createdArg;
    }

    test('inherits groupId from group parent entity', () async {
      final created = await runCreate(parentGroupId: 'grp-123');
      expect(created, isNotNull);
      expect(created!.groupId, 'grp-123');
      expect(created.isPersonal, isFalse);
    });

    test('stays personal (groupId null) from personal parent entity', () async {
      final created = await runCreate(parentGroupId: null);
      expect(created, isNotNull);
      expect(created!.groupId, isNull);
      expect(created.isPersonal, isTrue);
    });
  });
}
