import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:solducci/features/life_os/data/mappers/life_entity_mapper.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/domain/repositories/repositories.dart';
import 'package:solducci/features/life_os/presentation/controllers/entity_vitrine_cubit.dart';
import 'package:solducci/features/life_os/presentation/controllers/life_os_center_cubit.dart';
import 'package:solducci/features/life_os/presentation/widgets/favorites_section.dart';
import 'package:solducci/features/life_os/presentation/widgets/recent_seeds_section.dart';

class _MockLifeEntityRepo extends Mock implements LifeEntityRepository {}

class _MockRelationRepo extends Mock implements EntityRelationRepository {}

class _MockOverlayRepo extends Mock implements UserEntityOverlayRepository {}

LifeEntity _makeEntity({
  required String id,
  required String title,
  SemanticRole role = SemanticRole.seed,
  LifecycleState lifecycle = LifecycleState.active,
  bool isFavorite = false,
  DateTime? createdAt,
  List<EntityBlock> blocks = const [],
}) {
  final ts = createdAt ?? DateTime(2026, 12, 1, 10, 0);
  return LifeEntity(
    id: id,
    userId: 'user-1',
    title: title,
    semanticRole: role,
    lifecycleState: lifecycle,
    isFavorite: isFavorite,
    createdAt: ts,
    updatedAt: ts,
    blocks: blocks,
  );
}

