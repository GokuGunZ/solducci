import 'package:equatable/equatable.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/capture_kind.dart';

/// A list to put things in. Without an [id] it does not exist yet, and is
/// created together with what goes in it.
class CaptureList extends Equatable {
  final String? id;
  final String title;
  const CaptureList({this.id, required this.title});

  Map<String, dynamic> toJson() => {'id': id, 'title': title};
  factory CaptureList.fromJson(Map<String, dynamic> json) =>
      CaptureList(id: json['id'] as String?, title: json['title'] as String);

  @override
  List<Object?> get props => [id, title];
}

/// The exact rows to write, their ids already chosen: trying again writes the
/// same things, never a second copy.
class EntityCapturePlan extends Equatable {
  final CaptureKind kind;
  final String userId;

  /// Null means personal.
  final String? groupId;
  final CaptureList list;

  /// Whether [list] has to be created first.
  final bool createsList;
  final List<Map<String, dynamic>> rows;

  const EntityCapturePlan({
    required this.kind,
    required this.userId,
    required this.groupId,
    required this.list,
    required this.createsList,
    required this.rows,
  });

  List<String> get ids => [for (final row in rows) row['id'] as String];

  Map<String, dynamic> toJson() => {
        'kind': kind.name,
        'user_id': userId,
        'group_id': groupId,
        'list': list.toJson(),
        'creates_list': createsList,
        'rows': rows,
      };

  factory EntityCapturePlan.fromJson(Map<String, dynamic> json) => EntityCapturePlan(
        kind: CaptureKind.values.byName(json['kind'] as String),
        userId: json['user_id'] as String,
        groupId: json['group_id'] as String?,
        list: CaptureList.fromJson(json['list'] as Map<String, dynamic>),
        createsList: json['creates_list'] as bool,
        rows: [for (final row in json['rows'] as List) Map<String, dynamic>.from(row as Map)],
      );

  @override
  List<Object?> get props => [kind, userId, groupId, list, createsList, rows];
}

/// What a draft holds beyond its text when it is not just a seed.
class EntityDraft extends Equatable {
  final CaptureKind kind;

  /// Addresses taken out of the text, as they were written.
  final List<String> links;

  /// Pieces of text the user wants left as text.
  final List<String> ignored;

  /// Chosen by hand; null means the usual one.
  final CaptureList? list;

  /// What was sent without knowing whether it arrived.
  final EntityCapturePlan? plan;

  const EntityDraft({
    this.kind = CaptureKind.seed,
    this.links = const [],
    this.ignored = const [],
    this.list,
    this.plan,
  });

  EntityDraft copyWith({
    CaptureKind? kind,
    List<String>? links,
    List<String>? ignored,
    CaptureList? Function()? list,
    EntityCapturePlan? Function()? plan,
  }) =>
      EntityDraft(
        kind: kind ?? this.kind,
        links: links ?? this.links,
        ignored: ignored ?? this.ignored,
        list: list == null ? this.list : list(),
        plan: plan == null ? this.plan : plan(),
      );

  Map<String, dynamic> toJson() => {
        'kind': kind.name,
        'links': links,
        'ignored': ignored,
        'list': list?.toJson(),
        'plan': plan?.toJson(),
      };

  factory EntityDraft.fromJson(Map<String, dynamic> json) {
    final list = json['list'] as Map<String, dynamic>?;
    final plan = json['plan'] as Map<String, dynamic>?;
    return EntityDraft(
      kind: CaptureKind.parse(json['kind']),
      links: List<String>.from(json['links'] as List),
      ignored: List<String>.from(json['ignored'] as List),
      list: list == null ? null : CaptureList.fromJson(list),
      plan: plan == null ? null : EntityCapturePlan.fromJson(plan),
    );
  }

  @override
  List<Object?> get props => [kind, links, ignored, list, plan];
}
