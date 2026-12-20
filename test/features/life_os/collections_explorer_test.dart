import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/presentation/views/life_os_explorer_view.dart';

import 'support/in_memory_repos.dart';

LifeEntity _e(String id, SemanticRole role, int day) => LifeEntity(
      id: id,
      userId: 'u',
      title: id,
      semanticRole: role,
      createdAt: DateTime(2026, 1, day),
      updatedAt: DateTime(2026, 1, day),
    );

EntityRelation _rel(String source, String target, RelationType type, {bool home = false}) =>
    EntityRelation(
      id: '$source-$target',
      userId: 'u',
      sourceId: source,
      targetType: TargetType.entity,
      targetId: target,
      relationType: type,
      metadata: type == RelationType.memberOf ? {'home': home} : const {},
      createdAt: DateTime(2026),
    );

void main() {
  late InMemoryEntities entities;
  late InMemoryRelations relations;

  setUp(() {
    entities = InMemoryEntities();
    relations = InMemoryRelations();
    for (final e in [
      _e('Solducci', SemanticRole.project, 1),
      _e('Moduli', SemanticRole.collection, 2),
      _e('LifeOS', SemanticRole.project, 3),
      _e('Un seme', SemanticRole.seed, 4),
    ]) {
      entities.store[e.id] = e;
    }
    relations.store.addAll([
      _rel('Moduli', 'Solducci', RelationType.partOf),
      _rel('LifeOS', 'Moduli', RelationType.memberOf, home: true),
    ]);
  });

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: LifeOsExplorerView(entityRepository: entities, relationRepository: relations),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('roots view: only roots on top, Base collections at the bottom', (tester) async {
    await pump(tester);

    expect(find.text('COLLEZIONI BASE'), findsOneWidget);
    expect(find.byKey(const Key('base_collection_project')), findsOneWidget);
    expect(find.byKey(const Key('base_collection_seed')), findsOneWidget);
    expect(find.byKey(const Key('base_collection_collection')), findsNothing);
    // Moduli lives inside Solducci and LifeOS inside Moduli: no path rows here.
    expect(find.text('Solducci › Moduli'), findsNothing);
  });

  testWidgets('in linea: no collections, paths shown, seeds can be hidden', (tester) async {
    await pump(tester);
    await tester.tap(find.text('In linea'));
    await tester.pumpAndSettle();

    expect(find.text('Solducci › Moduli'), findsOneWidget);
    expect(find.text('Moduli'), findsNothing);
    expect(find.text('Un seme'), findsOneWidget);

    await tester.tap(find.text('Con i semi'));
    await tester.pumpAndSettle();
    expect(find.text('Un seme'), findsNothing);
  });

  testWidgets('a Base collection opens the in linea view filtered by nature', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(const Key('base_collection_seed')));
    await tester.pumpAndSettle();

    expect(find.text('Un seme'), findsOneWidget);
    expect(find.text('LifeOS'), findsNothing);
    expect(find.text('COLLEZIONI BASE'), findsNothing);
  });
}
