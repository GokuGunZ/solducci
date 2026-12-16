import 'package:solducci/models/time_scenario.dart';

/// Details shown on a card of the Bacheca, besides the scenario itself.
class ScenarioPreview {
  final int attending;
  final int maybe;
  final int declined;

  /// Own answer; null when still to be given.
  final String? myRsvp;

  /// Most recent poll still open, if any.
  final TimePollWithOptions? openPoll;
  final bool hasVoted;
  final double expensesTotal;
  final int expensesCount;

  /// Null when the trip has no pantry.
  final int? pantryItems;

  const ScenarioPreview({
    this.attending = 0,
    this.maybe = 0,
    this.declined = 0,
    this.myRsvp,
    this.openPoll,
    this.hasVoted = false,
    this.expensesTotal = 0,
    this.expensesCount = 0,
    this.pantryItems,
  });

  /// Distinct people who voted the open poll.
  int get voters => {
        for (final votes in openPoll?.votesByOptionId.values ?? const <List<TimePollVote>>[])
          for (final v in votes) v.userId,
      }.length;

  /// Picks the rows of [scenario] out of those read for the whole board.
  factory ScenarioPreview.fromRows(
    TimeScenario scenario, {
    required String? userId,
    List<Map<String, dynamic>> participants = const [],
    List<Map<String, dynamic>> polls = const [],
    List<Map<String, dynamic>> expenses = const [],
    List<Map<String, dynamic>> pantryItems = const [],
  }) {
    final people = participants
        .where((r) => r['time_scenario_id'] == scenario.id)
        .map(TimeScenarioParticipant.fromMap)
        .toList();
    int count(String status) => people.where((p) => p.rsvpStatus == status).length;
    final mine = people.where((p) => p.userId == userId).firstOrNull?.rsvpStatus;

    final open = polls
        .where((r) => r['document_id'] == scenario.documentId && r['is_closed'] != true)
        .map(_pollFromRow)
        .toList()
      ..sort((a, b) => b.poll.createdAt.compareTo(a.poll.createdAt));
    final poll = open.firstOrNull;

    final spent = expenses.where((r) => r['time_scenario_id'] == scenario.id);
    final pantry = scenario.ghostPantryDocumentId;

    return ScenarioPreview(
      attending: count('attending'),
      maybe: count('maybe'),
      declined: count('declined'),
      myRsvp: mine == 'pending' ? null : mine,
      openPoll: poll,
      hasVoted: poll?.options.any((o) => poll.hasUserVoted(o.id, userId)) ?? false,
      expensesTotal: spent.fold(
        0,
        (sum, r) => sum + (num.tryParse('${r['amount']}') ?? 0).abs(),
      ),
      expensesCount: spent.length,
      pantryItems: pantry == null || pantry.isEmpty
          ? null
          : pantryItems.where((r) => r['document_id'] == pantry).length,
    );
  }

  static TimePollWithOptions _pollFromRow(Map<String, dynamic> row) {
    final options = ((row['time_poll_options'] as List?) ?? const [])
        .cast<Map<String, dynamic>>();
    return TimePollWithOptions(
      poll: TimePoll.fromMap(row),
      options: options.map(TimePollOption.fromMap).toList()
        ..sort((a, b) => a.proposedStartTime.compareTo(b.proposedStartTime)),
      votesByOptionId: {
        for (final o in options)
          o['id'] as String: ((o['time_poll_votes'] as List?) ?? const [])
              .cast<Map<String, dynamic>>()
              .map(TimePollVote.fromMap)
              .toList(),
      },
    );
  }
}
