import 'package:flutter_test/flutter_test.dart';
import 'package:solducci/features/life_os/domain/capture/capture_reader.dart';
import 'package:solducci/features/life_os/domain/capture/tag_resolver.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/domain/services/seed_capture_service.dart';

import 'support/in_memory_repos.dart';

TagResolution _resolve(String text, {List<PropertyTemplate> templates = const []}) =>
    TagResolver(templates: templates).resolve(CaptureReader.read(text).tags);

EntityProperty? _prop(TagResolution r, String key) =>
    r.properties.where((p) => p.key == key).firstOrNull;

LifeEntity _seed(String title) => LifeEntity(
      id: 's',
      userId: 'u',
      title: title,
      semanticRole: SemanticRole.seed,
      currentMode: OperationMode.exploration,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );

void main() {
  group('TagResolver: 1. aliases of existing fields', () {
    test('state aliases, in any spelling', () {
      for (final text in ['#InCorso', '#in_corso', '#"in corso"', '#IN-CORSO', '#Attivo']) {
        expect(_resolve('x $text').lifecycleState, LifecycleState.active, reason: text);
      }
      expect(_resolve('x #Pausa').lifecycleState, LifecycleState.paused);
      expect(_resolve('x #Fatto').lifecycleState, LifecycleState.completed);
      expect(_resolve('x #Archiviato').lifecycleState, LifecycleState.archived);
    });

    test('posture aliases', () {
      expect(_resolve('x #Esplorazione').mode, OperationMode.exploration);
      expect(_resolve('x #Esecuzione').mode, OperationMode.execution);
      expect(_resolve('x #Pratica').mode, OperationMode.practice);
      expect(_resolve('x #Riflessione').mode, OperationMode.reflection);
    });
  });

  group('TagResolver: 2. values of a known scale', () {
    test('#Importante becomes Priorità: Importante', () {
      final r = _resolve('x #importante');
      final p = _prop(r, 'priority')!;
      expect(p.label, 'Priorità');
      expect(p.value, 'Importante');
      expect(r.labels, isEmpty);
    });
  });

  group('TagResolver: 3. explicit key and value', () {
    test('a scale by its label, accents optional, value normalised', () {
      expect(_prop(_resolve('x #Priorità:alta'), 'priority')!.value, 'Alta');
      expect(_prop(_resolve('x #Priorita:Alta'), 'priority')!.value, 'Alta');
      expect(_prop(_resolve('x #Priorità:"Da vedere"'), 'priority')!.value, 'Da vedere');
    });

    test('state and posture by key', () {
      final r = _resolve('x #Stato:Pausa #Postura:Esecuzione');
      expect(r.lifecycleState, LifecycleState.paused);
      expect(r.mode, OperationMode.execution);
      expect(r.properties, isEmpty);
    });

    test('a key of a role template reaches the existing property', () {
      const templates = [
        PropertyTemplate(key: 'goal', label: 'Obiettivo', placeholder: ''),
        PropertyTemplate(key: 'size', label: 'Taglia', placeholder: '', defaultType: PropertyType.number),
      ];
      final r = _resolve('x #Obiettivo:"Lanciare la beta" #Taglia:3', templates: templates);
      expect(_prop(r, 'goal')!.value, 'Lanciare la beta');
      expect(_prop(r, 'goal')!.label, 'Obiettivo');
      expect(_prop(r, 'size')!.value, 3);
      expect(_prop(r, 'size')!.type, PropertyType.number);
    });

    test('any other key becomes a property; numbers are numbers', () {
      final r = _resolve('x #Budget:12,50 #"Città natale":Roma');
      final budget = _prop(r, 'budget')!;
      expect(budget.value, 12.5);
      expect(budget.type, PropertyType.number);
      final city = _prop(r, 'citta_natale')!;
      expect(city.label, 'Città natale');
      expect(city.value, 'Roma');
    });

    test('the last tag for a key wins', () {
      expect(_prop(_resolve('x #Bassa #Priorità:Urgente'), 'priority')!.value, 'Urgente');
    });
  });

  group('TagResolver: 4. free labels', () {
    test('anything else is a label, without repeats', () {
      final r = _resolve('x #Lettura #Estate #lettura');
      expect(r.labels, ['Lettura', 'Estate']);
      expect(r.lifecycleState, isNull);
    });
  });

  group('TagResolution.applyTo', () {
    test('sets fields, replaces same-key properties, merges labels', () {
      final entity = _seed('x').copyWith(properties: const [
        EntityProperty(key: 'priority', label: 'Priorità', value: 'Bassa'),
        EntityProperty(key: 'labels', label: 'Etichette', value: 'Estate'),
      ]);
      final out = _resolve('x #Pausa #Riflessione #Alta #estate #Libri').applyTo(entity);
      expect(out.lifecycleState, LifecycleState.paused);
      expect(out.currentMode, OperationMode.reflection);
      expect(out.properties.firstWhere((p) => p.key == 'priority').value, 'Alta');
      expect(out.properties.firstWhere((p) => p.key == 'labels').value, 'Estate, Libri');
    });

    test('no tags: the entity is returned unchanged', () {
      final entity = _seed('x');
      expect(identical(_resolve('x').applyTo(entity), entity), isTrue);
    });
  });

  group('CaptureReader.withoutTags', () {
    test('title and header tags go, tag-only lines go, body sentences keep theirs', () {
      expect(CaptureReader.withoutTags('#InCorso\nLifeOS #Importante del mese'), 'LifeOS del mese');
      expect(
        CaptureReader.withoutTags('LifeOS\n#Alta #Pausa\nDa rivedere #Urgente.'),
        'LifeOS\nDa rivedere #Urgente.',
      );
      expect(CaptureReader.withoutTags('Nessun tag qui'), 'Nessun tag qui');
      expect(CaptureReader.withoutTags('C# e # Titolo'), 'C# e # Titolo');
    });
  });

  group('SeedCaptureService applies tags', () {
    test('withTags: tags applied and taken out of the title', () {
      final out = SeedCaptureService.withTags(_seed('Rivedere il budget #Importante #Esecuzione'));
      expect(out.title, 'Rivedere il budget');
      expect(out.currentMode, OperationMode.execution);
      expect(out.properties.single.value, 'Importante');
    });

    test('withTags: the backslash of an escaped symbol is not stored', () {
      final plain = SeedCaptureService.withTags(_seed(r'\#1 in classifica'));
      expect((plain.title, plain.properties.length), ('#1 in classifica', 0));
      final tagged = SeedCaptureService.withTags(_seed(r'\#1 in classifica #Alta'));
      expect((tagged.title, tagged.properties.length), ('#1 in classifica', 1));
    });

    test('withTags: a title made only of tags is kept as written', () {
      final entity = _seed('#Importante');
      expect(identical(SeedCaptureService.withTags(entity), entity), isTrue);
    });

    test('capture stores the seed with its tags applied', () async {
      final entities = InMemoryEntities();
      final service = SeedCaptureService(entityRepository: entities);
      final result = await service.capture(
        const SeedDraft(seedId: 'n1', title: 'Chiamare Marco #Pausa #Lavoro'),
      );
      final stored = entities.store['n1']!;
      expect(result.seed!.title, 'Chiamare Marco');
      expect(stored.title, 'Chiamare Marco');
      expect(stored.lifecycleState, LifecycleState.paused);
      expect(stored.properties.single.key, 'labels');
      expect(stored.properties.single.value, 'Lavoro');

      // A retry with the same draft completes the same seed.
      await service.capture(
        const SeedDraft(seedId: 'n1', title: 'Chiamare Marco #Pausa #Lavoro'),
        isRetry: true,
      );
      expect(entities.store, hasLength(1));
    });
  });
}
