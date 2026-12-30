import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:solducci/features/life_os/data/mappers/life_entity_mapper.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/domain/repositories/repositories.dart';
import 'package:solducci/features/life_os/domain/services/project_hierarchy_service.dart';
import 'package:solducci/features/life_os/presentation/controllers/entity_vitrine_cubit.dart';
import 'package:solducci/features/life_os/presentation/controllers/entity_vitrine_state.dart';
import 'package:solducci/features/life_os/presentation/controllers/life_os_center_cubit.dart';
import 'package:solducci/features/life_os/presentation/widgets/active_entities_section.dart';
import 'package:solducci/features/life_os/presentation/widgets/entity_genealogy_hero.dart';
import 'package:solducci/features/life_os/presentation/widgets/favorites_section.dart';
import 'package:solducci/features/life_os/presentation/widgets/life_entity_tile.dart';
import 'package:solducci/features/life_os/presentation/widgets/living_block_card.dart';
import 'package:solducci/features/life_os/presentation/widgets/recent_seeds_section.dart';

class _MockLifeEntityRepo extends Mock implements LifeEntityRepository {}

class _MockRelationRepo extends Mock implements EntityRelationRepository {}

class _MockOverlayRepo extends Mock implements UserEntityOverlayRepository {}

class _InMemoryEntityRepo implements LifeEntityRepository {
  final Map<String, LifeEntity> store = {};

  @override
  Future<LifeEntity> createEntity(LifeEntity entity) async {
    store[entity.id] = entity;
    return entity;
  }

  @override
  Future<void> deleteEntity(String id) async {
    store.remove(id);
  }

  @override
  Future<List<LifeEntity>> getEntities({
    String? groupId,
    List<String>? groupIds,
    bool isPersonal = false,
    SemanticRole? role,
    LifecycleState? lifecycle,
  }) async =>
      store.values.toList();

  @override
  Future<LifeEntity?> getEntityById(String id) async => store[id];

  @override
  Future<LifeEntity> updateEntity(LifeEntity entity) async {
    store[entity.id] = entity;
    return entity;
  }

  @override
  Stream<List<LifeEntity>> watchEntities({
    String? groupId,
    bool isPersonal = false,
  }) =>
      Stream.value(store.values.toList());

  @override
  Future<void> updateMeaningfulActivity(String entityId, DateTime activityTime) async {}

  @override
  Future<DateTime?> recalculateMeaningfulActivity(String entityId) async => null;
}

class _InMemoryRelationRepo implements EntityRelationRepository {
  final Map<String, EntityRelation> store = {};

  @override
  Future<EntityRelation> createRelation(EntityRelation relation) async {
    store[relation.id] = relation;
    return relation;
  }

  @override
  Future<void> deleteRelation(String id) async {
    store.remove(id);
  }

  @override
  Future<void> deleteRelationsBySource(String sourceId) async {
    store.removeWhere((_, r) => r.sourceId == sourceId);
  }

  @override
  Future<List<EntityRelation>> getRelationsForSource(String sourceId) async =>
      store.values.where((r) => r.sourceId == sourceId).toList();

  @override
  Future<List<EntityRelation>> getRelationsForSources(List<String> sourceIds) async {
    final set = sourceIds.toSet();
    return store.values.where((r) => set.contains(r.sourceId)).toList();
  }

  @override
  Future<List<EntityRelation>> getRelationsForTarget(String targetId, TargetType targetType) async =>
      store.values.where((r) => r.targetId == targetId && r.targetType == targetType).toList();

  @override
  Future<EntityRelation> updateRelation(EntityRelation relation) async {
    store[relation.id] = relation;
    return relation;
  }
}

