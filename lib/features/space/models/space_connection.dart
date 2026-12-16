import 'package:flutter/material.dart';

/// The 6 core Spaces represented in the circular ring (Corona Circolare).
enum SolducciSpaceType {
  notes(
    key: 'notes',
    documentType: 'note',
    label: 'Note',
    singularLabel: 'Nota',
    color: Color(0xFFF59E0B),
    icon: Icons.notes_rounded,
    detailRoutePrefix: '/space/notes/detail/',
  ),
  tasks(
    key: 'tasks',
    documentType: 'todo',
    label: 'Task',
    singularLabel: 'Lista Task',
    color: Color(0xFF6366F1),
    icon: Icons.checklist_rounded,
    detailRoutePrefix: '/space/tasks/',
  ),
  timeManagement(
    key: 'time_management',
    documentType: 'time_scenario',
    label: 'Time Management',
    singularLabel: 'Scenario',
    color: Color(0xFFEC4899),
    icon: Icons.calendar_month_rounded,
    detailRoutePrefix: '/space/time_management',
  ),
  asterisks(
    key: 'asterisks',
    documentType: 'asterisk',
    label: 'Asterischi',
    singularLabel: 'Asterisco',
    color: Color(0xFFEAB308),
    icon: Icons.star_outline_rounded,
    detailRoutePrefix: '/space/asterisks/detail/',
  ),
  resources(
    key: 'resources',
    documentType: 'resource_list',
    label: 'Risorse',
    singularLabel: 'Risorsa',
    color: Color(0xFF8B5CF6),
    icon: Icons.link_rounded,
    detailRoutePrefix: '/space/resources/detail/',
  ),
  shopping(
    key: 'shopping',
    documentType: 'shopping_list',
    label: 'Lista della Spesa',
    singularLabel: 'Lista Spesa',
    color: Color(0xFF14B8A6),
    icon: Icons.shopping_cart_outlined,
    detailRoutePrefix: '/space/shopping/detail/',
  );

  final String key;
  final String documentType;
  final String label;
  final String singularLabel;
  final Color color;
  final IconData icon;
  final String detailRoutePrefix;

  const SolducciSpaceType({
    required this.key,
    required this.documentType,
    required this.label,
    required this.singularLabel,
    required this.color,
    required this.icon,
    required this.detailRoutePrefix,
  });

  String detailRouteFor(String documentId) {
    if (this == SolducciSpaceType.timeManagement) {
      return detailRoutePrefix;
    }
    return '$detailRoutePrefix$documentId';
  }

  static SolducciSpaceType? fromDocumentType(String docType) {
    for (final space in values) {
      if (space.documentType == docType) return space;
    }
    return null;
  }

  /// Spaces that can be attached as child documents to a Time Management scenario.
  static List<SolducciSpaceType> get linkableDocumentSpaces => const [
        notes,
        tasks,
        asterisks,
        resources,
        shopping,
      ];
}

/// Origin metadata stored inside a linked document's `metadata['space_origin']`.
class SpaceOrigin {
  final String sourceDocumentId;
  final String sourceSpace;
  final String sourceCategory;
  final String sourceTitle;
  final String virtualPath;

  const SpaceOrigin({
    required this.sourceDocumentId,
    required this.sourceSpace,
    required this.sourceCategory,
    required this.sourceTitle,
    required this.virtualPath,
  });

  factory SpaceOrigin.forTimeScenario({
    required String sourceDocumentId,
    required String scenarioType,
    required String scenarioTitle,
  }) {
    final category = categoryLabelForScenarioType(scenarioType);
    final rawTitle = scenarioTitle.trim().isEmpty ? 'Senza Titolo' : scenarioTitle.trim();
    // Sanitize '/' inside title so it never splits into unintended subfolders
    final safeTitle = rawTitle.replaceAll('/', '-');
    final folderPath = 'Time Management/$category/$safeTitle';
    return SpaceOrigin(
      sourceDocumentId: sourceDocumentId,
      sourceSpace: 'Time Management',
      sourceCategory: category,
      sourceTitle: safeTitle,
      virtualPath: folderPath,
    );
  }

  /// The "Routine" task list of a person or a group. Routines are not documents,
  /// so the source is the owner's routine collection.
  factory SpaceOrigin.forRoutineList({required String userId, String? groupId}) {
    return SpaceOrigin(
      sourceDocumentId: 'routines:${groupId ?? userId}',
      sourceSpace: 'Time Management',
      sourceCategory: 'Routine',
      sourceTitle: 'Le mie routine',
      virtualPath: 'Time Management/Routine/Le mie routine',
    );
  }

  /// Hierarchical folder path using `/` (native `NoteFolderService` delimiter).
  String get folderPath => pathSegments.join('/');

  /// Human-readable breadcrumb representation (`Time Management › Viaggi › Lisbona`).
  String get displayPath => pathSegments.join(' › ');

  /// Normalized segments supporting both `/` and legacy ` > ` paths.
  List<String> get pathSegments {
    final normalized = virtualPath.contains('/')
        ? virtualPath.split('/')
        : virtualPath.split('>');
    return normalized
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
  }

  static String categoryLabelForScenarioType(String scenarioType) {
    switch (scenarioType) {
      case 'trip':
        return 'Viaggi';
      case 'outing':
        return 'Serate';
      case 'event':
        return 'Evento';
      case 'availability':
        return 'Radar';
      default:
        return 'Scenari';
    }
  }

  static SpaceOrigin? fromMetadata(Map<String, dynamic> metadata) {
    final raw = metadata['space_origin'];
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final srcDocId = map['source_document_id'] as String?;
    final path = map['virtual_path'] as String?;
    if (srcDocId == null || srcDocId.isEmpty || path == null || path.isEmpty) {
      return null;
    }
    return SpaceOrigin(
      sourceDocumentId: srcDocId,
      sourceSpace: (map['source_space'] as String?) ?? 'Time Management',
      sourceCategory: (map['source_category'] as String?) ?? 'Scenari',
      sourceTitle: (map['source_title'] as String?) ?? '',
      virtualPath: path,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'source_document_id': sourceDocumentId,
      'source_space': sourceSpace,
      'source_category': sourceCategory,
      'source_title': sourceTitle,
      'virtual_path': virtualPath,
    };
  }
}

/// Lightweight representation of a document linked to a parent entity via [SpaceOrigin].
class LinkedSpaceDocument {
  final String id;
  final String title;
  final String? description;
  final SolducciSpaceType spaceType;
  final SpaceOrigin origin;
  final DateTime updatedAt;

  const LinkedSpaceDocument({
    required this.id,
    required this.title,
    this.description,
    required this.spaceType,
    required this.origin,
    required this.updatedAt,
  });

  String get detailRoute => spaceType.detailRouteFor(id);

  static LinkedSpaceDocument? fromDocumentRow(Map<String, dynamic> row) {
    final docType = row['document_type'] as String?;
    if (docType == null) return null;
    final space = SolducciSpaceType.fromDocumentType(docType);
    if (space == null) return null;

    final metadata = row['metadata'] is Map
        ? Map<String, dynamic>.from(row['metadata'] as Map)
        : <String, dynamic>{};
    final origin = SpaceOrigin.fromMetadata(metadata);
    if (origin == null) return null;

    return LinkedSpaceDocument(
      id: row['id'] as String,
      title: (row['title'] as String?) ?? 'Senza Titolo',
      description: row['description'] as String?,
      spaceType: space,
      origin: origin,
      updatedAt: row['updated_at'] != null
          ? DateTime.parse(row['updated_at'] as String)
          : DateTime.now(),
    );
  }
}
