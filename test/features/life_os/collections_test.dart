import 'package:flutter_test/flutter_test.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/domain/services/collection_index.dart';
import 'package:solducci/features/life_os/domain/services/collection_service.dart';
import 'package:solducci/features/life_os/domain/repositories/repositories.dart';
import 'package:solducci/features/life_os/domain/services/hierarchy_index.dart';
import 'package:solducci/features/life_os/presentation/controllers/entity_vitrine_cubit.dart';

import 'support/in_memory_repos.dart';

var _clock = 0;

class _NoOverlays implements UserEntityOverlayRepository {
  @override
  Future<UserEntityOverlay?> getOverlay(String entityId) async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

EntityRelation _rel(
  String source,
  String target,
  RelationType type, {
  bool? home,
}) =>
    EntityRelation(
      id: 'r${_clock++}',
      userId: 'u',
      sourceId: source,
      targetType: TargetType.entity,
      targetId: target,
      relationType: type,
      metadata: home == null ? const {} : {'home': home},
      createdAt: DateTime(2026, 1, 1).add(Duration(minutes: _clock)),
    );

EntityRelation _partOf(String child, String parent) => _rel(child, parent, RelationType.partOf);
EntityRelation _member(String m, String c, {bool home = true}) =>
    _rel(m, c, RelationType.memberOf, home: home);

LifeEntity _e(String id, [SemanticRole role = SemanticRole.idea]) => LifeEntity(
      id: id,
      userId: 'u',
      title: id,
      semanticRole: role,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );

LifeEntity _c(String id) => _e(id, SemanticRole.collection);

EntityLibrary _library(List<LifeEntity> entities, List<EntityRelation> rels) => EntityLibrary(
      entities: entities,
      hierarchy: HierarchyIndex.fromRelations(rels),
      collections: CollectionIndex.fromRelations(rels),
    );

List<String> _ids(Iterable<LifeEntity> list) => list.map((e) => e.id).toList();

void main() {
  group('enums', () {
    test('collection nature and member_of relation round-trip', () {
      expect(SemanticRole.fromString('collection'), SemanticRole.collection);
      expect(RelationType.fromString('member_of'), RelationType.memberOf);
      expect(RelationType.memberOf.value, 'member_of');
      expect(_c('x').isCollection, isTrue);
    });
  });

  group('CollectionIndex', () {
    test('home first, secondary after; members of a collection', () {
      final index = CollectionIndex.fromRelations([
        _member('a', 'second', home: false),
        _member('a', 'home'),
        _member('b', 'home'),
        _partOf('a', 'p'),
      ]);
      expect(index.homeOf('a'), 'home');
      expect(index.collectionsOf('a'), ['home', 'second']);
      expect(index.membersOf('home'), unorderedEquals(['a', 'b']));
      expect(index.homeOf('p'), isNull);
    });

    test('two stored homes: the most recent wins', () {
      final index = CollectionIndex.fromRelations([
        _member('a', 'old'),
        _member('a', 'new'),
      ]);
      expect(index.homeOf('a'), 'new');
    });
  });

  group('EntityLibrary', () {
    // Solducci (project) ⟵partOf Moduli (collection) ⟵home LifeOS; Spese partOf Solducci.
    final solducci = _e('Solducci', SemanticRole.project);
    final moduli = _c('Moduli');
    final lifeos = _e('LifeOS', SemanticRole.project);
    final spese = _e('Spese');
    final seed = _e('seme', SemanticRole.seed);
    final rels = [
      _partOf('Moduli', 'Solducci'),
      _member('LifeOS', 'Moduli'),
      _partOf('Spese', 'Solducci'),
    ];

    test('roots: no home and no parent', () {
      final lib = _library([solducci, moduli, lifeos, spese, seed], rels);
      expect(_ids(lib.roots), ['Solducci', 'seme']);
      expect(lib.orphans, isEmpty);
    });

    test('a container that is not loaded does not hide the entity', () {
      final lib = _library([lifeos, spese], rels);
      expect(_ids(lib.roots), ['LifeOS', 'Spese']);
    });

    test('a secondary membership does not take an entity out of the roots', () {
      final lib = _library(
        [_c('Letture'), _e('Libro')],
        [_member('Libro', 'Letture', home: false)],
      );
      expect(_ids(lib.roots), ['Letture', 'Libro']);
    });

    test('entities on a loop are orphans, not lost', () {
      final lib = _library(
        [_e('a'), _e('b'), _e('x'), _e('root')],
        [_partOf('a', 'b'), _partOf('b', 'a'), _partOf('x', 'a')],
      );
      expect(_ids(lib.roots), ['root']);
      expect(_ids(lib.orphans), ['a', 'b', 'x']);
    });

    test('path goes through home collections and parents, outermost first', () {
      final lib = _library([solducci, moduli, lifeos, spese], rels);
      expect(lib.pathOf('LifeOS'), ['Solducci', 'Moduli']);
      expect(lib.pathOf('Spese'), ['Solducci']);
      expect(lib.pathOf('Solducci'), isEmpty);
    });

    test('path stops on a loop', () {
      final lib = _library([_e('a'), _e('b')], [_partOf('a', 'b'), _partOf('b', 'a')]);
      expect(lib.pathOf('a'), ['b']);
    });

    test('in linea: no collections, seeds optional, with paths', () {
      final lib = _library([solducci, moduli, lifeos, spese, seed], rels);
      final all = lib.inline();
      expect(_ids(all.map((r) => r.entity)), ['Solducci', 'LifeOS', 'Spese', 'seme']);
      expect(all[1].path, ['Solducci', 'Moduli']);
      expect(_ids(lib.inline(includeSeeds: false).map((r) => r.entity)),
          ['Solducci', 'LifeOS', 'Spese']);
    });

    test('Base collections: computed by nature, empty ones left out', () {
      final lib = _library([solducci, moduli, lifeos, spese, seed], rels);
      expect(lib.baseCollections, const [
        BaseCollection(SemanticRole.project, 2),
        BaseCollection(SemanticRole.idea, 1),
        BaseCollection(SemanticRole.seed, 1),
      ]);
    });
  });

  group('CollectionService', () {
    late InMemoryEntities entities;
    late InMemoryRelations relations;
    late CollectionService service;

    setUp(() {
      entities = InMemoryEntities();
      relations = InMemoryRelations();
      service = CollectionService(entityRepository: entities, relationRepository: relations);
    });

    List<EntityRelation> memberships(String id) => relations.store
        .where((r) => r.sourceId == id && r.relationType == RelationType.memberOf)
        .toList();

    test('creates a collection, optionally inside an owner', () async {
      final created = await service.createCollection(title: ' Moduli ', ownerId: 'Solducci');
      expect(created.isCollection, isTrue);
      expect(created.title, 'Moduli');
      expect(relations.store.single.relationType, RelationType.partOf);
      expect(relations.store.single.targetId, 'Solducci');
    });

    test('setHome keeps a single home; the old one becomes secondary', () async {
      final a = _e('a');
      await service.setHome(member: a, collection: _c('first'));
      final result = await service.setHome(member: a, collection: _c('second'));
      expect(result.success, isTrue);

      final index = CollectionIndex.fromRelations(relations.store);
      expect(index.homeOf('a'), 'second');
      expect(index.collectionsOf('a'), ['second', 'first']);
      expect(memberships('a').where((r) => r.metadata['home'] == true), hasLength(1));
    });

    test('setHome on a secondary membership promotes it, without duplicates', () async {
      final a = _e('a');
      await service.setHome(member: a, collection: _c('home'));
      await service.addMember(member: a, collection: _c('other'));
      await service.setHome(member: a, collection: _c('other'));
      expect(memberships('a'), hasLength(2));
      expect(CollectionIndex.fromRelations(relations.store).homeOf('a'), 'other');
    });

    test('addMember: home when there is none, secondary otherwise', () async {
      final a = _e('a');
      await service.addMember(member: a, collection: _c('first'));
      await service.addMember(member: a, collection: _c('second'));
      await service.addMember(member: a, collection: _c('second'));
      final index = CollectionIndex.fromRelations(relations.store);
      expect(index.homeOf('a'), 'first');
      expect(index.collectionsOf('a'), ['first', 'second']);
      expect(memberships('a'), hasLength(2));
    });

    test('refuses a non-collection, itself and loops', () async {
      expect((await service.setHome(member: _e('a'), collection: _e('b'))).error,
          MembershipError.notACollection);
      final c = _c('c');
      expect((await service.setHome(member: c, collection: c)).error, MembershipError.self);

      // Moduli is part of Solducci: Solducci cannot live in Moduli.
      relations.store.add(_partOf('Moduli', 'Solducci'));
      final loop = await service.setHome(
        member: _e('Solducci', SemanticRole.project),
        collection: _c('Moduli'),
      );
      expect(loop.error, MembershipError.cycle);

      // Nested collections: B in A, then A in B is a loop.
      await service.setHome(member: _c('B'), collection: _c('A'));
      expect((await service.setHome(member: _c('A'), collection: _c('B'))).error,
          MembershipError.cycle);
      expect(memberships('Solducci'), isEmpty);
    });

    test('removeMember deletes the membership', () async {
      final a = _e('a');
      await service.setHome(member: a, collection: _c('home'));
      await service.removeMember(memberId: 'a', collectionId: 'home');
      expect(memberships('a'), isEmpty);
    });
  });

  group('EntityVitrineCubit collections', () {
    late InMemoryEntities entities;
    late InMemoryRelations relations;

    EntityVitrineCubit cubitFor(String id) => EntityVitrineCubit(
          entityId: id,
          entityRepository: entities,
          relationRepository: relations,
          overlayRepository: _NoOverlays(),
          currentUserId: 'u',
        );

    setUp(() {
      entities = InMemoryEntities();
      relations = InMemoryRelations();
      for (final e in [_e('LifeOS', SemanticRole.project), _c('Moduli'), _c('Letture'), _e('Libro')]) {
        entities.store[e.id] = e;
      }
    });

    test('catalogues an entity and shows its home first', () async {
      final cubit = cubitFor('LifeOS');
      await cubit.load();
      expect(await cubit.catalogIn(entities.store['Letture']!, asHome: false), isTrue);
      expect(await cubit.catalogIn(entities.store['Moduli']!), isTrue);

      final memberships = cubit.state.collectionMemberships;
      expect(memberships.map((m) => m.entity.id), ['Moduli', 'Letture']);
      expect(memberships.first.relation.metadata['home'], isTrue);
      expect(cubit.state.nonHierarchicalConnections, isEmpty);
      await cubit.close();
    });

    test('a collection lists, adds and removes members', () async {
      final cubit = cubitFor('Letture');
      await cubit.load();
      expect(await cubit.addCollectionMember(entities.store['Libro']!), isTrue);
      expect(cubit.state.collectionMembers.single.entity.id, 'Libro');

      final candidates = await cubit.loadPickerCandidates(collections: false);
      expect(candidates.map((e) => e.id), ['Libro', 'LifeOS']);

      expect(await cubit.removeMembership(cubit.state.collectionMembers.single), isTrue);
      expect(cubit.state.collectionMembers, isEmpty);
      await cubit.close();
    });

    test('creates a collection and makes it the home', () async {
      final cubit = cubitFor('Libro');
      await cubit.load();
      expect(await cubit.createCollectionAndCatalog('Da leggere'), isTrue);
      final home = cubit.state.collectionMemberships.single;
      expect(home.entity.title, 'Da leggere');
      expect(home.entity.isCollection, isTrue);
      await cubit.close();
    });

    test('refuses a loop with a readable message', () async {
      relations.store.add(_partOf('Moduli', 'LifeOS'));
      final cubit = cubitFor('LifeOS');
      await cubit.load();
      expect(await cubit.catalogIn(entities.store['Moduli']!), isFalse);
      expect(cubit.state.errorMessage, contains('anello'));
      await cubit.close();
    });
  });
}
