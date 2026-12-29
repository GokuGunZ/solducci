import 'package:equatable/equatable.dart';
import 'package:solducci/features/life_os/domain/capture/tag_resolver.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';

/// One property a collection expects of its members.
class SchemaField extends Equatable {
  final String key;
  final String label;
  final PropertyType type;

  const SchemaField({required this.key, required this.label, this.type = PropertyType.text});

  /// A field named by the user: its key comes from the label.
  factory SchemaField.named(String label, {PropertyType type = PropertyType.text}) =>
      SchemaField(key: TagResolver.slug(label), label: label.trim(), type: type);

  Map<String, dynamic> toJson() => {'key': key, 'label': label, 'type': type.wireName};

  factory SchemaField.fromJson(Map<String, dynamic> json) => SchemaField(
        key: json['key'] as String,
        label: (json['label'] as String?) ?? json['key'] as String,
        type: PropertyType.fromWire(json['type']),
      );

  PropertyTemplate get template => PropertyTemplate(key: key, label: label, placeholder: label, defaultType: type);

  /// The capture line that asks for it: `#Stato:` or `#"Città natale":`.
  String get captureLine {
    final simple = RegExp(r'^[\p{L}\p{N}_]+$', unicode: true).hasMatch(label);
    return simple ? '#$label:' : '#"$label":';
  }

  /// Whether a property, or a written `#key`, stands for this field.
  bool matches(String keyOrLabel) {
    final n = TagResolver.normalize(keyOrLabel);
    return n == TagResolver.normalize(key) || n == TagResolver.normalize(label);
  }

  @override
  List<Object?> get props => [key, label, type];
}

/// What a collection expects of its members, and the type its members are
/// examples of ("User persona"). Kept in the collection's metadata
/// (`collection_schema`): no migration, ignored by older app versions.
///
/// See LIFE_OS_COLLECTIONS_AND_CAPTURE_SYNTAX_V0_1 §3.1 and §3.2: a folder
/// grows into a schema when its members share property keys.
class CollectionSchema extends Equatable {
  static const metadataKey = 'collection_schema';

  /// The collection type, valid across the system; null for an
  /// organisational collection.
  final String? typeName;
  final List<SchemaField> fields;

  const CollectionSchema({this.typeName, this.fields = const []});

  static const empty = CollectionSchema();

  bool get isEmpty => fields.isEmpty && (typeName == null || typeName!.trim().isEmpty);

  factory CollectionSchema.of(LifeEntity collection) {
    final raw = collection.customMetadata[metadataKey];
    if (raw is! Map) return empty;
    final json = Map<String, dynamic>.from(raw);
    final fields = <SchemaField>[];
    for (final f in (json['fields'] as List?) ?? const []) {
      if (f is Map) {
        try {
          fields.add(SchemaField.fromJson(Map<String, dynamic>.from(f)));
        } catch (_) {
          // A malformed field is skipped rather than losing the schema.
        }
      }
    }
    final type = json['type'];
    return CollectionSchema(typeName: type is String && type.trim().isNotEmpty ? type : null, fields: fields);
  }

  /// [collection] with this schema in its metadata (removed when empty).
  LifeEntity applyTo(LifeEntity collection) {
    final meta = Map<String, dynamic>.from(collection.customMetadata);
    if (isEmpty) {
      meta.remove(metadataKey);
    } else {
      meta[metadataKey] = {
        if (typeName != null) 'type': typeName,
        'fields': [for (final f in fields) f.toJson()],
      };
    }
    return collection.copyWith(customMetadata: meta);
  }

  CollectionSchema withField(SchemaField field) => CollectionSchema(
        typeName: typeName,
        fields: [
          for (final f in fields)
            if (f.key != field.key) f,
          field,
        ],
      );

  CollectionSchema withoutField(String key) => CollectionSchema(
        typeName: typeName,
        fields: [
          for (final f in fields)
            if (f.key != key) f,
        ],
      );

  CollectionSchema withType(String? name) {
    final clean = name?.trim();
    return CollectionSchema(typeName: clean == null || clean.isEmpty ? null : clean, fields: fields);
  }

  /// Fields [member] has no value for.
  List<SchemaField> missingFor(LifeEntity member) => [
        for (final f in fields)
          if (!member.properties.any((p) => p.key == f.key && p.displayValue.trim().isNotEmpty)) f,
      ];

  /// Capture lines for the fields not already written as `#key` in
  /// [writtenKeys].
  List<String> captureLines({Iterable<String> writtenKeys = const []}) => [
        for (final f in fields)
          if (!writtenKeys.any(f.matches)) f.captureLine,
      ];

  /// The property keys shared by enough of [members] to become a schema:
  /// at least two members and at least [minShare] of them. Labels
  /// (`#etichette`) are left out. Fields already in [existing] are not
  /// proposed again. Most shared first.
  static List<SchemaField> suggest(
    List<LifeEntity> members, {
    double minShare = 0.5,
    CollectionSchema existing = empty,
  }) {
    if (members.length < 2) return const [];
    final count = <String, int>{};
    final sample = <String, EntityProperty>{};
    for (final m in members) {
      for (final key in {for (final p in m.properties) p.key}) {
        if (key == TagResolver.labelsKey) continue;
        count[key] = (count[key] ?? 0) + 1;
        sample[key] ??= m.properties.firstWhere((p) => p.key == key);
      }
    }
    final needed = (members.length * minShare).ceil().clamp(2, members.length);
    final keys = count.keys
        .where((k) => count[k]! >= needed && !existing.fields.any((f) => f.key == k))
        .toList()
      ..sort((a, b) {
        final byCount = count[b]!.compareTo(count[a]!);
        return byCount != 0 ? byCount : a.compareTo(b);
      });
    return [
      for (final k in keys)
        SchemaField(key: k, label: sample[k]!.label, type: sample[k]!.type),
    ];
  }

  @override
  List<Object?> get props => [typeName, fields];
}
