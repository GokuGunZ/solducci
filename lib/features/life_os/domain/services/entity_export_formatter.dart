import 'dart:convert';

import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/presentation/controllers/entity_vitrine_state.dart';

/// Modular export format strategy for [LifeEntity] structures.
enum EntityExportFormat {
  json('JSON'),
  yaml('YAML'),
  markdown('Markdown'),
  plainText('Testo');

  final String label;
  const EntityExportFormat(this.label);
}

/// Granular selection of which parts/properties/schema of an entity to export.
class EntityExportSelection {
  final bool includeMetadata;
  final bool includeDescription;
  final bool includeProperties;
  final Set<String>? selectedPropertyKeys;
  final bool includeBlocks;
  final Set<String>? selectedBlockIds;
  final bool includeConnections;
  final Set<String>? selectedConnectionIds;
  final bool includeSchema;

  const EntityExportSelection({
    this.includeMetadata = true,
    this.includeDescription = true,
    this.includeProperties = true,
    this.selectedPropertyKeys,
    this.includeBlocks = true,
    this.selectedBlockIds,
    this.includeConnections = true,
    this.selectedConnectionIds,
    this.includeSchema = false,
  });

  EntityExportSelection copyWith({
    bool? includeMetadata,
    bool? includeDescription,
    bool? includeProperties,
    Set<String>? Function()? selectedPropertyKeys,
    bool? includeBlocks,
    Set<String>? Function()? selectedBlockIds,
    bool? includeConnections,
    Set<String>? Function()? selectedConnectionIds,
    bool? includeSchema,
  }) {
    return EntityExportSelection(
      includeMetadata: includeMetadata ?? this.includeMetadata,
      includeDescription: includeDescription ?? this.includeDescription,
      includeProperties: includeProperties ?? this.includeProperties,
      selectedPropertyKeys: selectedPropertyKeys != null
          ? selectedPropertyKeys()
          : this.selectedPropertyKeys,
      includeBlocks: includeBlocks ?? this.includeBlocks,
      selectedBlockIds:
          selectedBlockIds != null ? selectedBlockIds() : this.selectedBlockIds,
      includeConnections: includeConnections ?? this.includeConnections,
      selectedConnectionIds: selectedConnectionIds != null
          ? selectedConnectionIds()
          : this.selectedConnectionIds,
      includeSchema: includeSchema ?? this.includeSchema,
    );
  }
}

/// Formats a [LifeEntity] and its selected components into modular formats
/// (JSON, YAML, Markdown, Plain Text).
class EntityExportFormatter {
  static String format(
    LifeEntity entity, {
    required EntityExportFormat format,
    EntityExportSelection selection = const EntityExportSelection(),
    List<ConnectedEntityItem> connections = const [],
  }) {
    final map = _buildMap(entity, selection: selection, connections: connections);
    switch (format) {
      case EntityExportFormat.json:
        return const JsonEncoder.withIndent('  ').convert(map);
      case EntityExportFormat.yaml:
        return _toYaml(map, 0).trimRight();
      case EntityExportFormat.markdown:
        return _toMarkdown(entity, selection: selection, connections: connections)
            .trimRight();
      case EntityExportFormat.plainText:
        return _toPlainText(entity, selection: selection, connections: connections)
            .trimRight();
    }
  }

  static List<EntityProperty> _filteredProperties(
    LifeEntity entity,
    EntityExportSelection selection,
  ) {
    if (!selection.includeProperties) return const [];
    final keys = selection.selectedPropertyKeys;
    if (keys == null) return entity.properties;
    return entity.properties.where((p) => keys.contains(p.key)).toList();
  }

  static List<EntityBlock> _filteredBlocks(
    LifeEntity entity,
    EntityExportSelection selection,
  ) {
    if (!selection.includeBlocks) return const [];
    final ids = selection.selectedBlockIds;
    if (ids == null) return entity.blocks;
    return entity.blocks.where((b) => ids.contains(b.id)).toList();
  }

