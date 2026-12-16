/// Represents the detailed info for a Time Scenario
class TimeScenario {
  final String id;
  final String documentId;
  final String scenarioType; // 'event', 'trip', 'outing', 'availability', 'focus_mode'
  final DateTime startDate;
  final DateTime? endDate;
  final String? location;
  final Map<String, dynamic> visibilityScope;
  final bool hasCountdown;
  final Map<String, dynamic> metadata;
  final DateTime createdAt;
  final DateTime updatedAt;

  String get title => metadata['title'] as String? ?? 'Senza Titolo';
  DateTime? get targetDate => startDate;

  /// Outings are born with a rough period ("Questo Weekend") and a placeholder
  /// [startDate]: the date is real only once decided by a poll or by hand.
  bool get isDateTentative {
    if (scenarioType != 'outing' ||
        metadata['timeframe'] == null ||
        metadata['date_decided'] == true) {
      return false;
    }
    // Outings decided before the flag existed: their date left the placeholder
    // (creation + 2 days, saved 1-2 hours late by older versions).
    final drift = startDate.difference(createdAt.add(const Duration(days: 2))).inMinutes;
    return drift > -3 && drift < 123 && (drift + 3) % 60 < 6;
  }
  String? get ghostPantryDocumentId => metadata['ghost_pantry_document_id'] as String?;
  bool get ghostPantryEnabled => metadata['ghost_pantry_enabled'] as bool? ?? false;

  TimeScenario({
    required this.id,
    required this.documentId,
    required this.scenarioType,
    required this.startDate,
    this.endDate,
    this.location,
    this.visibilityScope = const {},
    this.hasCountdown = false,
    this.metadata = const {},
    required this.createdAt,
    required this.updatedAt,
  });