void main() {
  setUpAll(() {
    registerFallbackValue(_makeEntity(id: 'fb', title: 'fallback'));
    registerFallbackValue(
      EntityRelation(
        id: 'rel-fb',
        userId: 'user-1',
        sourceId: 'a',
        targetType: TargetType.entity,
        targetId: 'b',
        relationType: RelationType.relatesTo,
        createdAt: DateTime(2026, 12, 1),
      ),
    );
    registerFallbackValue(TargetType.entity);
  });

  group('Domain & Mapper upgrades', () {
    test('SemanticRole.entity parses, serializes, and round-trips through LifeEntityMapper', () {
      expect(SemanticRole.fromString('entity'), SemanticRole.entity);
      expect(SemanticRole.entity.value, 'entity');

      final block = EntityBlock(
        id: 'b-1',
        content: 'Sub node thought',
        position: 0,
        createdAt: DateTime(2026, 12, 1, 12, 0),
        linkedEntityId: 'child-123',
      );

      final entity = _makeEntity(
        id: 'e-1',
        title: 'Mario Rossi',
        role: SemanticRole.entity,
        isFavorite: true,
        blocks: [block],
      );

      final doc = LifeEntityMapper.toDocument(entity);
      final restored = LifeEntityMapper.fromDocument(doc);

      expect(restored.semanticRole, SemanticRole.entity);
      expect(restored.isEntity, isTrue);
      expect(restored.isFavorite, isTrue);
      expect(restored.blocks.length, 1);
      expect(restored.blocks.first.linkedEntityId, 'child-123');
    });
  });

  group('LifeOsCenterCubit.buildRecentSeedGroups (1-level nested recent seeds)', () {
    test('aggregates direct child seeds under root seed X in a single tile', () {
      final t0 = DateTime(2026, 12, 1, 10, 0);
      final rootX = _makeEntity(id: 'x', title: 'Seme X', createdAt: t0);
      final child1 = _makeEntity(id: 'c1', title: 'Flusso 1', createdAt: t0.add(const Duration(minutes: 1)));
      final child2 = _makeEntity(id: 'c2', title: 'Flusso 2', createdAt: t0.add(const Duration(minutes: 2)));

      final groups = LifeOsCenterCubit.buildRecentSeedGroups(
        seeds: [child2, child1, rootX],
        activeEntities: const [],
        childToParentMap: {'c1': 'x', 'c2': 'x'},
      );

      expect(groups.length, 1);
      expect(groups.first.root.id, 'x');
      expect(groups.first.isParentPromoted, isFalse);
      expect(groups.first.children.map((c) => c.id).toList(), ['c1', 'c2']);
      expect(groups.first.sortActivityAt, child2.createdAt);
    });

    test('promotes existing parent entity into Recent Seeds with ONLY new linked child seeds', () {
      final oldDate = DateTime(2026, 10, 1, 9, 0);
      final now = DateTime(2026, 12, 1, 14, 0);

      final parentProject = _makeEntity(
        id: 'proj-1',
        title: 'Progetto Solducci',
        role: SemanticRole.project,
        createdAt: oldDate,
      );
      final newNode1 = _makeEntity(id: 'n1', title: 'Nuovo nodo 1', createdAt: now);
      final newNode2 = _makeEntity(
        id: 'n2',
        title: 'Nuovo nodo 2',
        createdAt: now.add(const Duration(minutes: 5)),
      );
      final standalone = _makeEntity(
        id: 's1',
        title: 'Seme indipendente',
        createdAt: now.subtract(const Duration(hours: 1)),
      );

      final groups = LifeOsCenterCubit.buildRecentSeedGroups(
        seeds: [newNode2, newNode1, standalone],
        activeEntities: [parentProject],
        childToParentMap: {'n1': 'proj-1', 'n2': 'proj-1'},
      );

      expect(groups.length, 2);
      // Promoted project rises to top due to latest child activity
      expect(groups.first.root.id, 'proj-1');
      expect(groups.first.isParentPromoted, isTrue);
      expect(groups.first.children.map((c) => c.id).toList(), ['n1', 'n2']);
      // Standalone seed follows below
      expect(groups[1].root.id, 's1');
      expect(groups[1].children, isEmpty);
    });

    test('enforces strictly 1 level of children and counts level-2 grandchildren on child badge', () {
      final t0 = DateTime(2026, 12, 1, 10, 0);
      final rootX = _makeEntity(id: 'x', title: 'Seme X', createdAt: t0);
      final child1 = _makeEntity(id: 'c1', title: 'Figlio 1', createdAt: t0.add(const Duration(minutes: 1)));
      final grand1 = _makeEntity(id: 'g1', title: 'Nipote 1', createdAt: t0.add(const Duration(minutes: 2)));

      final groups = LifeOsCenterCubit.buildRecentSeedGroups(
        seeds: [grand1, child1, rootX],
        activeEntities: const [],
        childToParentMap: {'c1': 'x', 'g1': 'c1'},
      );

      expect(groups.length, 1);
      expect(groups.first.root.id, 'x');
      expect(groups.first.children.map((c) => c.id).toList(), ['c1']);
      expect(groups.first.grandchildCounts['c1'], 1);
    });
  });

  group('EntityVitrineCubit bilateral connections, favorites & sub-node deletion', () {
    late _MockLifeEntityRepo entityRepo;
    late _MockRelationRepo relationRepo;
    late _MockOverlayRepo overlayRepo;

    setUp(() {
      entityRepo = _MockLifeEntityRepo();
      relationRepo = _MockRelationRepo();
      overlayRepo = _MockOverlayRepo();
    });

    test('load() resolves bilateral connections from both outgoing and incoming relations', () async {
      final mainEntity = _makeEntity(id: 'e-main', title: 'Entità Principale');
      final outgoingTarget = _makeEntity(id: 'e-out', title: 'Target Uscente', role: SemanticRole.concept);
      final incomingSource = _makeEntity(id: 'e-in', title: 'Sorgente Entrante', role: SemanticRole.entity);

      final outRel = EntityRelation(
        id: 'r-out',
        userId: 'user-1',
        sourceId: 'e-main',
        targetType: TargetType.entity,
        targetId: 'e-out',
        relationType: RelationType.relatesTo,
        createdAt: DateTime(2026, 12, 1, 10, 0),
      );
      final inRel = EntityRelation(
        id: 'r-in',
        userId: 'user-1',
        sourceId: 'e-in',
        targetType: TargetType.entity,
        targetId: 'e-main',
        relationType: RelationType.partOf,
        createdAt: DateTime(2026, 12, 1, 11, 0),
      );

      when(() => entityRepo.getEntityById('e-main')).thenAnswer((_) async => mainEntity);
      when(() => entityRepo.getEntityById('e-out')).thenAnswer((_) async => outgoingTarget);
      when(() => entityRepo.getEntityById('e-in')).thenAnswer((_) async => incomingSource);
      when(() => relationRepo.getRelationsForSource('e-main')).thenAnswer((_) async => [outRel]);
      when(() => relationRepo.getRelationsForTarget('e-main', TargetType.entity))
          .thenAnswer((_) async => [inRel]);
      when(() => overlayRepo.getOverlay('e-main')).thenAnswer((_) async => null);

      final cubit = EntityVitrineCubit(
        entityId: 'e-main',
        entityRepository: entityRepo,
        relationRepository: relationRepo,
        overlayRepository: overlayRepo,
        currentUserId: 'user-1',
      );

      await cubit.load();

      expect(cubit.state.connectedEntities.length, 2);
      expect(cubit.state.connectedEntities.map((c) => c.entity.id).toSet(), {'e-out', 'e-in'});
      await cubit.close();
    });

    test('unlinkBlockSubNode removes block and part_of relation without deleting child entity', () async {
      final block = EntityBlock(
        id: 'blk-1',
        content: 'Figlio 1',
        position: 0,
        createdAt: DateTime(2026, 12, 1, 10, 0),
        linkedEntityId: 'child-1',
      );
      final parent = _makeEntity(id: 'parent-1', title: 'Padre', blocks: [block]);
      final child = _makeEntity(id: 'child-1', title: 'Figlio 1');
      final partOfRel = EntityRelation(
        id: 'rel-partof',
        userId: 'user-1',
        sourceId: 'child-1',
        targetType: TargetType.entity,
        targetId: 'parent-1',
        relationType: RelationType.partOf,
        createdAt: DateTime(2026, 12, 1, 10, 0),
      );

      when(() => entityRepo.getEntityById('parent-1')).thenAnswer((_) async => parent);
      when(() => entityRepo.getEntityById('child-1')).thenAnswer((_) async => child);
      when(() => relationRepo.getRelationsForSource('parent-1')).thenAnswer((_) async => []);
      when(() => relationRepo.getRelationsForTarget('parent-1', TargetType.entity))
          .thenAnswer((_) async => [partOfRel]);
      when(() => overlayRepo.getOverlay('parent-1')).thenAnswer((_) async => null);
      when(() => entityRepo.updateEntity(any())).thenAnswer((inv) async => inv.positionalArguments.first as LifeEntity);
      when(() => relationRepo.deleteRelation('rel-partof')).thenAnswer((_) async {});

      final cubit = EntityVitrineCubit(
        entityId: 'parent-1',
        entityRepository: entityRepo,
        relationRepository: relationRepo,
        overlayRepository: overlayRepo,
        currentUserId: 'user-1',
      );

      await cubit.load();
      final linked = cubit.findLinkedSubNodeForBlock(block);
      expect(linked?.entity.id, 'child-1');

      final ok = await cubit.unlinkBlockSubNode('blk-1', childEntityId: 'child-1');
      expect(ok, isTrue);
      expect(cubit.state.entity?.blocks, isEmpty);
      verify(() => relationRepo.deleteRelation('rel-partof')).called(1);
      verifyNever(() => entityRepo.deleteEntity('child-1'));
      await cubit.close();
    });

    test('deleteBlockAndSubNode removes block and permanently deletes child entity', () async {
      final block = EntityBlock(
        id: 'blk-1',
        content: 'Figlio 1',
        position: 0,
        createdAt: DateTime(2026, 12, 1, 10, 0),
        linkedEntityId: 'child-1',
      );
      final parent = _makeEntity(id: 'parent-1', title: 'Padre', blocks: [block]);

      when(() => entityRepo.updateEntity(any())).thenAnswer((inv) async => inv.positionalArguments.first as LifeEntity);
      when(() => entityRepo.deleteEntity('child-1')).thenAnswer((_) async {});
      when(() => relationRepo.getRelationsForSource('parent-1')).thenAnswer((_) async => []);
      when(() => relationRepo.getRelationsForTarget('parent-1', TargetType.entity))
          .thenAnswer((_) async => []);

      final cubit = EntityVitrineCubit(
        entityId: 'parent-1',
        entityRepository: entityRepo,
        relationRepository: relationRepo,
        overlayRepository: overlayRepo,
        initialEntity: parent,
        currentUserId: 'user-1',
      );

      final ok = await cubit.deleteBlockAndSubNode('blk-1', childEntityId: 'child-1');
      expect(ok, isTrue);
      expect(cubit.state.entity?.blocks, isEmpty);
      verify(() => entityRepo.deleteEntity('child-1')).called(1);
      await cubit.close();
    });

    test('toggleFavorite flips isFavorite and deleteEntity deletes from repository', () async {
      final entity = _makeEntity(id: 'e-fav', title: 'Preferito Test', isFavorite: false);
      when(() => entityRepo.updateEntity(any())).thenAnswer((inv) async => inv.positionalArguments.first as LifeEntity);
      when(() => entityRepo.deleteEntity('e-fav')).thenAnswer((_) async {});

      final cubit = EntityVitrineCubit(
        entityId: 'e-fav',
        entityRepository: entityRepo,
        relationRepository: relationRepo,
        overlayRepository: overlayRepo,
        initialEntity: entity,
        currentUserId: 'user-1',
      );

      final favOk = await cubit.toggleFavorite();
      expect(favOk, isTrue);
      expect(cubit.state.entity?.isFavorite, isTrue);

      final delOk = await cubit.deleteEntity();
      expect(delOk, isTrue);
      verify(() => entityRepo.deleteEntity('e-fav')).called(1);
      await cubit.close();
    });
  });

  group('Widget rendering: FavoritesSection & nested RecentSeedsSection', () {
    testWidgets('renders FavoritesSection and nested 1-level RecentSeedsSection tiles', (tester) async {
      final fav = _makeEntity(id: 'f1', title: 'Entità Preferita', role: SemanticRole.entity, isFavorite: true);
      final rootX = _makeEntity(id: 'x', title: 'Seme Principale X');
      final child1 = _makeEntity(id: 'c1', title: 'Pensiero Annidato 1');
      final child2 = _makeEntity(id: 'c2', title: 'Pensiero Annidato 2');

      final group = LifeOsCenterCubit.buildRecentSeedGroups(
        seeds: [child2, child1, rootX],
        activeEntities: const [],
        childToParentMap: {'c1': 'x', 'c2': 'x'},
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  FavoritesSection(favorites: [fav]),
                  RecentSeedsSection(seeds: [child2, child1, rootX], seedGroups: group),
                ],
              ),
            ),
          ),
        ),
      );

      expect(find.text('Preferiti'), findsOneWidget);
      expect(find.text('Entità Preferita'), findsOneWidget);
      expect(find.text('Semi Recenti'), findsOneWidget);
      expect(find.text('Seme Principale X'), findsOneWidget);
      expect(find.text('Pensiero Annidato 1'), findsOneWidget);
      expect(find.text('Pensiero Annidato 2'), findsOneWidget);
    });
  });
}
