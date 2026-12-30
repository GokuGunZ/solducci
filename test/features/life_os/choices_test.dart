import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solducci/features/life_os/domain/capture/capture_choices.dart';
import 'package:solducci/features/life_os/domain/capture/capture_reader.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/domain/services/collection_schema.dart';
import 'package:solducci/features/life_os/domain/services/seed_capture_service.dart';
import 'package:solducci/features/life_os/external_capture/capture_controller.dart';
import 'package:solducci/features/life_os/external_capture/capture_session.dart';
import 'package:solducci/features/life_os/external_capture/capture_store.dart';
import 'package:solducci/features/life_os/external_capture/fixed_infinity.dart';
import 'package:solducci/features/life_os/presentation/widgets/chained_capture_overlay.dart';
import 'package:solducci/features/life_os/presentation/widgets/choice_picker.dart';
import 'package:solducci/features/life_os/presentation/widgets/dynamic_capture_bar.dart';
import 'package:solducci/features/life_os/presentation/widgets/keyboard_dock.dart';
import 'package:solducci/features/life_os/presentation/widgets/symbol_input.dart';

import 'external_capture_fakes.dart';
import 'support/in_memory_repos.dart';

class _User implements CaptureIdentity {
  @override
  Future<String?> currentUserId() async => 'user-1';

  @override
  CaptureSessionFailure? get lastFailure => null;

  @override
  void reset() {}
}

LifeEntity _entity(
  String id,
  String title, {
  SemanticRole role = SemanticRole.seed,
  List<EntityProperty> properties = const [],
}) =>
    LifeEntity(
      id: id,
      userId: 'user-1',
      title: title,
      semanticRole: role,
      properties: properties,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );

EntityProperty _property(String key, String label, Object value) =>
    EntityProperty(key: key, label: label, value: value);