  TimeScenario copyWith({
    String? id,
    String? documentId,
    String? scenarioType,
    DateTime? startDate,
    DateTime? endDate,
    String? location,
    Map<String, dynamic>? visibilityScope,
    bool? hasCountdown,
    Map<String, dynamic>? metadata,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return TimeScenario(
      id: id ?? this.id,
      documentId: documentId ?? this.documentId,
      scenarioType: scenarioType ?? this.scenarioType,
      startDate: startDate ?? this.startDate,
      endDate: endDate ?? this.endDate,
      location: location ?? this.location,
      visibilityScope: visibilityScope ?? this.visibilityScope,
      hasCountdown: hasCountdown ?? this.hasCountdown,
      metadata: metadata ?? this.metadata,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  factory TimeScenario.fromMap(Map<String, dynamic> map) {
    return TimeScenario(
      id: map['id'] as String,
      documentId: map['document_id'] as String,
      scenarioType: map['scenario_type'] as String,
      startDate: DateTime.parse(map['start_date'] as String),
      endDate: map['end_date'] != null ? DateTime.parse(map['end_date'] as String) : null,
      location: map['location'] as String?,
      visibilityScope: map['visibility_scope'] != null ? Map<String, dynamic>.from(map['visibility_scope'] as Map) : {},
      hasCountdown: map['has_countdown'] as bool? ?? false,
      metadata: map['metadata'] != null ? Map<String, dynamic>.from(map['metadata'] as Map) : {},
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'document_id': documentId,
      'scenario_type': scenarioType,
      // UTC: without an offset Postgres would read local time as if it were UTC.
      'start_date': startDate.toUtc().toIso8601String(),
      'end_date': endDate?.toUtc().toIso8601String(),
      'location': location,
      'visibility_scope': visibilityScope,
      'has_countdown': hasCountdown,
      'metadata': metadata,
      'updated_at': DateTime.now().toIso8601String(),
    };
  }
}

class TimeScenarioParticipant {
  final String timeScenarioId;
  final String userId;
  final String rsvpStatus; // 'pending', 'attending', 'declined', 'maybe'
  final DateTime createdAt;
  final DateTime updatedAt;

  TimeScenarioParticipant({
    required this.timeScenarioId,
    required this.userId,
    this.rsvpStatus = 'pending',
    required this.createdAt,
    required this.updatedAt,
  });

  factory TimeScenarioParticipant.fromMap(Map<String, dynamic> map) {
    return TimeScenarioParticipant(
      timeScenarioId: map['time_scenario_id'] as String,
      userId: map['user_id'] as String,
      rsvpStatus: map['rsvp_status'] as String? ?? 'pending',
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'time_scenario_id': timeScenarioId,
      'user_id': userId,
      'rsvp_status': rsvpStatus,
      'updated_at': DateTime.now().toIso8601String(),
    };
  }
}

class TimePoll {
  final String id;
  final String documentId;
  final String title;
  final bool isClosed;
  final DateTime createdAt;
  final DateTime updatedAt;

  TimePoll({
    required this.id,
    required this.documentId,
    required this.title,
    this.isClosed = false,
    required this.createdAt,
    required this.updatedAt,
  });

  TimePoll copyWith({
    String? id,
    String? documentId,
    String? title,
    bool? isClosed,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return TimePoll(
      id: id ?? this.id,
      documentId: documentId ?? this.documentId,
      title: title ?? this.title,
      isClosed: isClosed ?? this.isClosed,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  factory TimePoll.fromMap(Map<String, dynamic> map) {
    return TimePoll(
      id: map['id'] as String,
      documentId: map['document_id'] as String,
      title: map['title'] as String,
      isClosed: map['is_closed'] as bool? ?? false,
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'document_id': documentId,
      'title': title,
      'is_closed': isClosed,
      'updated_at': DateTime.now().toIso8601String(),
    };
  }
}

class TimePollOption {
  final String id;
  final String pollId;
  final DateTime proposedStartTime;
  final DateTime? proposedEndTime;
  final String? label;
  final DateTime createdAt;

  TimePollOption({
    required this.id,
    required this.pollId,
    required this.proposedStartTime,
    this.proposedEndTime,
    this.label,
    required this.createdAt,
  });

  factory TimePollOption.fromMap(Map<String, dynamic> map) {
    return TimePollOption(
      id: map['id'] as String,
      pollId: map['poll_id'] as String,
      proposedStartTime: DateTime.parse(map['proposed_start_time'] as String),
      proposedEndTime: map['proposed_end_time'] != null ? DateTime.parse(map['proposed_end_time'] as String) : null,
      label: map['label'] as String?,
      createdAt: DateTime.parse(map['created_at'] as String),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'poll_id': pollId,
      'proposed_start_time': proposedStartTime.toUtc().toIso8601String(),
      'proposed_end_time': proposedEndTime?.toUtc().toIso8601String(),
      if (label != null) 'label': label,
    };
  }
}

class TimePollVote {
  final String optionId;
  final String userId;
  final DateTime createdAt;

  TimePollVote({
    required this.optionId,
    required this.userId,
    required this.createdAt,
  });

  factory TimePollVote.fromMap(Map<String, dynamic> map) {
    return TimePollVote(
      optionId: map['option_id'] as String,
      userId: map['user_id'] as String,
      createdAt: DateTime.parse(map['created_at'] as String),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'option_id': optionId,
      'user_id': userId,
    };
  }
}

/// Composite read model for rendering a TimePoll with its options and votes
class TimePollWithOptions {
  final TimePoll poll;
  final List<TimePollOption> options;
  final Map<String, List<TimePollVote>> votesByOptionId;

  const TimePollWithOptions({
    required this.poll,
    required this.options,
    required this.votesByOptionId,
  });

  int voteCountFor(String optionId) => votesByOptionId[optionId]?.length ?? 0;

  bool hasUserVoted(String optionId, String? userId) {
    if (userId == null) return false;
    return votesByOptionId[optionId]?.any((v) => v.userId == userId) ?? false;
  }

  int get totalVotes =>
      votesByOptionId.values.fold(0, (sum, votes) => sum + votes.length);

  TimePollOption? get leadingOption {
    if (options.isEmpty) return null;
    TimePollOption best = options.first;
    int bestCount = voteCountFor(best.id);
    for (final opt in options.skip(1)) {
      final count = voteCountFor(opt.id);
      if (count > bestCount) {
        best = opt;
        bestCount = count;
      }
    }
    return bestCount > 0 ? best : null;
  }
}

/// Lightweight expense item linked to a Trip scenario via expenses.time_scenario_id
class LinkedScenarioExpense {
  final String id;
  final String description;
  final double amount;
  final DateTime date;
  final String? category;

  const LinkedScenarioExpense({
    required this.id,
    required this.description,
    required this.amount,
    required this.date,
    this.category,
  });

  factory LinkedScenarioExpense.fromMap(Map<String, dynamic> map) {
    final rawAmount = map['money_flow'] ?? map['amount'] ?? 0;
    final rawDate = map['date'] ?? map['created_at'];
    return LinkedScenarioExpense(
      id: map['id'].toString(),
      description: (map['description'] as String?) ?? 'Spesa',
      amount: (rawAmount is num) ? rawAmount.toDouble() : double.tryParse(rawAmount.toString()) ?? 0.0,
      date: rawDate != null ? DateTime.tryParse(rawDate.toString()) ?? DateTime.now() : DateTime.now(),
      category: map['type'] as String?,
    );
  }
}
