import 'package:equatable/equatable.dart';
import 'package:solducci/features/life_os/domain/models/enums.dart';

/// Data type of an EntityProperty.
///
/// [list] is a list of linked entities (e.g. "Idee" on a project). It used to
/// be called `collection`, a name now taken by LifeOS Collections; stored data
/// keeps the old spelling (see [wireName]).
enum PropertyType {
  text,
  date,
  number,
  url,
  list;

  /// The spelling stored in JSON. [list] is still written as `collection`
  /// so that installed app versions, which share the same database, keep
  /// reading it; switch to `list` once they are all updated.
  String get wireName => this == PropertyType.list ? 'collection' : name;

  /// Reads both the stored spelling and the current name; unknown → [text].
  static PropertyType fromWire(Object? value) {
    if (value == 'collection') return PropertyType.list;
    return PropertyType.values.firstWhere(
      (t) => t.name == value,
      orElse: () => PropertyType.text,
    );
  }
}

/// Pure domain representation of a progressive property attached to a [LifeEntity].
class EntityProperty extends Equatable {
  final String key;
  final String label;
  final Object value;
  final PropertyType type;

  const EntityProperty({
    required this.key,
    required this.label,
    required this.value,
    this.type = PropertyType.text,
  });

  /// Returns typed value as [num] if [type] is [PropertyType.number], null if unparseable.
  num? get asNumber {
    if (value is num) return value as num;
    return num.tryParse(value.toString());
  }

  /// Returns typed value as [DateTime] if [type] is [PropertyType.date], null if unparseable.
  DateTime? get asDate {
    if (value is DateTime) return value as DateTime;
    return DateTime.tryParse(value.toString());
  }

  /// String value representation for display / text editing.
  String get displayValue => value.toString();

  EntityProperty copyWith({
    String? key,
    String? label,
    Object? value,
    PropertyType? type,
  }) {
    return EntityProperty(
      key: key ?? this.key,
      label: label ?? this.label,
      value: value ?? this.value,
      type: type ?? this.type,
    );
  }

  /// Returns the canonical JSON representation according to PropertyType (INT-D016):
  /// text   → JSON string
  /// url    → JSON string
  /// date   → ISO-8601 string
  /// number → JSON number
  dynamic get canonicalJsonValue {
    switch (type) {
      case PropertyType.number:
        return asNumber ?? 0;
      case PropertyType.date:
        final d = asDate;
        return d != null ? d.toIso8601String() : value.toString();
      case PropertyType.text:
      case PropertyType.url:
      case PropertyType.list:
        return value.toString();
    }
  }

  Map<String, dynamic> toJson() => {
        'key': key.trim(),
        'label': label,
        'value': canonicalJsonValue,
        'type': type.wireName,
      };

  factory EntityProperty.fromJson(Map<String, dynamic> json) {
    final type = PropertyType.fromWire(json['type']);
    final rawVal = json['value'];
    Object typedVal;
    switch (type) {
      case PropertyType.number:
        if (rawVal is num) {
          typedVal = rawVal;
        } else if (rawVal != null) {
          typedVal = num.tryParse(rawVal.toString()) ?? 0;
        } else {
          typedVal = 0;
        }
        break;
      case PropertyType.date:
        if (rawVal is String) {
          final parsed = DateTime.tryParse(rawVal);
          typedVal = parsed != null ? parsed.toIso8601String() : rawVal;
        } else if (rawVal is DateTime) {
          typedVal = rawVal.toIso8601String();
        } else {
          typedVal = '';
        }
        break;
      case PropertyType.text:
      case PropertyType.url:
      case PropertyType.list:
        typedVal = rawVal?.toString() ?? '';
        break;
    }

    return EntityProperty(
      key: (json['key'] as String? ?? '').trim(),
      label: json['label'] as String? ?? '',
      value: typedVal,
      type: type,
    );
  }

  @override
  List<Object?> get props => [key, label, value, type];
}

/// Suggested template from a [RolePropertyPacks].
class PropertyTemplate extends Equatable {
  final String key;
  final String label;
  final String placeholder;
  final PropertyType defaultType;

  /// Optional target [SemanticRole] when [defaultType] is [PropertyType.list]
  /// (e.g. "Idee" collection on a Project targets [SemanticRole.idea]).
  final SemanticRole? targetRole;