LifeEntity _makeEntity({
  required String id,
  required String title,
  SemanticRole role = SemanticRole.seed,
  LifecycleState lifecycle = LifecycleState.active,
  OperationMode? mode = OperationMode.exploration,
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
    currentMode: mode,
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
      expect(groups.first.root.id, 'proj-1');
      expect(groups.first.isParentPromoted, isTrue);
      expect(groups.first.children.map((c) => c.id).toList(), ['n1', 'n2']);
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

  group('Drag & Drop Reparenting (ProjectHierarchyService.reparentNodeWithBlockSync)', () {
    test('moving A->B into D in C(->D)(->E) yields C(->D->A->B)(->E), and moving B alone detaches from A', () async {
      final entityRepo = _InMemoryEntityRepo();
      final relationRepo = _InMemoryRelationRepo();
      final service = ProjectHierarchyService(
        entityRepository: entityRepo,
        relationRepository: relationRepo,
      );

      final nodeA = await entityRepo.createEntity(_makeEntity(
        id: 'A',
        title: 'Node A',
        blocks: [
          EntityBlock(id: 'blk-b', content: 'Node B', createdAt: DateTime(2026, 12, 1), linkedEntityId: 'B'),
        ],
      ));
      final nodeB = await entityRepo.createEntity(_makeEntity(id: 'B', title: 'Node B'));
      final nodeC = await entityRepo.createEntity(_makeEntity(id: 'C', title: 'Node C'));
      final nodeD = await entityRepo.createEntity(_makeEntity(id: 'D', title: 'Node D'));
      final nodeE = await entityRepo.createEntity(_makeEntity(id: 'E', title: 'Node E'));

      await relationRepo.createRelation(EntityRelation(
        id: 'r-b-a',
        userId: 'user-1',
        sourceId: 'B',
        targetType: TargetType.entity,
        targetId: 'A',
        relationType: RelationType.partOf,
        createdAt: DateTime(2026, 12, 1),
      ));
      await relationRepo.createRelation(EntityRelation(
        id: 'r-d-c',
        userId: 'user-1',
        sourceId: 'D',
        targetType: TargetType.entity,
        targetId: 'C',
        relationType: RelationType.partOf,
        createdAt: DateTime(2026, 12, 1),
      ));
      await relationRepo.createRelation(EntityRelation(
        id: 'r-e-c',
        userId: 'user-1',
        sourceId: 'E',
        targetType: TargetType.entity,
        targetId: 'C',
        relationType: RelationType.partOf,
        createdAt: DateTime(2026, 12, 1),
      ));

      // 1. Drop A inside D -> C -> D -> A -> B
      final res1 = await service.reparentNodeWithBlockSync(
        dragged: nodeA,
        targetParent: nodeD,
        userId: 'user-1',
      );
      expect(res1.success, isTrue);

      final treeC = await service.buildHierarchyTree(nodeC.id);
      final dNode = treeC.firstWhere((n) => n.entity.id == 'D');
      expect(dNode.children.map((n) => n.entity.id).toList(), ['A']);
      expect(dNode.children.first.children.map((n) => n.entity.id).toList(), ['B']);
      expect((await entityRepo.getEntityById('D'))!.blocks.any((b) => b.linkedEntityId == 'A'), isTrue);

      // 2. Cycle guard: cannot drop C inside B
      final resCycle = await service.reparentNodeWithBlockSync(
        dragged: nodeC,
        targetParent: nodeB,
        userId: 'user-1',
      );
      expect(resCycle.success, isFalse);

      // 3. Move B alone into E -> detaches B from A (including A's block) and attaches B to E
      final res2 = await service.reparentNodeWithBlockSync(
        dragged: nodeB,
        targetParent: nodeE,
        userId: 'user-1',
      );
      expect(res2.success, isTrue);
      final updatedA = await entityRepo.getEntityById('A');
      final updatedE = await entityRepo.getEntityById('E');
      expect(updatedA!.blocks.any((b) => b.linkedEntityId == 'B'), isFalse);
      expect(updatedE!.blocks.any((b) => b.linkedEntityId == 'B'), isTrue);
    });
  });

  group('EntityVitrineCubit bilateral connections, hierarchy filtering & sub-node deletion', () {
    late _MockLifeEntityRepo entityRepo;
    late _MockRelationRepo relationRepo;
    late _MockOverlayRepo overlayRepo;

    setUp(() {
      entityRepo = _MockLifeEntityRepo();
      relationRepo = _MockRelationRepo();
      overlayRepo = _MockOverlayRepo();
    });

    test('load() separates parents, children, and non-hierarchical Connections cleanly', () async {
      final mainEntity = _makeEntity(id: 'e-main', title: 'Entità Principale');
      final parentEntity = _makeEntity(id: 'e-parent', title: 'Genitore', role: SemanticRole.project);
      final childEntity = _makeEntity(id: 'e-child', title: 'Figlio', role: SemanticRole.seed);
      final lateralEntity = _makeEntity(id: 'e-lat', title: 'Collegato Laterale', role: SemanticRole.concept);

      final parentRel = EntityRelation(
        id: 'r-parent',
        userId: 'user-1',
        sourceId: 'e-main',
        targetType: TargetType.entity,
        targetId: 'e-parent',
        relationType: RelationType.partOf,
        createdAt: DateTime(2026, 12, 1, 9, 0),
      );
      final lateralRel = EntityRelation(
        id: 'r-lat',
        userId: 'user-1',
        sourceId: 'e-main',
        targetType: TargetType.entity,
        targetId: 'e-lat',
        relationType: RelationType.relatesTo,
        createdAt: DateTime(2026, 12, 1, 10, 0),
      );
      final childRel = EntityRelation(
        id: 'r-child',
        userId: 'user-1',
        sourceId: 'e-child',
        targetType: TargetType.entity,
        targetId: 'e-main',
        relationType: RelationType.partOf,
        createdAt: DateTime(2026, 12, 1, 11, 0),
      );

      when(() => entityRepo.getEntityById('e-main')).thenAnswer((_) async => mainEntity);
      when(() => entityRepo.getEntityById('e-parent')).thenAnswer((_) async => parentEntity);
      when(() => entityRepo.getEntityById('e-child')).thenAnswer((_) async => childEntity);
      when(() => entityRepo.getEntityById('e-lat')).thenAnswer((_) async => lateralEntity);
      when(() => relationRepo.getRelationsForSource('e-main'))
          .thenAnswer((_) async => [parentRel, lateralRel]);
      when(() => relationRepo.getRelationsForTarget('e-main', TargetType.entity))
          .thenAnswer((_) async => [childRel]);
      when(() => overlayRepo.getOverlay('e-main')).thenAnswer((_) async => null);

      final cubit = EntityVitrineCubit(
        entityId: 'e-main',
        entityRepository: entityRepo,
        relationRepository: relationRepo,
        overlayRepository: overlayRepo,
        currentUserId: 'user-1',
      );

      await cubit.load();

      expect(cubit.state.parentEntities.map((c) => c.entity.id).toList(), ['e-parent']);
      expect(cubit.state.childEntities.map((c) => c.entity.id).toList(), ['e-child']);
      expect(cubit.state.nonHierarchicalConnections.map((c) => c.entity.id).toList(), ['e-lat']);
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

  group('Widget rendering: Genealogy Hero Column, FavoritesSection & LifeEntityTile', () {
    testWidgets('EntityGenealogyHeroColumn renders single parent, current chip, and multi-children box', (tester) async {
      final parent = _makeEntity(id: 'p1', title: 'Progetto Madre', role: SemanticRole.project);
      final current = _makeEntity(id: 'cur', title: 'Modulo Core', role: SemanticRole.concept);
      final child1 = _makeEntity(id: 'c1', title: 'Sotto-idea 1');
      final child2 = _makeEntity(id: 'c2', title: 'Sotto-idea 2');

      bool tappedCurrent = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: EntityGenealogyHeroColumn(
                currentEntity: current,
                parents: [
                  ConnectedEntityItem(
                    entity: parent,
                    relation: EntityRelation(
                      id: 'r1',
                      userId: 'u',
                      sourceId: 'cur',
                      targetType: TargetType.entity,
                      targetId: 'p1',
                      relationType: RelationType.partOf,
                      createdAt: DateTime(2026, 12, 1),
                    ),
                    isOutgoing: true,
                  ),
                ],
                children: [
                  ConnectedEntityItem(
                    entity: child1,
                    relation: EntityRelation(
                      id: 'r2',
                      userId: 'u',
                      sourceId: 'c1',
                      targetType: TargetType.entity,
                      targetId: 'cur',
                      relationType: RelationType.partOf,
                      createdAt: DateTime(2026, 12, 1),
                    ),
                    isOutgoing: false,
                  ),
                  ConnectedEntityItem(
                    entity: child2,
                    relation: EntityRelation(
                      id: 'r3',
                      userId: 'u',
                      sourceId: 'c2',
                      targetType: TargetType.entity,
                      targetId: 'cur',
                      relationType: RelationType.partOf,
                      createdAt: DateTime(2026, 12, 1),
                    ),
                    isOutgoing: false,
                  ),
                ],
                onTapCurrentEntity: () => tappedCurrent = true,
              ),
            ),
          ),
        ),
      );

      expect(find.text('genitore'), findsOneWidget);
      expect(find.text('Progetto Madre'), findsOneWidget);
      expect(find.text('Modulo Core'), findsOneWidget);
      expect(find.text('Figli'), findsOneWidget);
      expect(find.text('Sotto-idea 1'), findsOneWidget);
      expect(find.text('Sotto-idea 2'), findsOneWidget);

      await tester.tap(find.text('Modulo Core'));
      expect(tappedCurrent, isTrue);
    });

    testWidgets('renders FavoritesSection, ActiveEntitiesSection, LivingBlockCard & RecentSeedsSection with 1st-level children', (tester) async {
      final fav = _makeEntity(id: 'f1', title: 'Entità Preferita', role: SemanticRole.entity, isFavorite: true);
      final favChild = _makeEntity(id: 'fc1', title: 'Figlio Preferito');
      final activeEnt = _makeEntity(id: 'a1', title: 'Pratica Attiva', role: SemanticRole.practice);
      final activeChild = _makeEntity(id: 'ac1', title: 'Figlio Attiva');
      final rootX = _makeEntity(id: 'x', title: 'Seme Principale X');
      final child1 = _makeEntity(id: 'c1', title: 'Pensiero Annidato 1');
      final child2 = _makeEntity(id: 'c2', title: 'Pensiero Annidato 2');
      final flowBlock = EntityBlock(
        id: 'fb1',
        content: 'Blocco Figlio',
        createdAt: DateTime(2026, 12, 1),
        linkedEntityId: 'b1',
      );
      final blockSubChild = _makeEntity(id: 'bs1', title: 'Sottonodo Livello 1');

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
                  FavoritesSection(
                    favorites: [fav],
                    directChildrenMap: {'f1': [favChild]},
                  ),
                  ActiveEntitiesSection(
                    entities: [activeEnt],
                    directChildrenMap: {'a1': [activeChild]},
                  ),
                  RecentSeedsSection(seeds: [child2, child1, rootX], seedGroups: group),
                  LivingBlockCard(
                    block: flowBlock,
                    linkedEntity: _makeEntity(id: 'b1', title: 'Blocco Figlio'),
                    children: [blockSubChild],
                    onSave: (_) async => true,
                    onDelete: () {},
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      expect(find.text('Preferiti'), findsOneWidget);
      expect(find.text('Entità Preferita'), findsOneWidget);
      expect(find.text('Figlio Preferito'), findsOneWidget);
      expect(find.text('Entità Attive'), findsOneWidget);
      expect(find.text('Pratica Attiva'), findsOneWidget);
      expect(find.text('Figlio Attiva'), findsOneWidget);
      expect(find.text('Semi Recenti'), findsOneWidget);
      expect(find.text('Seme Principale X'), findsOneWidget);
      expect(find.text('Pensiero Annidato 1'), findsOneWidget);
      expect(find.text('Pensiero Annidato 2'), findsOneWidget);
      expect(find.text('Blocco Figlio'), findsOneWidget);
      expect(find.text('Sottonodo Livello 1'), findsOneWidget);
      expect(find.byType(LifeEntityTile), findsNWidgets(3));
    });
  });
}