void main() {
  final trips = const CollectionSchema(fields: [
    SchemaField(key: 'mezzo', label: 'Mezzo'),
  ]).applyTo(_entity('viaggi', 'Viaggi', role: SemanticRole.collection));
  final all = [
    _entity('grecia', 'Grecia', role: SemanticRole.project, properties: [
      _property('labels', 'Etichette', 'estate, mare'),
      _property('mezzo', 'Mezzo', 'Traghetto'),
      _property('citta_natale', 'Città natale', 'La Spezia'),
    ]),
    _entity('sardegna', 'Sardegna', properties: [
      _property('labels', 'Etichette', 'mare'),
      _property('mezzo', 'Mezzo', 'traghetto'),
    ]),
    trips,
    _entity('libri', 'Libri di casa', role: SemanticRole.collection),
  ];

  group('what is being written', () {
    ChoiceTrigger? at(String text) => ChoiceTrigger.at(text, text.length);

    test('every symbol, from the symbol alone', () {
      for (final symbol in ['@', '<', '#', '!', '~']) {
        expect(at(symbol), ChoiceTrigger(symbol, 0, ''), reason: symbol);
        expect(at('$symbol '), isNull, reason: 'left with a space');
        expect(at('a$symbol'), isNull, reason: 'inside a word');
      }
      expect(at('T #Al'), const ChoiceTrigger('#', 2, 'Al'));
      expect(at('T #Stato:'), const ChoiceTrigger('#', 2, '', key: 'Stato'));
      expect(at('T #"Città natale":La'), const ChoiceTrigger('#', 2, 'La', key: 'Città natale'));
      expect(at('<"Libri di'), const ChoiceTrigger('<', 0, 'Libri di'));
      expect(at('<"Libri"'), isNull, reason: 'closed');
      expect(at('@Casa/Li'), const ChoiceTrigger('<', 5, 'Li'));
      expect(at('##'), isNull);
    });

    test('only where it would be read', () {
      bool read(String text) => at(text)!.isRead(text, ChoiceTrigger.readCapture);
      expect(read('<'), isTrue);
      expect(read('@Casa <'), isTrue);
      expect(read('!idea\n~'), isTrue);
      expect(read('Titolo\n---\n<'), isTrue);
      expect(read('Se a <'), isFalse);
      expect(read('Titolo\n!'), isFalse);
      expect(read('Titolo\n?Domanda #'), isTrue);
    });
  });

  group('the choices', () {
    List<String> labels(String text, {CollectionSchema schema = CollectionSchema.empty}) => [
          for (final c in CaptureChoices.of(
            ChoiceTrigger.at(text, text.length)!,
            entities: all,
            collections: [for (final e in all) if (e.isCollection) e],
            schema: schema,
          ))
            c.label,
        ];

    test('natures and postures, all of those the reader knows', () {
      expect(labels('!'),
          ['Seme', 'Idea', 'Progetto', 'Pratica', 'Conoscenza', 'Entità', 'Collezione']);
      expect(labels('~'), ['Esplorazione', 'Esecuzione', 'Pratica', 'Riflessione']);
      expect(labels('!pro'), ['Progetto']);
      expect(labels('!project'), ['Progetto']);
      expect(labels('!niente'), isEmpty);
      for (final symbol in ['!', '~']) {
        for (final c in CaptureChoices.of(ChoiceTrigger(symbol, 0, ''))) {
          final values = CaptureReader.read('${c.written}\nT');
          expect(symbol == '!' ? values.nature : values.posture, c.nature ?? c.posture);
        }
      }
    });

    test('states, priorities, properties and labels in use', () {
      expect(labels('T #'), [
        'In corso', 'In pausa', 'Concluso', 'Archiviato', //
        'Bassa', 'Media', 'Alta', 'Importante', 'Urgente', //
        'Mezzo', 'Città natale', 'mare', 'estate',
      ]);
      expect(labels('T #stato'), ['In corso', 'In pausa', 'Concluso', 'Archiviato']);
      expect(labels('T #al'), ['Alta', 'Città natale']);
      expect(labels('T #a').first, 'Archiviato', reason: 'starts like it');
      expect(labels('T #', schema: CollectionSchema.of(trips)).first, 'Mezzo');
      expect(labels('T #', schema: CollectionSchema.of(trips)).where((l) => l == 'Mezzo'), hasLength(1));
    });

    test('the values of a key', () {
      expect(labels('T #Stato:'), ['In corso', 'In pausa', 'Concluso', 'Archiviato']);
      expect(labels('T #Priorità:U'), ['Urgente']);
      expect(labels('T #Postura:es'), ['Esplorazione', 'Esecuzione', 'Riflessione']);
      expect(labels('T #Mezzo:'), ['Traghetto'], reason: 'once, whatever the case');
      expect(labels('T #Colore:'), isEmpty);
    });

    test('collections, and a new one', () {
      expect(labels('<'), ['Viaggi', 'Libri di casa']);
      expect(labels('<li'), ['Libri di casa', 'li']);
      expect(labels('<viaggi'), ['Viaggi']);
      final created = CaptureChoices.of(const ChoiceTrigger('<', 0, 'Due parole'), collections: all).single;
      expect((created.isNew, created.written), (true, '<"Due parole"'));
      expect(CaptureChoices.of(const ChoiceTrigger('<', 0, ''), collections: null), isEmpty);
    });

    test('what is written is read back as the same value', () {
      for (final (text, key) in const [('T #Mezzo:', 'Mezzo'), ('T #"Città natale":', 'Città natale')]) {
        for (final c in CaptureChoices.of(ChoiceTrigger.at(text, text.length)!, entities: all)) {
          final tag = CaptureReader.read('T ${c.written}').tags.single;
          expect((tag.key, tag.value), (key, c.label));
        }
      }
    });
  });

  final field = find.byType(TextField);

  /// The value of the field. By its controller: the test keyboard drops new lines.
  Future<void> type(WidgetTester tester, String text) async {
    await tester.showKeyboard(field.last);
    tester.widget<TextField>(field.last).controller!.value =
        TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length));
    await tester.pumpAndSettle();
  }

  String written(WidgetTester tester) => tester.widget<TextField>(field.last).controller!.text;

  Finder row(String label) =>
      find.descendant(of: find.byType(ChoicePicker), matching: find.text(label));

  Future<void> pick(WidgetTester tester, String label) async {
    await tester.ensureVisible(row(label));
    await tester.pumpAndSettle();
    await tester.tap(row(label));
    await tester.pumpAndSettle();
  }

  group('in the capture bar', () {
    late List<SeedSubmission> sent;

    Future<void> bar(WidgetTester tester) async {
      sent = [];
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: DynamicCaptureBar(
            availableEntities: all,
            collections: [for (final e in all) if (e.isCollection) e],
            onSubmit: (s) async {
              sent.add(s);
              return true;
            },
          ),
        ),
      ));
    }

    testWidgets('the list opens at the symbol, follows the text, completes it', (tester) async {
      await bar(tester);
      await type(tester, '!');
      expect(row('Progetto'), findsOneWidget);
      expect(row('Idea'), findsOneWidget);
      await type(tester, '!pro');
      expect(row('Idea'), findsNothing);
      await pick(tester, 'Progetto');
      expect(written(tester), '!progetto ');
      expect(find.byType(ChoicePicker), findsNothing);
      expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue);

      await type(tester, '!progetto ~');
      await pick(tester, 'Esecuzione');
      await type(tester, '${written(tester)}Grecia #al');
      await pick(tester, 'Alta');
      expect(written(tester), '!progetto ~esecuzione Grecia #Alta ');
    });

    testWidgets('a key opens the list of its values', (tester) async {
      await bar(tester);
      await type(tester, 'Grecia #mez');
      await pick(tester, 'Mezzo');
      expect(written(tester), 'Grecia #Mezzo:');
      await pick(tester, 'Traghetto');
      expect(written(tester), 'Grecia #Mezzo:Traghetto ');
    });

    testWidgets('a collection becomes its chip, like a link', (tester) async {
      await bar(tester);
      await type(tester, '<');
      await pick(tester, 'Libri di casa');
      expect(written(tester), '');
      expect(find.byKey(const Key('capture_chosen_collection')), findsOneWidget);
      await type(tester, 'Dune');
      await tester.tap(find.byIcon(Icons.arrow_upward_rounded));
      await tester.pumpAndSettle();
      expect(sent.single.mentions.single.entityId, 'libri');
      expect(sent.single.mentions.single.relationType, RelationType.memberOf);
    });

    testWidgets('a collection that is not there can still be created', (tester) async {
      await bar(tester);
      await type(tester, '<"Film visti');
      expect(find.text('Nuova'), findsOneWidget);
      await pick(tester, 'Film visti');
      expect(written(tester), '<"Film visti" ');
      expect(find.byKey(const Key('capture_new_collection')), findsOneWidget);
    });

    testWidgets('the fields of the collection come first', (tester) async {
      await bar(tester);
      await type(tester, '<Viaggi\nGrecia #');
      final rows = tester.widget<ChoicePicker>(find.byType(ChoicePicker)).choices;
      expect((rows.first.label, rows.first.hint), ('Mezzo', 'Campo'));
    });

    testWidgets('nothing that fits: no list, and it is sent as written', (tester) async {
      await bar(tester);
      await type(tester, 'Grecia #nuovissima');
      expect(tester.widget<ChoicePicker>(find.byType(ChoicePicker)).choices, isEmpty);
      expect(tester.getSize(find.byType(ChoicePicker)).height, 0);
      await tester.tap(find.byIcon(Icons.arrow_upward_rounded));
      await tester.pumpAndSettle();
      expect(sent.single.text, 'Grecia #nuovissima');
    });

    testWidgets('no list for a symbol that is only text', (tester) async {
      await bar(tester);
      for (final text in ['Se a <', 'Ciao !', 'Circa ~', 'C#', 'Titolo\n!']) {
        await type(tester, text);
        expect(find.byType(ChoicePicker), findsNothing, reason: text);
      }
    });

    testWidgets('the key of the bar opens it too', (tester) async {
      tester.view
        ..physicalSize = const Size(800, 800)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        builder: (_, child) => KeyboardDock(child: child!),
        home: Scaffold(body: DynamicCaptureBar(availableEntities: all, collections: [trips])),
      ));
      await tester.showKeyboard(field);
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('capture_symbol_~')));
      await tester.pumpAndSettle();
      expect(row('Riflessione'), findsOneWidget);
    });
  });

  group('in the other fields', () {
    Future<SymbolInput> form(WidgetTester tester, SymbolInput Function(SymbolSource) create) async {
      final input = create(SymbolSource(load: () async => all));
      addTearDown(input.dispose);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: SymbolField(input: input, targetName: 'X', maxLines: null)),
      ));
      return input;
    }

    testWidgets('adding to an entity', (tester) async {
      await form(tester, SymbolInput.add);
      for (final (symbol, label) in const [
        ('<', 'Viaggi'),
        ('!', 'Idea'),
        ('~', 'Pratica'),
        ('#', 'In corso'),
        ('#Mezzo:', 'Traghetto'),
      ]) {
        await type(tester, symbol);
        expect(row(label), findsOneWidget, reason: symbol);
      }
    });

    testWidgets('a saved text: only for a symbol written now', (tester) async {
      final input =
          await form(tester, (s) => SymbolInput.edit(s, CaptureField.description, 'Vedi #'));
      await tester.showKeyboard(field);
      input.text.selection = const TextSelection.collapsed(offset: 6);
      await tester.pumpAndSettle();
      expect(find.byType(ChoicePicker), findsNothing);
      await type(tester, 'Vedi # e #urg');
      await pick(tester, 'Urgente');
      expect(written(tester), 'Vedi # e #Urgente ');
    });
  });

  testWidgets('in the fixed bar', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view
      ..physicalSize = const Size(400, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final entities = InMemoryEntities()..store.addAll({for (final e in all) e.id: e});
    final bridge = AppCaptureBridge();
    final controller = CaptureController(
      session: _User(),
      store: CaptureStore.app(),
      destinationRepository: FakeDestinations(),
      entityRepository: entities,
      relationRepository: InMemoryRelations(),
      bridge: bridge,
    );
    final navigatorKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(
      navigatorKey: navigatorKey,
      builder: (_, child) => KeyboardDock(
        child: FixedInfinityFrame(
          navigatorKey: navigatorKey,
          routeChanges: ValueNotifier('/home'),
          currentPath: () => '/home',
          controller: () => controller,
          bridge: bridge,
          openEntity: (_) {},
          child: child!,
        ),
      ),
      home: const Scaffold(),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('fixed_infinity_field')));
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 330);
    await type(tester, '<');
    expect(row('Viaggi').hitTestable(), findsOneWidget);
    await type(tester, '!');
    await pick(tester, 'Idea');
    expect(written(tester), '!idea ');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('in the flow on a closed phone, over the keyboard', (tester) async {
    tester.view
      ..physicalSize = const Size(412, 480)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final seed = _entity('seme', 'Seme');
    final entities = InMemoryEntities()..store['seme'] = seed;
    await tester.pumpWidget(MaterialApp(
      builder: (_, child) => KeyboardDock(child: child!),
      home: Scaffold(
        body: ChainedCaptureOverlay(
          initialSeed: seed,
          availableEntities: all,
          collections: [trips],
          entityRepository: entities,
          relationRepository: InMemoryRelations(),
          onDismiss: () {},
        ),
      ),
    ));
    await tester.showKeyboard(field);
    tester.view.viewInsets = const FakeViewPadding(bottom: 190);
    await type(tester, '#');
    expect(row('In corso').hitTestable(), findsOneWidget);
    expect(field.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
