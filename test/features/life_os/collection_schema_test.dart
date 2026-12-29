import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:solducci/features/life_os/domain/capture/capture_reader.dart';
import 'package:solducci/features/life_os/domain/capture/tag_resolver.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/domain/repositories/repositories.dart';
import 'package:solducci/features/life_os/domain/services/collection_schema.dart';
import 'package:solducci/features/life_os/domain/services/seed_capture_service.dart';
import 'package:solducci/features/life_os/presentation/controllers/entity_vitrine_cubit.dart';
import 'package:solducci/features/life_os/presentation/widgets/capture_symbol_bar.dart';
import 'package:solducci/features/life_os/presentation/widgets/collection_schema_panel.dart';

import 'support/in_memory_repos.dart';

class _NoOverlays implements UserEntityOverlayRepository {
  @override
  Future<UserEntityOverlay?> getOverlay(String entityId) async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

LifeEntity _e(String id, {SemanticRole role = SemanticRole.project, List<EntityProperty> props = const []}) =>
    LifeEntity(
      id: id,
      userId: 'u',
      title: id,
      semanticRole: role,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
      properties: props,
    );

EntityProperty _p(String key, String label, Object value, [PropertyType type = PropertyType.text]) =>
    EntityProperty(key: key, label: label, value: value, type: type);

const _schema = CollectionSchema(typeName: 'Modulo', fields: [
  SchemaField(key: 'owner', label: 'Responsabile'),
  SchemaField(key: 'citta_natale', label: 'Città natale'),
  SchemaField(key: 'peso', label: 'Peso', type: PropertyType.number),
]);

void main() {
  group('CollectionSchema', () {
    test('lives in the collection metadata, round-trip and removal', () {
      final collection = _e('Moduli', role: SemanticRole.collection)
          .copyWith(customMetadata: const {'altro': 1});
      final stored = _schema.applyTo(collection);
      expect(stored.customMetadata['altro'], 1);
      expect(CollectionSchema.of(stored), _schema);
      final cleared = CollectionSchema.empty.applyTo(stored);
      expect(cleared.customMetadata.containsKey(CollectionSchema.metadataKey), isFalse);
      expect(CollectionSchema.of(_e('x')), CollectionSchema.empty);
    });

    test('malformed fields are skipped', () {
      final e = _e('c').copyWith(customMetadata: {
        CollectionSchema.metadataKey: {
          'type': '  ',
          'fields': [
            {'key': 'a', 'label': 'A', 'type': 'number'},
            {'label': 'senza chiave'},
            'testo',
          ],
        },
      });
      expect(CollectionSchema.of(e), const CollectionSchema(fields: [
        SchemaField(key: 'a', label: 'A', type: PropertyType.number),
      ]));
    });

    test('edits: add, replace, remove, type', () {
      var s = CollectionSchema.empty.withField(SchemaField.named('Città natale'));
      expect(s.fields.single.key, 'citta_natale');
      s = s.withField(const SchemaField(key: 'citta_natale', label: 'Città', type: PropertyType.url));
      expect(s.fields.single.label, 'Città');
      expect(s.withType(' Persona ').typeName, 'Persona');
      expect(s.withType('').typeName, isNull);
      expect(s.withoutField('citta_natale').isEmpty, isTrue);
    });

    test('missing fields and capture lines', () {
      final member = _e('LifeOS', props: [_p('owner', 'Responsabile', 'Ale'), _p('peso', 'Peso', '  ')]);
      expect(_schema.missingFor(member).map((f) => f.key), ['citta_natale', 'peso']);
      expect(_schema.captureLines(), ['#Responsabile:', '#"Città natale":', '#Peso:']);
      expect(_schema.captureLines(writtenKeys: ['responsabile', 'citta_natale']), ['#Peso:']);
    });

    test('suggest: keys shared by enough members, labels excluded', () {
      final members = [
        _e('a', props: [_p('owner', 'Responsabile', 'x'), _p('labels', 'Etichette', 'y'), _p('raro', 'Raro', 1)]),
        _e('b', props: [_p('owner', 'Responsabile', 'z'), _p('peso', 'Peso', 3, PropertyType.number)]),
        _e('c', props: [_p('peso', 'Peso', 4, PropertyType.number), _p('owner', 'Responsabile', 'w')]),
        _e('d'),
      ];
      expect(CollectionSchema.suggest(members), const [
        SchemaField(key: 'owner', label: 'Responsabile'),
        SchemaField(key: 'peso', label: 'Peso', type: PropertyType.number),
      ]);
      expect(
        CollectionSchema.suggest(members, existing: const CollectionSchema(fields: [SchemaField(key: 'owner', label: 'R')])),
        const [SchemaField(key: 'peso', label: 'Peso', type: PropertyType.number)],
      );
      expect(CollectionSchema.suggest([members.first]), isEmpty);
    });
  });

  group('Capture with a schema', () {
    test('#Key: with nothing after is a key to fill in, and adds nothing', () {
      final r = CaptureReader.read('<Moduli\nTitolo\n#Stato:\n#"Città natale":\nnota #Peso: qui');
      expect([for (final t in r.tags) (t.key, t.value)], [('Stato', ''), ('Città natale', ''), (null, 'Peso')],
          reason: 'inside a sentence the colon is punctuation');
      expect(r.body.map((l) => l.text), ['nota #Peso: qui']);
      expect(const TagResolver().resolve(r.tags.take(2)).isEmpty, isTrue);
    });

    test('fields of the home collection become its properties', () async {
      final entities = InMemoryEntities();
      final relations = InMemoryRelations();
      entities.store['mod'] = _schema.applyTo(_e('Moduli', role: SemanticRole.collection).copyWith(id: 'mod'));
      await SeedCaptureService(entityRepository: entities, relationRepository: relations).capture(SeedDraft(
        seedId: 's',
        userId: 'u',
        title: '<Moduli\nLifeOS\n#Responsabile:Ale\n#Peso:2,5\n#"Città natale":',
      ));
      final seed = entities.store['s']!;
      expect([for (final p in seed.properties) (p.key, p.value, p.type)], [
        ('owner', 'Ale', PropertyType.text),
        ('peso', 2.5, PropertyType.number),
      ]);
      expect(relations.store.single.relationType, RelationType.memberOf);
    });

    test('the bar offers the missing lines of the named collection', () {
      final collections = [
        _schema.applyTo(_e('Moduli', role: SemanticRole.collection)),
        _e('Letture', role: SemanticRole.collection),
      ];
      final offer = CaptureSymbols.schemaLinesFor('<moduli\nLifeOS\n#Peso:3', collections)!;
      expect(offer.collection.title, 'Moduli');
      expect(offer.lines, ['#Responsabile:', '#"Città natale":']);
      expect(CaptureSymbols.schemaLinesFor('<Letture\nLibro', collections), isNull);
      expect(CaptureSymbols.schemaLinesFor('<Nessuna\nx', collections), isNull);
      expect(CaptureSymbols.schemaLinesFor('Senza collezione', collections), isNull);

      final v = CaptureSymbols.appendLines(
        const TextEditingValue(text: '<Moduli\nLifeOS'),
        offer.lines,
      );
      expect(v.text, '<Moduli\nLifeOS\n#Responsabile:\n#"Città natale":');
      expect(v.selection.baseOffset, '<Moduli\nLifeOS\n#Responsabile:'.length);
    });
  });

  group('EntityVitrineCubit schema', () {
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
      for (final e in [
        _e('Moduli', role: SemanticRole.collection),
        _e('A', props: [_p('owner', 'Responsabile', 'x')]),
        _e('B', props: [_p('owner', 'Responsabile', 'y')]),
      ]) {
        entities.store[e.id] = e;
      }
    });

    test('a collection suggests, saves and shows its schema', () async {
      final cubit = cubitFor('Moduli');
      await cubit.load();
      await cubit.addCollectionMember(entities.store['A']!);
      await cubit.addCollectionMember(entities.store['B']!);
      expect(cubit.suggestedFields.single.key, 'owner');
      expect(await cubit.saveSchema(cubit.schema.withField(cubit.suggestedFields.single)), isTrue);
      expect(CollectionSchema.of(entities.store['Moduli']!).fields.single.label, 'Responsabile');
      expect(cubit.suggestedFields, isEmpty);
      await cubit.close();
    });

    test('a member sees and fills the fields of its home collection', () async {
      entities.store['Moduli'] = _schema.applyTo(entities.store['Moduli']!);
      final cubit = cubitFor('A');
      await cubit.load();
      expect(cubit.homeWithSchema, isNull, reason: 'not catalogued yet');
      await cubit.catalogIn(entities.store['Moduli']!);
      final home = cubit.homeWithSchema!;
      expect(CollectionSchema.of(home).missingFor(cubit.state.entity!).map((f) => f.key), ['citta_natale', 'peso']);
      expect(await cubit.fillField(_schema.fields[2], '4,5'), isTrue);
      expect(await cubit.fillField(_schema.fields[1], '  '), isFalse);
      final peso = entities.store['A']!.properties.firstWhere((p) => p.key == 'peso');
      expect((peso.value, peso.type), (4.5, PropertyType.number));
      await cubit.close();
    });
  });

  group('UI', () {
    testWidgets('schema panel adopts a suggestion and adds a field', (tester) async {
      CollectionSchema? changed;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: CollectionSchemaPanel(
            schema: const CollectionSchema(fields: [SchemaField(key: 'peso', label: 'Peso')]),
            suggestions: const [SchemaField(key: 'owner', label: 'Responsabile')],
            onChanged: (s) => changed = s,
          ),
        ),
      ));
      expect(find.text('Solo cartella · tocca per dare un tipo'), findsOneWidget);
      await tester.tap(find.byKey(const Key('schema_suggestion_owner')));
      expect(changed!.fields.map((f) => f.key), ['peso', 'owner']);

      await tester.tap(find.byKey(const Key('schema_add_field')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('schema_field_label')), 'Città natale');
      await tester.tap(find.text('Numero'));
      await tester.pump();
      await tester.tap(find.byKey(const Key('schema_field_save')));
      await tester.pumpAndSettle();
      expect(changed!.fields.last, const SchemaField(key: 'citta_natale', label: 'Città natale', type: PropertyType.number));
    });

    testWidgets('fields to fill ask for a value', (tester) async {
      final filled = <(String, String)>[];
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SchemaFieldsToFill(
            collection: _schema.applyTo(_e('Moduli', role: SemanticRole.collection)),
            missing: _schema.fields.take(1).toList(),
            onFill: (f, v) async {
              filled.add((f.key, v));
              return true;
            },
          ),
        ),
      ));
      expect(find.text('Modulo · Moduli'), findsOneWidget);
      await tester.tap(find.byKey(const Key('fill_owner')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('schema_text_field')), 'Ale');
      await tester.tap(find.byKey(const Key('schema_text_save')));
      await tester.pumpAndSettle();
      expect(filled, [('owner', 'Ale')]);
    });

    testWidgets('capture feedback offers the schema lines', (tester) async {
      List<String>? added;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: CaptureFeedback(
            text: '<Moduli\nLifeOS',
            onEscape: (_) {},
            collections: [_schema.applyTo(_e('Moduli', role: SemanticRole.collection))],
            onAddLines: (lines) => added = lines,
          ),
        ),
      ));
      expect(find.text('+ Campi di Moduli (3)'), findsOneWidget);
      await tester.tap(find.byKey(const Key('capture_schema_fields')));
      expect(added, _schema.captureLines());
    });
  });
}