  static List<ConnectedEntityItem> _filteredConnections(
    List<ConnectedEntityItem> connections,
    EntityExportSelection selection,
  ) {
    if (!selection.includeConnections) return const [];
    final ids = selection.selectedConnectionIds;
    if (ids == null) return connections;
    return connections.where((c) => ids.contains(c.entity.id)).toList();
  }

  static Map<String, dynamic> _buildMap(
    LifeEntity entity, {
    required EntityExportSelection selection,
    required List<ConnectedEntityItem> connections,
  }) {
    final props = _filteredProperties(entity, selection);
    final blocks = _filteredBlocks(entity, selection);
    final conns = _filteredConnections(connections, selection);

    return <String, dynamic>{
      'title': entity.title,
      if (selection.includeMetadata)
        'metadata': {
          'id': entity.id,
          'nature': entity.semanticRole.name,
          'mode': entity.currentMode?.name ?? 'none',
          'state': entity.isArchived ? 'archived' : 'active',
          'is_favorite': entity.isFavorite,
          'created_at': entity.createdAt.toIso8601String(),
          'updated_at': entity.updatedAt.toIso8601String(),
        },
      if (selection.includeDescription &&
          entity.description != null &&
          entity.description!.trim().isNotEmpty)
        'description': entity.description!.trim(),
      if (props.isNotEmpty)
        'properties': {
          for (final p in props)
            p.key: {
              'label': p.label,
              'type': p.type.name,
              'value': p.canonicalJsonValue,
            },
        },
      if (blocks.isNotEmpty)
        'blocks': [
          for (final b in blocks)
            {
              'id': b.id,
              'position': b.position,
              'content': b.content,
              if (b.linkedEntityId != null) 'linked_entity_id': b.linkedEntityId,
              'created_at': b.createdAt.toIso8601String(),
            },
        ],
      if (conns.isNotEmpty)
        'connections': [
          for (final c in conns)
            {
              'id': c.entity.id,
              'title': c.entity.title,
              'nature': c.entity.semanticRole.name,
              'relation': c.relation.relationType.value,
              'direction': c.isOutgoing ? 'outgoing' : 'incoming',
              if (c.relation.metadata.isNotEmpty) 'metadata': c.relation.metadata,
            },
        ],
      if (selection.includeSchema)
        'schema': {
          'entity_type': entity.semanticRole.name,
          'property_schema': [
            for (final p in entity.properties)
              {'key': p.key, 'label': p.label, 'type': p.type.name},
          ],
          'has_blocks': entity.blocks.isNotEmpty,
          'connection_relations': conns
              .map((c) => c.relation.relationType.value)
              .toSet()
              .toList(),
        },
    };
  }

  static String _toYaml(Object? value, int indent) {
    final pad = '  ' * indent;
    if (value is Map) {
      if (value.isEmpty) return '$pad{}\n';
      final buf = StringBuffer();
      value.forEach((k, v) {
        if (v is Map || v is List) {
          buf.writeln('$pad$k:');
          buf.write(_toYaml(v, indent + 1));
        } else {
          buf.writeln('$pad$k: ${_yamlScalar(v)}');
        }
      });
      return buf.toString();
    }
    if (value is List) {
      if (value.isEmpty) return '$pad[]\n';
      final buf = StringBuffer();
      for (final item in value) {
        if (item is Map) {
          final entries = item.entries.toList();
          if (entries.isEmpty) {
            buf.writeln('$pad- {}');
          } else {
            final first = entries.first;
            if (first.value is Map || first.value is List) {
              buf.writeln('$pad- ${first.key}:');
              buf.write(_toYaml(first.value, indent + 2));
            } else {
              buf.writeln('$pad- ${first.key}: ${_yamlScalar(first.value)}');
            }
            for (final rest in entries.skip(1)) {
              if (rest.value is Map || rest.value is List) {
                buf.writeln('$pad  ${rest.key}:');
                buf.write(_toYaml(rest.value, indent + 2));
              } else {
                buf.writeln('$pad  ${rest.key}: ${_yamlScalar(rest.value)}');
              }
            }
          }
        } else {
          buf.writeln('$pad- ${_yamlScalar(item)}');
        }
      }
      return buf.toString();
    }
    return '$pad${_yamlScalar(value)}\n';
  }

