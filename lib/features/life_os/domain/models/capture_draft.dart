import 'package:equatable/equatable.dart';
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

  const CaptureDraft({
    this.text = '',
    this.mentions = const [],
    this.groupId,
    this.seedId,
  });

  bool get isEmpty => text.trim().isEmpty && mentions.isEmpty;

  /// The same content for another destination. Mentions are dropped: they point
  /// to entities of the previous one.
  CaptureDraft movedTo(String? groupId) =>
      CaptureDraft(text: text, groupId: groupId, seedId: seedId);

  Map<String, dynamic> toJson() => {
        'text': text,
        'mentions': mentions.map(mentionToJson).toList(),
        'group_id': groupId,
        'seed_id': seedId,
      };

  factory CaptureDraft.fromJson(Map<String, dynamic> json) => CaptureDraft(
        text: json['text'] as String,
        mentions: (json['mentions'] as List)
            .map((m) => mentionFromJson(m as Map<String, dynamic>))
            .toList(),
        groupId: json['group_id'] as String?,
        seedId: json['seed_id'] as String?,
      );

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
  List<Object?> get props => [text, mentions, groupId, seedId];
}
