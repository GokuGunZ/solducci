import 'package:equatable/equatable.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/capture_kind.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/event_choices.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/expense_choices.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/task_choices.dart';

/// A list to put things in. Without an [id] it does not exist yet, and is
/// created together with what goes in it.
///
/// For notes it is a folder instead, whose id is its path.
class CaptureList extends Equatable {
  /// Outside every folder.
  static const noFolder = CaptureList(id: '', title: 'Nessuna cartella');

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

  /// A movement lives in no list: this only names where it went.
  final CaptureList list;

  /// Whether [list] has to be created first. Always so for a note or an event,
  /// which are the document itself.
  final bool createsList;

  /// Path of the folder of a note, if any.
  final String? folder;
  final List<Map<String, dynamic>> rows;

  /// What each member owes of an expense, written after it.
  final List<Map<String, dynamic>> splits;

  /// What a movement was made from: the same again is the same expense, even if
  /// its usual category or wallet can only be read now.
  final String? source;

  const EntityCapturePlan({
    required this.kind,
    required this.userId,
    required this.groupId,
    required this.list,
    required this.createsList,
    this.folder,
    required this.rows,
    this.splits = const [],
    this.source,
  });

  bool get isExpense => kind == CaptureKind.expense;
  bool get isMovement => kind.isMovement;
  List<String> get ids => [for (final row in rows) row['id'] as String];

  Map<String, dynamic> toJson() => {
        'kind': kind.name,
        'user_id': userId,
        'group_id': groupId,
        'list': list.toJson(),
        'creates_list': createsList,
        if (folder != null) 'folder': folder,
        'rows': rows,
        if (splits.isNotEmpty) 'splits': splits,
        if (source != null) 'source': source,
      };

  factory EntityCapturePlan.fromJson(Map<String, dynamic> json) => EntityCapturePlan(
        kind: CaptureKind.values.byName(json['kind'] as String),
        userId: json['user_id'] as String,
        groupId: json['group_id'] as String?,
        list: CaptureList.fromJson(json['list'] as Map<String, dynamic>),
        createsList: json['creates_list'] as bool,
        folder: json['folder'] as String?,
        rows: [for (final row in json['rows'] as List) Map<String, dynamic>.from(row as Map)],
        splits: [
          for (final split in (json['splits'] ?? const <Object>[]) as List)
            Map<String, dynamic>.from(split as Map),
        ],
        source: json['source'] as String?,
      );

  @override
  List<Object?> get props =>
      [kind, userId, groupId, list, createsList, folder, rows, splits, source];
}

/// What a draft holds beyond its text when it is not just a seed.
class EntityDraft extends Equatable {
  final CaptureKind kind;

  /// Addresses taken out of the text, as they were written.
  final List<String> links;

  /// Pieces of text the user wants left as text.
  final List<String> ignored;

  /// The lists chosen by hand, each for its kind: going to another kind and
  /// back finds them again.
  final Map<CaptureKind, CaptureList> chosen;
  final ExpenseChoices expense;
  final TaskChoices task;
  final EventChoices event;

  /// What was sent without knowing whether it arrived.
  final EntityCapturePlan? plan;

  const EntityDraft({
    this.kind = CaptureKind.seed,
    this.links = const [],
    this.ignored = const [],
    this.chosen = const {},
    this.expense = const ExpenseChoices(),
    this.task = const TaskChoices(),
    this.event = const EventChoices(),
    this.plan,
  });

  /// Chosen by hand; null means the usual one.
  CaptureList? get list => chosen[kind];

  EntityDraft copyWith({
    List<String>? links,
    List<String>? ignored,
    CaptureList? Function()? list,
    ExpenseChoices? expense,
    TaskChoices? task,
    EventChoices? event,
    EntityCapturePlan? Function()? plan,
  }) =>
      EntityDraft(
        kind: kind,
        links: links ?? this.links,
        ignored: ignored ?? this.ignored,
        chosen: list == null
            ? chosen
            : {
                for (final MapEntry(:key, :value) in chosen.entries)
                  if (key != kind) key: value,
                if (list() case final chosenNow?) kind: chosenNow,
              },
        expense: expense ?? this.expense,
        task: task ?? this.task,
        event: event ?? this.event,
        plan: plan == null ? this.plan : plan(),
      );

  Map<String, dynamic> toJson() => {
        'kind': kind.name,
        'links': links,
        'ignored': ignored,
        'lists': chosen.map((kind, list) => MapEntry(kind.name, list.toJson())),
        if (expense != const ExpenseChoices()) 'expense': expense.toJson(),
        if (task != const TaskChoices()) 'task': task.toJson(),
        if (event != const EventChoices()) 'event': event.toJson(),
        'plan': plan?.toJson(),
      };

  factory EntityDraft.fromJson(Map<String, dynamic> json) {
    final lists = json['lists'] as Map<String, dynamic>;
    final plan = json['plan'] as Map<String, dynamic>?;
    final expense = json['expense'] as Map<String, dynamic>?;
    final task = json['task'] as Map<String, dynamic>?;
    final event = json['event'] as Map<String, dynamic>?;
    return EntityDraft(
      kind: CaptureKind.parse(json['kind']),
      links: List<String>.from(json['links'] as List),
      ignored: List<String>.from(json['ignored'] as List),
      chosen: {
        for (final MapEntry(:key, :value) in lists.entries)
          CaptureKind.parse(key): CaptureList.fromJson(value as Map<String, dynamic>),
      },
      expense: expense == null ? const ExpenseChoices() : ExpenseChoices.fromJson(expense),
      task: task == null ? const TaskChoices() : TaskChoices.fromJson(task),
      event: event == null ? const EventChoices() : EventChoices.fromJson(event),
      plan: plan == null ? null : EntityCapturePlan.fromJson(plan),
    );
  }

  @override
  List<Object?> get props => [kind, links, ignored, chosen, expense, task, event, plan];
}
