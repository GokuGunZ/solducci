import 'package:flutter_test/flutter_test.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/domain/services/hierarchy_index.dart';
import 'package:solducci/features/life_os/domain/services/seed_capture_service.dart';
import 'package:solducci/features/life_os/presentation/controllers/life_os_center_cubit.dart';

import 'support/in_memory_repos.dart';

EntityRelation _edge(
  String child,
  String parent, {
  int minute = 0,
  RelationType type = RelationType.partOf,
  TargetType targetType = TargetType.entity,
}) =>
    EntityRelation(
      id: '$child-$parent-$minute',
      userId: 'u',
      sourceId: child,
      targetType: targetType,
      targetId: parent,
      relationType: type,
      createdAt: DateTime(2026, 1, 1, 0, minute),
    );

LifeEntity _entity(String id, {SemanticRole role = SemanticRole.seed}) => LifeEntity(
      id: id,
      title: id,
      semanticRole: role,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );

void main() {
  group('HierarchyIndex', () {
    test('keeps every parent, the most recent edge first', () {
      final index = HierarchyIndex.fromRelations([
        _edge('c', 'old', minute: 1),
        _edge('c', 'new', minute: 5),
        _edge('c', 'new', minute: 6), // repeated edge
      ]);
      expect(index.parentsOf('c'), ['new', 'old']);
      expect(index.primaryParentOf('c'), 'new');
      expect(index.primaryParents, {'c': 'new'});
      expect(index.childrenOf('old'), ['c']);
    });

    test('ignores relations that are not partOf towards an entity, and self edges', () {
      final index = HierarchyIndex.fromRelations([
        _edge('a', 'b', type: RelationType.relatesTo),
        _edge('a', 't', targetType: TargetType.task),
        _edge('a', 'a'),
      ]);
      expect(index.parentsOf('a'), isEmpty);
      expect(index.primaryParents, isEmpty);
    });

    test('is not limited to the first 40 entities', () {
      final rels = [for (var i = 0; i < 120; i++) _edge('child$i', 'root')];
      final index = HierarchyIndex.fromRelations(rels);
      expect(index.primaryParentOf('child119'), 'root');
      expect(index.childrenOf('root'), hasLength(120));
    });

    test('detects a cycle before an edge is created', () {
      // c partOf b partOf a
      final index = HierarchyIndex.fromRelations([_edge('c', 'b'), _edge('b', 'a')]);
      expect(index.wouldCreateCycle(childId: 'a', parentId: 'c'), isTrue);
      expect(index.wouldCreateCycle(childId: 'a', parentId: 'a'), isTrue);
      expect(index.wouldCreateCycle(childId: 'c', parentId: 'a'), isFalse);
      expect(index.wouldCreateCycle(childId: 'x', parentId: 'c'), isFalse);
    });

    test('finds a cycle through a second parent', () {
      // b has two parents: a and c; c partOf b would close c → b → c.
      final index = HierarchyIndex.fromRelations([
        _edge('b', 'a', minute: 2),
        _edge('b', 'c', minute: 1),
      ]);
      expect(index.wouldCreateCycle(childId: 'c', parentId: 'b'), isTrue);
    });

    test('reports entities already on a loop', () {
      final index = HierarchyIndex.fromRelations([
        _edge('a', 'b'),
        _edge('b', 'a'),
        _edge('x', 'a'),
      ]);
      expect(index.cyclicIds, {'a', 'b'});
      expect(index.ancestorsOf('x'), {'a', 'b'});
    });

    test('copies change parents without touching the original', () {
      final index = HierarchyIndex.fromRelations([_edge('c', 'p1')]);
      final added = index.withAddedParent('c', 'p2');
      expect(added.parentsOf('c'), ['p2', 'p1']);
      expect(index.parentsOf('c'), ['p1']);

      final moved = added.withParents('c', ['p3']);
      expect(moved.parentsOf('c'), ['p3']);

      final removed = added.without('p2');
      expect(removed.parentsOf('c'), ['p1']);
      expect(added.without('c').parentsOf('c'), isEmpty);
      expect(index.without('p1').primaryParents, isEmpty);
    });
  });

  group('LifeOsCenterCubit.buildChildrenMaps', () {
    test('lists a child with two parents under both', () {
      final p1 = _entity('p1', role: SemanticRole.project);
      final p2 = _entity('p2', role: SemanticRole.project);
      final c = _entity('c');
      final maps = LifeOsCenterCubit.buildChildrenMaps(
        [c],
        [p1, p2],
        HierarchyIndex.fromParents({
          'c': ['p1', 'p2'],
        }),
      );
      expect(maps.directChildren['p1'], [c]);
      expect(maps.directChildren['p2'], [c]);
    });
  });

  group('PropertyType.list', () {
    test('reads the stored spelling "collection" and keeps writing it', () {
      final prop = EntityProperty.fromJson(const {
        'key': 'ideas',
        'label': 'Idee',
        'value': 'x',
        'type': 'collection',
      });
      expect(prop.type, PropertyType.list);
      expect(prop.toJson()['type'], 'collection');

      final template = PropertyTemplate.fromJson(const {
        'key': 'ideas',
        'label': 'Idee',
        'placeholder': '',
        'type': 'collection',
        'target_role': 'idea',
      });
      expect(template.isList, isTrue);
      expect(template.toJson()['type'], 'collection');
    });

    test('also reads the new spelling and falls back to text', () {
      expect(PropertyType.fromWire('list'), PropertyType.list);
      expect(PropertyType.fromWire('number'), PropertyType.number);
      expect(PropertyType.fromWire('weird'), PropertyType.text);
      expect(PropertyType.fromWire(null), PropertyType.text);
    });
  });

  group('LifeOsCenterCubit parents', () {
    test('loads the parents of every entity, not only the first 40', () async {
      final entities = InMemoryEntities();
      final relations = InMemoryRelations();
      entities.store['root'] = _entity('root', role: SemanticRole.project);
      for (var i = 0; i < 60; i++) {
        entities.store['s$i'] = _entity('s$i');
        relations.store.add(_edge('s$i', 'root'));
      }
      relations.store.add(_edge('s0', 's1', minute: 9)); // a second parent

      final cubit = LifeOsCenterCubit(
        entityRepository: entities,
        relationRepository: relations,
        currentUserId: 'u',
      );
      await cubit.loadEntities();

      expect(relations.sourceQueries.single, hasLength(61));
      expect(cubit.state.childToParentMap['s59'], 'root');
      expect(cubit.state.childToParentsMap['s0'], ['s1', 'root']);
      expect(cubit.state.directChildrenMap['root'], hasLength(60));
      expect(cubit.state.cyclicEntityIds, isEmpty);
      await cubit.close();
    });

    test('refuses to move a parent inside its own child, without writing', () async {
      final entities = InMemoryEntities();
      final relations = InMemoryRelations();
      final parent = _entity('parent', role: SemanticRole.project);
      final child = _entity('child');
      entities.store
        ..['parent'] = parent
        ..['child'] = child;
      relations.store.add(_edge('child', 'parent'));

      final cubit = LifeOsCenterCubit(
        entityRepository: entities,
        relationRepository: relations,
        currentUserId: 'u',
      );
      await cubit.loadEntities();
      final result = await cubit.reparentNode(dragged: parent, targetParent: child);

      expect(result.success, isFalse);
      expect(relations.store, hasLength(1));
      await cubit.close();
    });
  });

  group('SeedCaptureService cycle guard', () {
    test('a "figlio di" link that would close a loop becomes a simple link', () async {
      final entities = InMemoryEntities();
      final relations = InMemoryRelations();
      final root = _entity('root');
      entities.store
        ..['root'] = root
        ..['kid'] = _entity('kid');
      relations.store.add(_edge('kid', 'root')); // kid is part of root

      final service = SeedCaptureService(
        entityRepository: entities,
        relationRepository: relations,
      );
      final links = await service.linkMentions(
        root,
        const [
          SeedMention(
            entityId: 'kid',
            entityTitle: 'kid',
            role: SemanticRole.seed,
            relationType: RelationType.partOf,
            isLeadingTag: true,
          ),
        ],
        guardCycles: true,
      );

      expect(links.failed, isEmpty);
      final added = relations.store.last;
      expect(added.sourceId, 'root');
      expect(added.targetId, 'kid');
      expect(added.relationType, RelationType.relatesTo);
      expect(entities.store['kid']!.blocks, isEmpty);
    });
  });
}