  const PropertyTemplate({
    required this.key,
    required this.label,
    required this.placeholder,
    this.defaultType = PropertyType.text,
    this.targetRole,
  });

  bool get isList => defaultType == PropertyType.list;

  Map<String, dynamic> toJson() => {
        'key': key,
        'label': label,
        'placeholder': placeholder,
        'type': defaultType.wireName,
        if (targetRole != null) 'target_role': targetRole!.name,
      };

  factory PropertyTemplate.fromJson(Map<String, dynamic> json) {
    final rawRole = json['target_role'] as String?;
    return PropertyTemplate(
      key: json['key'] as String? ?? '',
      label: json['label'] as String? ?? '',
      placeholder: json['placeholder'] as String? ?? '',
      defaultType: PropertyType.fromWire(json['type']),
      targetRole: rawRole != null && rawRole.isNotEmpty
          ? SemanticRole.fromString(rawRole)
          : null,
    );
  }

  @override
  List<Object?> get props => [key, label, placeholder, defaultType, targetRole];
}

/// Suggested, non-prescriptive Property Packs per [SemanticRole].
class RolePropertyPacks {
  static List<PropertyTemplate> getSuggestionsForRole(SemanticRole role) {
    switch (role) {
      case SemanticRole.project:
        return const [
          PropertyTemplate(
            key: 'goal',
            label: 'Obiettivo',
            placeholder: 'Cosa definisce il compimento o il successo?',
          ),
          PropertyTemplate(
            key: 'next_step',
            label: 'Prossimo Passo',
            placeholder: 'Qual è la primissima mossa concreta da compiere?',
          ),
          PropertyTemplate(
            key: 'deadline',
            label: 'Scadenza / Orizzonte',
            placeholder: 'Entro quale orizzonte temporale o data target?',
            defaultType: PropertyType.date,
          ),
          PropertyTemplate(
            key: 'ideas',
            label: 'Idee',
            placeholder: 'Lista di idee collegate',
            defaultType: PropertyType.list,
            targetRole: SemanticRole.idea,
          ),
        ];

      case SemanticRole.practice:
        return const [
          PropertyTemplate(
            key: 'cadence',
            label: 'Cadenza',
            placeholder: 'Ogni giorno, 3 volte a settimana, weekend...',
          ),
          PropertyTemplate(
            key: 'method',
            label: 'Metodo',
            placeholder: 'Qual è il rituale o la modalità di esecuzione?',
          ),
          PropertyTemplate(
            key: 'metric',
            label: 'Metrica',
            placeholder: 'Durata minima, pagine, ripetizioni...',
          ),
        ];

      case SemanticRole.concept:
        return const [
          PropertyTemplate(
            key: 'understanding',
            label: 'Comprensione Chiave',
            placeholder: 'Qual è l\'intuizione o il principio da ricordare?',
          ),
          PropertyTemplate(
            key: 'open_questions',
            label: 'Domande Aperte',
            placeholder: 'Cosa rimane ancora da chiarire o approfondire?',
          ),
          PropertyTemplate(
            key: 'resources',
            label: 'Fonti / Risorse',
            placeholder: 'Libri, link, articoli o riferimenti cardine.',
            defaultType: PropertyType.url,
          ),
        ];

      case SemanticRole.idea:
        return const [
          PropertyTemplate(
            key: 'spark',
            label: 'Intuizione',
            placeholder: 'Cosa ha acceso questa intuizione?',
          ),
          PropertyTemplate(
            key: 'potential',
            label: 'Potenziale',
            placeholder: 'Quale valore o risvolto futuro potrebbe generare?',
          ),
        ];

      case SemanticRole.entity:
        return const [
          PropertyTemplate(
            key: 'entity_kind',
            label: 'Categoria / Tipo',
            placeholder: 'Persona, luogo, strumento, risorsa...',
          ),
          PropertyTemplate(
            key: 'reference_url',
            label: 'Riferimento / Link',
            placeholder: 'Contatto, link o posizione di riferimento.',
            defaultType: PropertyType.url,
          ),
        ];

      case SemanticRole.seed:
      case SemanticRole.collection:
        return const [];
    }
  }
}
