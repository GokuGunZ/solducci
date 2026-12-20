import 'package:equatable/equatable.dart';

/// What a block is. Typed blocks feed the MetaEntità (Domande, Decisioni,
/// Fonti). Stored as `kind` in the block JSON; absent means [text].
enum BlockKind {
  text,
  question,
  decision,
  source;

  static BlockKind fromString(Object? value) =>
      BlockKind.values.where((k) => k.name == value).firstOrNull ?? BlockKind.text;
}

/// State of a block that has one: a question is [open] or [answered].
enum BlockStatus {
  open,
  answered;

  static BlockStatus? fromString(Object? value) =>
      BlockStatus.values.where((s) => s.name == value).firstOrNull;
}

/// Pure domain representation of a sequential content block in an evolvable [LifeEntity].
class EntityBlock extends Equatable {
  final String id;
  final String content;
  final int position;
  final DateTime createdAt;
  final DateTime? updatedAt;
  /// Optional ID of a linked child [LifeEntity] when this block represents a sub-node.
  final String? linkedEntityId;

  final BlockKind kind;

  /// Set for questions; null for blocks without a state.
  final BlockStatus? status;

  /// The answer of a question, when given inline.
  final String? answer;

  const EntityBlock({
    required this.id,
    required this.content,
    this.position = 0,
    required this.createdAt,
    this.updatedAt,
    this.linkedEntityId,
    this.kind = BlockKind.text,
    this.status,
    this.answer,
  });

  bool get isQuestion => kind == BlockKind.question;
  bool get isOpenQuestion => isQuestion && status != BlockStatus.answered;

  EntityBlock copyWith({
    String? id,
    String? content,
    int? position,
    DateTime? createdAt,
    DateTime? updatedAt,
    String? linkedEntityId,
    BlockKind? kind,
    BlockStatus? Function()? status,
    String? Function()? answer,
  }) {
    return EntityBlock(
      id: id ?? this.id,
      content: content ?? this.content,
      position: position ?? this.position,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      linkedEntityId: linkedEntityId ?? this.linkedEntityId,
      kind: kind ?? this.kind,
      status: status != null ? status() : this.status,
      answer: answer != null ? answer() : this.answer,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'content': content,
        'position': position,
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt?.toIso8601String(),
        if (linkedEntityId != null) 'linked_entity_id': linkedEntityId,
        if (kind != BlockKind.text) 'kind': kind.name,
        if (status != null) 'status': status!.name,
        if (answer != null) 'answer': answer,
      };

  factory EntityBlock.fromJson(Map<String, dynamic> json) {
    return EntityBlock(
      id: json['id'] as String? ?? '',
      content: json['content'] as String? ?? '',
      position: json['position'] as int? ?? 0,
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'] as String) ?? DateTime.now()
          : DateTime.now(),
      updatedAt: json['updated_at'] != null
          ? DateTime.tryParse(json['updated_at'] as String)
          : null,
      linkedEntityId: json['linked_entity_id'] as String?,
      kind: BlockKind.fromString(json['kind']),
      status: BlockStatus.fromString(json['status']),
      answer: json['answer'] as String?,
    );
  }

  @override
  List<Object?> get props =>
      [id, content, position, createdAt, updatedAt, linkedEntityId, kind, status, answer];
}
