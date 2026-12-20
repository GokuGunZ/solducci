import 'package:solducci/features/life_os/domain/capture/capture_reader.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';

/// A scale of known values for one property (e.g. Priorità: Bassa … Urgente).
class TagScale {
  final String key;
  final String label;
  final List<String> values;

  const TagScale({required this.key, required this.label, required this.values});
}

/// What a set of `#tags` means for an entity. Pure.
class TagResolution {
  final LifecycleState? lifecycleState;
  final OperationMode? mode;

  /// Properties to set, by key (the last tag for a key wins).
  final List<EntityProperty> properties;

  /// Tags that matched nothing: kept as free labels.
  final List<String> labels;

  const TagResolution({
    this.lifecycleState,
    this.mode,
    this.properties = const [],
    this.labels = const [],
  });

  bool get isEmpty =>
      lifecycleState == null && mode == null && properties.isEmpty && labels.isEmpty;

  /// [entity] with these tags applied. Properties with the same key are
  /// replaced; labels are added to the `labels` property without repeats.
  LifeEntity applyTo(LifeEntity entity) {
    if (isEmpty) return entity;
    final byKey = {for (final p in entity.properties) p.key: p};
    for (final p in properties) {
      byKey[p.key] = p;
    }
    if (labels.isNotEmpty) {
      final existing = byKey[TagResolver.labelsKey]?.displayValue ?? '';
      final all = <String>[
        ...existing.split(',').map((l) => l.trim()).where((l) => l.isNotEmpty),
      ];
      for (final label in labels) {
        if (!all.any((l) => l.toLowerCase() == label.toLowerCase())) all.add(label);
      }
      byKey[TagResolver.labelsKey] = EntityProperty(
        key: TagResolver.labelsKey,
        label: TagResolver.labelsLabel,
        value: all.join(', '),
      );
    }
    return entity.copyWith(
      lifecycleState: lifecycleState ?? entity.lifecycleState,
      currentMode: mode != null ? () => mode : null,
      properties: byKey.values.toList(),
    );
  }
}

/// Turns `#tags` into fields, properties and labels, in the order of the spec
/// (§5.3):
/// 1. alias of an existing field (`#InCorso` → state active, `#Esplorazione`
///    → posture);
/// 2. value of a known scale (`#Importante` → Priorità: Importante);
/// 3. explicit key and value (`#Priorità:Alta`, `#Stato:Pausa`, `#Budget:200`);
/// 4. otherwise a free label.
///
/// Matching ignores case, spaces, `_`, `-` and accents, so `#InCorso`,
/// `#in_corso` and `#"in corso"` are the same. The dictionary is fixed for
/// now; [templates] (the role's property templates) let `#Obiettivo:x` reach
/// the existing `goal` property.
class TagResolver {
  final List<PropertyTemplate> templates;
  final List<TagScale> scales;

  const TagResolver({this.templates = const [], this.scales = defaultScales});

  static const labelsKey = 'labels';
  static const labelsLabel = 'Etichette';

  static const defaultScales = [
    TagScale(
      key: 'priority',
      label: 'Priorità',
      values: ['Bassa', 'Media', 'Alta', 'Importante', 'Urgente'],
    ),
  ];

  static const Map<String, LifecycleState> lifecycleAliases = {
    'incorso': LifecycleState.active,
    'attivo': LifecycleState.active,
    'attiva': LifecycleState.active,
    'active': LifecycleState.active,
    'pausa': LifecycleState.paused,
    'inpausa': LifecycleState.paused,
    'sospeso': LifecycleState.paused,
    'sospesa': LifecycleState.paused,
    'paused': LifecycleState.paused,
    'fatto': LifecycleState.completed,
    'fatta': LifecycleState.completed,
    'completato': LifecycleState.completed,
    'completata': LifecycleState.completed,
    'concluso': LifecycleState.completed,
    'conclusa': LifecycleState.completed,
    'done': LifecycleState.completed,
    'completed': LifecycleState.completed,
    'archiviato': LifecycleState.archived,
    'archiviata': LifecycleState.archived,
    'archived': LifecycleState.archived,
  };

  static const Map<String, OperationMode> modeAliases = {
    'esplorazione': OperationMode.exploration,
    'esplora': OperationMode.exploration,
    'exploration': OperationMode.exploration,
    'esecuzione': OperationMode.execution,
    'esegui': OperationMode.execution,
    'execution': OperationMode.execution,
    'pratica': OperationMode.practice,
    'practice': OperationMode.practice,
    'riflessione': OperationMode.reflection,
    'rifletti': OperationMode.reflection,
    'reflection': OperationMode.reflection,
  };

