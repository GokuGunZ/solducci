import 'package:equatable/equatable.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/domain/services/meta_entities.dart';

enum VitrineStatus { initial, loading, success, failure }

/// Human-centered operational intentions (Amendment C: hide ontology behind human intentions)
enum HumanIntention {
  explore,
  treatAsProject,
  cultivatePractice,
  organizeKnowledge,
  keepAsSeed,
}

/// Represents a bilateral connection between the current entity and another [LifeEntity].
class ConnectedEntityItem extends Equatable {
  final LifeEntity entity;
  final EntityRelation relation;
  final bool isOutgoing;

  const ConnectedEntityItem({
    required this.entity,
    required this.relation,
    required this.isOutgoing,
  });

  @override
  List<Object?> get props => [entity, relation, isOutgoing];
}

class EntityVitrineState extends Equatable {
  final VitrineStatus status;
  final LifeEntity? entity;
  final UserEntityOverlay? overlay;
  final List<EntityRelation> relations;
  final List<EntityRelation> incomingRelations;
  final List<ConnectedEntityItem> connectedEntities;
  final List<LifeEntity> siblingEntities;
  final Map<String, List<LifeEntity>> subChildrenByChildId;

  /// Tasks of the task module that belong to this entity.
  final List<EntityTaskItem> tasks;
  final bool isSaving;
  final String? errorMessage;
  final String? successMessage;

  const EntityVitrineState({
    this.status = VitrineStatus.initial,
    this.entity,
    this.overlay,
    this.relations = const [],
    this.incomingRelations = const [],
    this.connectedEntities = const [],
    this.siblingEntities = const [],
    this.subChildrenByChildId = const {},
    this.tasks = const [],
    this.isSaving = false,
    this.errorMessage,
    this.successMessage,
  });

  bool get isLoading => status == VitrineStatus.loading;
  bool get hasError => errorMessage != null;

  /// Counters of the MetaEntità (questions, decisions, tasks, sources).
  MetaEntitySummary get metaSummary => MetaEntitySummary.of(entity?.blocks ?? const [], tasks);

  /// Parent entities (outgoing `part_of` relations: current entity is part of parent).
  List<ConnectedEntityItem> get parentEntities => connectedEntities
      .where((c) => c.isOutgoing && c.relation.relationType == RelationType.partOf)
      .toList();

  /// Child entities (incoming `part_of` relations: child is part of current entity).
  List<ConnectedEntityItem> get childEntities => connectedEntities
      .where((c) => !c.isOutgoing && c.relation.relationType == RelationType.partOf)
      .toList();

  /// Collections this entity is catalogued in (outgoing `memberOf`), home first.
  List<ConnectedEntityItem> get collectionMemberships {
    final list = connectedEntities
        .where((c) => c.isOutgoing && c.relation.relationType == RelationType.memberOf)
        .toList();
    list.sort((a, b) {
      final ah = a.relation.metadata['home'] == true ? 0 : 1;
      final bh = b.relation.metadata['home'] == true ? 0 : 1;
      return ah.compareTo(bh);
    });
    return list;
  }

  /// Members of this entity when it is a collection (incoming `memberOf`).
  List<ConnectedEntityItem> get collectionMembers => connectedEntities
      .where((c) => !c.isOutgoing && c.relation.relationType == RelationType.memberOf)
      .toList();

  /// Lateral/non-hierarchical connections (excludes parents and children to avoid redundancy).
  List<ConnectedEntityItem> get nonHierarchicalConnections {
    final hierarchicalIds = <String>{
      ...parentEntities.map((p) => p.entity.id),
      ...childEntities.map((c) => c.entity.id),
    };
    return connectedEntities
        .where((c) =>
            c.relation.relationType != RelationType.partOf &&
            c.relation.relationType != RelationType.memberOf &&
            !hierarchicalIds.contains(c.entity.id))
        .toList();
  }

  EntityVitrineState copyWith({
    VitrineStatus? status,
    LifeEntity? entity,
    UserEntityOverlay? overlay,
    List<EntityRelation>? relations,
    List<EntityRelation>? incomingRelations,
    List<ConnectedEntityItem>? connectedEntities,
    List<LifeEntity>? siblingEntities,
    Map<String, List<LifeEntity>>? subChildrenByChildId,
    List<EntityTaskItem>? tasks,
    bool? isSaving,
    String? Function()? errorMessage,
    String? Function()? successMessage,
  }) {
    return EntityVitrineState(
      status: status ?? this.status,
      entity: entity ?? this.entity,
      overlay: overlay ?? this.overlay,
      relations: relations ?? this.relations,
      incomingRelations: incomingRelations ?? this.incomingRelations,
      connectedEntities: connectedEntities ?? this.connectedEntities,
      siblingEntities: siblingEntities ?? this.siblingEntities,
      subChildrenByChildId: subChildrenByChildId ?? this.subChildrenByChildId,
      tasks: tasks ?? this.tasks,
      isSaving: isSaving ?? this.isSaving,
      errorMessage: errorMessage != null ? errorMessage() : this.errorMessage,
      successMessage: successMessage != null ? successMessage() : this.successMessage,
    );
  }

  @override
  List<Object?> get props => [
        status,
        entity,
        overlay,
        relations,
        incomingRelations,
        connectedEntities,
        siblingEntities,
        subChildrenByChildId,
        tasks,
        isSaving,
        errorMessage,
        successMessage,
      ];
}
