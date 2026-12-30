import 'package:equatable/equatable.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/capture_kind.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/entity_draft.dart';
import 'package:solducci/features/life_os/domain/models/enums.dart';
import 'package:solducci/features/life_os/domain/models/seed_mention.dart';

/// What is in the capture bar and is not a stored seed yet.
class CaptureDraft extends Equatable {
  final String text;
  final List<SeedMention> mentions;
  final String? groupId;

  /// Set once the user tried to store it: that attempt may have reached the
  /// server, so the next one must use the same identity.
  final String? seedId;

  /// What is being captured, and what it needs beyond the text.
  final EntityDraft entity;

  const CaptureDraft({
    this.text = '',
    this.mentions = const [],
    this.groupId,
    this.seedId,
    this.entity = const EntityDraft(),
  });

  CaptureKind get kind => entity.kind;

  bool get isEmpty =>
      text.trim().isEmpty && mentions.isEmpty && entity.links.isEmpty && entity.plan == null;

  /// What to show of it in one line.
  String get preview => [text.trim(), ...entity.links].where((s) => s.isNotEmpty).join(' ');

  CaptureDraft withText(String text) => copyWith(text: text);

  /// The same content for another destination. Mentions are dropped: they point
  /// to entities of the previous one. So are the chosen lists.
  CaptureDraft movedTo(String? groupId) => CaptureDraft(
        text: text,
        groupId: groupId,
        seedId: seedId,
        entity: EntityDraft(
          kind: entity.kind,
          links: entity.links,
          ignored: entity.ignored,
          expense: entity.expense.elsewhere,
          task: entity.task.elsewhere,
          event: entity.event,
          plan: entity.plan,
        ),
      );

  CaptureDraft copyWith({String? text, List<SeedMention>? mentions, EntityDraft? entity}) =>
      CaptureDraft(
        text: text ?? this.text,
        mentions: mentions ?? this.mentions,
        groupId: groupId,
        seedId: seedId,
        entity: entity ?? this.entity,
      );

  /// The same content captured as something else, a new attempt. Links go back
  /// into the text where they have no chip, so that they cannot be left behind.
  CaptureDraft as(CaptureKind kind) => CaptureDraft(
        text: kind == CaptureKind.resource ? text : preview,
        mentions: mentions,
        groupId: groupId,
        entity: EntityDraft(
          kind: kind,
          links: kind == CaptureKind.resource ? entity.links : const [],
          chosen: entity.chosen,
          expense: entity.expense,
          task: entity.task.elsewhere,
          event: entity.event,
        ),
      );

  Map<String, dynamic> toJson() => {
        'text': text,
        'mentions': mentions.map(mentionToJson).toList(),
        'group_id': groupId,
        'seed_id': seedId,
        if (entity != const EntityDraft()) 'entity': entity.toJson(),
      };

  factory CaptureDraft.fromJson(Map<String, dynamic> json) => CaptureDraft(
        text: json['text'] as String,
        mentions: (json['mentions'] as List)
            .map((m) => mentionFromJson(m as Map<String, dynamic>))
            .toList(),
        groupId: json['group_id'] as String?,
        seedId: json['seed_id'] as String?,
        entity: _entityFromJson(json['entity']),
      );

  /// Written by another version of the app it may not be readable: the text is
  /// worth keeping anyway.
  static EntityDraft _entityFromJson(Object? json) {
    if (json == null) return const EntityDraft();
    try {
      return EntityDraft.fromJson(json as Map<String, dynamic>);
    } catch (_) {
      return const EntityDraft();
    }
  }

  static Map<String, dynamic> mentionToJson(SeedMention mention) => {
        'entity_id': mention.entityId,
        'title': mention.entityTitle,
        'role': mention.role.name,
        'relation': mention.relationType.name,
        'leading': mention.isLeadingTag,
      };

  static SeedMention mentionFromJson(Map<String, dynamic> json) => SeedMention(
        entityId: json['entity_id'] as String,
        entityTitle: json['title'] as String,
        role: SemanticRole.values.byName(json['role'] as String),
        relationType: RelationType.values.byName(json['relation'] as String),
        isLeadingTag: json['leading'] as bool,
      );

  @override
  List<Object?> get props => [text, mentions, groupId, seedId, entity];
}