  static const _lifecycleKeys = {'stato', 'state', 'ciclo'};
  static const _modeKeys = {'postura', 'modo', 'modalita', 'mode'};

  TagResolution resolve(Iterable<CaptureTag> tags) {
    LifecycleState? lifecycle;
    OperationMode? mode;
    final properties = <String, EntityProperty>{};
    final labels = <String>[];

    for (final tag in tags) {
      final key = tag.key;
      if (key == null) {
        final n = normalize(tag.value);
        if (n.isEmpty) continue;
        final asLifecycle = lifecycleAliases[n];
        final asMode = modeAliases[n];
        final scale = _scaleWithValue(n);
        if (asLifecycle != null) {
          lifecycle = asLifecycle;
        } else if (asMode != null) {
          mode = asMode;
        } else if (scale != null) {
          properties[scale.key] = EntityProperty(
            key: scale.key,
            label: scale.label,
            value: scale.values.firstWhere((v) => normalize(v) == n),
          );
        } else if (!labels.any((l) => normalize(l) == n)) {
          labels.add(tag.value);
        }
        continue;
      }

      final nk = normalize(key);
      final value = tag.value.trim();
      if (nk.isEmpty || value.isEmpty) continue;
      if (_lifecycleKeys.contains(nk) && lifecycleAliases[normalize(value)] != null) {
        lifecycle = lifecycleAliases[normalize(value)];
        continue;
      }
      if (_modeKeys.contains(nk) && modeAliases[normalize(value)] != null) {
        mode = modeAliases[normalize(value)];
        continue;
      }
      final property = _explicitProperty(key, value);
      properties[property.key] = property;
    }

    return TagResolution(
      lifecycleState: lifecycle,
      mode: mode,
      properties: properties.values.toList(),
      labels: labels,
    );
  }

  TagScale? _scaleWithValue(String normalized) {
    for (final scale in scales) {
      if (scale.values.any((v) => normalize(v) == normalized)) return scale;
    }
    return null;
  }

  EntityProperty _explicitProperty(String key, String value) {
    final nk = normalize(key);
    for (final scale in scales) {
      if (normalize(scale.key) == nk || normalize(scale.label) == nk) {
        final known = scale.values.where((v) => normalize(v) == normalize(value)).firstOrNull;
        return EntityProperty(key: scale.key, label: scale.label, value: known ?? value);
      }
    }
    for (final template in templates) {
      if (normalize(template.key) == nk || normalize(template.label) == nk) {
        final number = num.tryParse(value.replaceAll(',', '.'));
        var type = template.defaultType == PropertyType.list ? PropertyType.text : template.defaultType;
        if (type == PropertyType.number && number == null) type = PropertyType.text;
        return EntityProperty(
          key: template.key,
          label: template.label,
          value: type == PropertyType.number ? number! : value,
          type: type,
        );
      }
    }
    final number = num.tryParse(value.replaceAll(',', '.'));
    return EntityProperty(
      key: slug(key),
      label: key.trim(),
      value: number ?? value,
      type: number != null ? PropertyType.number : PropertyType.text,
    );
  }

  /// Lowercase, accents folded, spaces, `_` and `-` removed.
  static String normalize(String text) {
    final buffer = StringBuffer();
    for (final rune in text.toLowerCase().runes) {
      final c = String.fromCharCode(rune);
      if (c == ' ' || c == '_' || c == '-' || c == '\t') continue;
      buffer.write(_fold[c] ?? c);
    }
    return buffer.toString();
  }

  /// A property key from a label: `Priorità del mese` → `priorita_del_mese`.
  static String slug(String text) {
    final buffer = StringBuffer();
    for (final rune in text.trim().toLowerCase().runes) {
      final c = _fold[String.fromCharCode(rune)] ?? String.fromCharCode(rune);
      if (RegExp(r'[a-z0-9]').hasMatch(c)) {
        buffer.write(c);
      } else if (RegExp(r'[\s_\-]').hasMatch(c)) {
        buffer.write('_');
      }
    }
    return buffer.toString().replaceAll(RegExp(r'_+'), '_').replaceAll(RegExp(r'^_|_$'), '');
  }

  static const _fold = {
    'à': 'a', 'á': 'a', 'â': 'a', 'ä': 'a',
    'è': 'e', 'é': 'e', 'ê': 'e', 'ë': 'e',
    'ì': 'i', 'í': 'i', 'î': 'i', 'ï': 'i',
    'ò': 'o', 'ó': 'o', 'ô': 'o', 'ö': 'o',
    'ù': 'u', 'ú': 'u', 'û': 'u', 'ü': 'u',
  };
}