  static String _yamlScalar(Object? value) {
    if (value == null) return 'null';
    if (value is num || value is bool) return value.toString();
    final s = value.toString();
    if (s.isEmpty ||
        s.contains('\n') ||
        s.contains(':') ||
        s.contains('#') ||
        s.startsWith(' ') ||
        s.endsWith(' ')) {
      return jsonEncode(s);
    }
    return s;
  }

  static String _toMarkdown(
    LifeEntity entity, {
    required EntityExportSelection selection,
    required List<ConnectedEntityItem> connections,
  }) {
    final buf = StringBuffer()..writeln('# ${entity.title}');
    if (selection.includeMetadata) {
      buf.writeln();
      buf.writeln(
          '- **Natura:** ${entity.semanticRole.name} · **Modalità:** ${entity.currentMode?.name ?? "none"} · **Stato:** ${entity.isArchived ? "archived" : "active"}');
    }
    if (selection.includeDescription &&
        entity.description != null &&
        entity.description!.trim().isNotEmpty) {
      buf.writeln();
      buf.writeln(entity.description!.trim());
    }
    final props = _filteredProperties(entity, selection);
    if (props.isNotEmpty) {
      buf.writeln();
      buf.writeln('## Proprietà');
      for (final p in props) {
        buf.writeln('- **${p.label}** (`${p.type.name}`): ${p.displayValue}');
      }
    }
    final blocks = _filteredBlocks(entity, selection);
    if (blocks.isNotEmpty) {
      buf.writeln();
      buf.writeln('## Flusso evolutivo');
      for (final b in blocks) {
        buf.writeln('- ${b.content}');
      }
    }
    final conns = _filteredConnections(connections, selection);
    if (conns.isNotEmpty) {
      buf.writeln();
      buf.writeln('## Collegamenti');
      for (final c in conns) {
        final label = c.relation.metadata['property_label'] as String? ??
            c.relation.relationType.value;
        buf.writeln('- [$label] ${c.entity.title} (${c.entity.semanticRole.name})');
      }
    }
    if (selection.includeSchema) {
      buf.writeln();
      buf.writeln('## Schema');
      buf.writeln('- `entity_type`: ${entity.semanticRole.name}');
      for (final p in entity.properties) {
        buf.writeln('- `${p.key}`: ${p.type.name}');
      }
    }
    return buf.toString();
  }

  static String _toPlainText(
    LifeEntity entity, {
    required EntityExportSelection selection,
    required List<ConnectedEntityItem> connections,
  }) {
    final buf = StringBuffer()..writeln(entity.title);
    if (selection.includeMetadata) {
      buf.writeln(
          'Natura: ${entity.semanticRole.name} | Modalità: ${entity.currentMode?.name ?? "none"}');
    }
    if (selection.includeDescription &&
        entity.description != null &&
        entity.description!.trim().isNotEmpty) {
      buf.writeln();
      buf.writeln(entity.description!.trim());
    }
    final props = _filteredProperties(entity, selection);
    if (props.isNotEmpty) {
      buf.writeln();
      buf.writeln('Proprietà:');
      for (final p in props) {
        buf.writeln('  - ${p.label}: ${p.displayValue}');
      }
    }
    final blocks = _filteredBlocks(entity, selection);
    if (blocks.isNotEmpty) {
      buf.writeln();
      buf.writeln('Flusso evolutivo:');
      for (final b in blocks) {
        buf.writeln('  - ${b.content}');
      }
    }
    final conns = _filteredConnections(connections, selection);
    if (conns.isNotEmpty) {
      buf.writeln();
      buf.writeln('Collegamenti:');
      for (final c in conns) {
        final label = c.relation.metadata['property_label'] as String? ??
            c.relation.relationType.value;
        buf.writeln('  - ($label) ${c.entity.title}');
      }
    }
    return buf.toString();
  }
}
