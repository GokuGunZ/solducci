import 'dart:async';
import 'package:async/async.dart';
import 'package:flutter/foundation.dart';
import 'package:solducci/core/context/context_query_specification.dart';
import 'package:solducci/features/time_management/models/radar_availability.dart';
import 'package:solducci/features/time_management/models/scenario_preview.dart';
import 'package:solducci/features/time_management/services/alarm_platform.dart';
import 'package:solducci/features/time_management/services/routine_alarm_scheduler.dart';
import 'package:solducci/features/time_management/services/routine_task_link_service.dart';
import 'package:solducci/models/focus_session.dart';
import 'package:solducci/models/alarm_clock.dart';
import 'package:solducci/models/routine.dart';
import 'package:solducci/models/time_scenario.dart';
import 'package:solducci/service/context_manager.dart';
import 'package:solducci/service/task_service.dart';
import 'package:solducci/service/document_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class TimeManagementService {
  static final TimeManagementService _instance = TimeManagementService._internal();
  factory TimeManagementService() => _instance;
  TimeManagementService._internal();

  final _supabase = Supabase.instance.client;
  final _contextManager = ContextManager();

  // Manual refresh trigger for when Supabase Realtime is disabled or child rows update
  final _refreshTrigger = StreamController<void>.broadcast();
  void _triggerRefresh() => _refreshTrigger.add(null);

  /// Something was created without this service, e.g. by the floating bubble.
  void refreshAfterOutsideChanges() => _triggerRefresh();

  /// Fires after every local change to scenarios, routines, alarms or check-ins.
  Stream<void> get changes => _refreshTrigger.stream;

  String? get currentUserId => _supabase.auth.currentUser?.id;

  // ========================================
  // PURE HELPERS (Unit-testable without Supabase)
  // ========================================

  /// Formats a [DateTime] as canonical PostgreSQL `DATE` (`YYYY-MM-DD`).
  static String formatDateOnly(DateTime date) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  /// Checks whether [pausedDate] matches the calendar day of [reference].
  static bool isPausedOnDate(DateTime? pausedDate, DateTime reference) {
    if (pausedDate == null) return false;
    return pausedDate.year == reference.year &&
        pausedDate.month == reference.month &&
        pausedDate.day == reference.day;
  }

  /// Resolves the target `(userId, groupId)` ownership for a new TimeScenario document.
  ///
  /// Throws [StateError] if [context] is a multi-group View and neither
  /// [explicitUserId] nor [explicitGroupId] was chosen via `ViewGroupPickerSheet`.
  static ({String? userId, String? groupId}) resolveTargetOwnership({
    required ExpenseContext context,
    required String currentUserId,
    String? explicitUserId,
    String? explicitGroupId,
  }) {
    if (explicitGroupId != null && explicitGroupId.isNotEmpty) {
      return (userId: null, groupId: explicitGroupId);
    }
    if (explicitUserId != null && explicitUserId.isNotEmpty) {
      return (userId: explicitUserId, groupId: null);
    }
    if (context.isGroup && context.groupId != null) {
      return (userId: null, groupId: context.groupId);
    }
    if (context.isPersonal) {
      return (userId: currentUserId, groupId: null);
    }
    throw StateError(
      'Cannot create a TimeScenario in a View context without an explicit targetUserId or targetGroupId.',
    );
  }

  // ========================================
  // TIME SCENARIOS (Events, Trips, Outings, Radar)
  // ========================================

  Future<List<TimeScenario>> _fetchScenariosForContext(ExpenseContext context) async {
    final userId = _supabase.auth.currentUser?.id;
    if (userId == null) return <TimeScenario>[];

    final docs = await _supabase
        .from('documents')
        .select('id')
        .eq('document_type', 'time_scenario')
        .filterByContext(context, currentUserId: userId);

    final docIds = (docs as List).map((d) => d['id'] as String).toList();
    if (docIds.isEmpty) return <TimeScenario>[];

    final data = await _supabase
        .from('time_scenarios')
        .select()
        .inFilter('document_id', docIds)
        .order('start_date', ascending: true);

    return (data as List)
        .map((map) => TimeScenario.fromMap(map as Map<String, dynamic>))
        .toList();
  }

  /// Stream of Time Scenarios strictly scoped to an [ExpenseContext].
  /// Merges document stream updates with manual `_refreshTrigger` to avoid
  /// insert races and ensure child `time_scenarios` updates propagate immediately.
  Stream<List<TimeScenario>> watchTimeScenariosForContext(ExpenseContext context) {
    final docStream = DocumentService()
        .watchDocumentsForContext(context, 'time_scenario')
        .asyncMap((docs) async {
          if (docs.isEmpty) return <TimeScenario>[];
          final docIds = docs.map((d) => d.id).toList();
          final data = await _supabase
              .from('time_scenarios')
              .select()
              .inFilter('document_id', docIds)
              .order('start_date', ascending: true);
          return (data as List)
              .map((map) => TimeScenario.fromMap(map as Map<String, dynamic>))
              .toList();
        });

    final refreshStream = _refreshTrigger.stream.asyncMap(
      (_) => _fetchScenariosForContext(context),
    );

    return StreamGroup.merge([docStream, refreshStream]);
  }

  /// Group (null = personal) of every scenario and task list the user can see.
  /// Throws when offline.
  Future<Map<String, String?>> getDocumentGroups() async {
    final docs = await _supabase
        .from('documents')
        .select('id, group_id')
        .inFilter('document_type', ['time_scenario', 'todo']);
    return {
      for (final d in docs as List) d['id'] as String: d['group_id'] as String?,
    };
  }

  /// Every scenario the user can see, in all contexts. Throws when offline.
  Future<List<TimeScenario>> getAllTimeScenarios() async {
    final docs = await _supabase
        .from('documents')
        .select('id')
        .eq('document_type', 'time_scenario');
    final ids = (docs as List).map((d) => d['id'] as String).toList();
    if (ids.isEmpty) return [];
    final data =
        await _supabase.from('time_scenarios').select().inFilter('document_id', ids);
    return (data as List)
        .map((m) => TimeScenario.fromMap(m as Map<String, dynamic>))
        .toList();
  }

  /// Active routines owned by the user, in all contexts. Throws when offline.
  Future<List<RoutineTemplate>> getOwnActiveRoutines() async {
    final data = await _supabase
        .from('routine_templates')
        .select()
        .eq('user_id', currentUserId!)
        .eq('is_active', true);
    return (data as List)
        .map((m) => RoutineTemplate.fromMap(m as Map<String, dynamic>))
        .toList();
  }

  /// Moves [scenario] to [day], keeping its time and duration.
  Future<void> moveScenario(TimeScenario scenario, DateTime day) async {
    final moved = movedDates(scenario.startDate, scenario.endDate, day);
    await updateTimeScenario(
      scenario.copyWith(
        startDate: moved.start,
        endDate: moved.end,
        metadata: {...scenario.metadata, 'date_decided': true},
      ),
    );
  }

  /// Shifts by whole calendar days, so daylight saving never changes the hour.
  static ({DateTime start, DateTime? end}) movedDates(
    DateTime start,
    DateTime? end,
    DateTime day,
  ) {
    final from = start.toLocal();
    final days = DateTime.utc(day.year, day.month, day.day)
        .difference(DateTime.utc(from.year, from.month, from.day))
        .inDays;
    DateTime shift(DateTime d) =>
        DateTime(d.year, d.month, d.day + days, d.hour, d.minute);
    return (start: shift(from), end: end == null ? null : shift(end.toLocal()));
  }

  /// What the Bacheca shows on each card, read in a few batched queries.
  Future<Map<String, ScenarioPreview>> getScenarioPreviews(
    List<TimeScenario> scenarios,
  ) async {
    if (scenarios.isEmpty) return {};
    final ids = scenarios.map((s) => s.id).toList();
    final docIds = scenarios.map((s) => s.documentId).toList();
    final pantryIds = scenarios
        .map((s) => s.ghostPantryDocumentId)
        .whereType<String>()
        .where((id) => id.isNotEmpty)
        .toList();

    // A missing detail must not hide the others.
    Future<List<Map<String, dynamic>>> read(
      String table,
      String columns,
      String key,
      List<String> values,
    ) async {
      if (values.isEmpty) return [];
      try {
        final rows = await _supabase.from(table).select(columns).inFilter(key, values);
        return (rows as List).cast<Map<String, dynamic>>();
      } catch (e) {
        debugPrint('TimeManagementService.getScenarioPreviews $table: $e');
        return [];
      }
    }

    final results = await Future.wait([
      read('time_scenario_participants', '*', 'time_scenario_id', ids),
      read('time_polls', '*, time_poll_options(*, time_poll_votes(*))', 'document_id',
          docIds),
      read('expenses', 'amount, time_scenario_id', 'time_scenario_id', ids),
      read('pantry_items', 'document_id', 'document_id', pantryIds),
    ]);

    return {
      for (final s in scenarios)
        s.id: ScenarioPreview.fromRows(
          s,
          userId: currentUserId,
          participants: results[0],
          polls: results[1],
          expenses: results[2],
          pantryItems: results[3],
        ),
    };
  }

  /// Stream of Time Scenarios based on the current context
  Stream<List<TimeScenario>> get timeScenariosStream =>
      watchTimeScenariosForContext(_contextManager.currentContext);

  /// Get specific TimeScenario by its scenario ID
  Future<TimeScenario?> getScenarioById(String scenarioId) async {
    try {
      final response = await _supabase
          .from('time_scenarios')
          .select()
          .eq('id', scenarioId)
          .maybeSingle();

      if (response == null) return null;
      return TimeScenario.fromMap(response);
    } catch (e) {
      debugPrint('TimeManagementService.getScenarioById error: $e');
      return null;
    }
  }

  /// Reactive stream for a single [TimeScenario] by ID
  Stream<TimeScenario?> watchScenarioById(String scenarioId) {
    final supabaseStream = _supabase
        .from('time_scenarios')
        .stream(primaryKey: ['id'])
        .eq('id', scenarioId)
        .map((rows) => rows.isEmpty ? null : TimeScenario.fromMap(rows.first));

    final refreshStream = _refreshTrigger.stream.asyncMap(
      (_) => getScenarioById(scenarioId),
    );

    return StreamGroup.merge([supabaseStream, refreshStream]);
  }

  /// Get specific TimeScenario details by parent documentId
  Future<TimeScenario?> getScenarioDetails(String documentId) async {
    try {
      final response = await _supabase
          .from('time_scenarios')
          .select()
          .eq('document_id', documentId)
          .maybeSingle();

      if (response == null) return null;
      return TimeScenario.fromMap(response);
    } catch (e) {
      return null;
    }
  }

  /// Create a new Time Scenario with explicit context ownership enforcement.
  Future<TimeScenario> createTimeScenario(
    TimeScenario scenario, {
    List<TimeScenarioParticipant>? participants,
    String? targetUserId,
    String? targetGroupId,
    List<String>? initialPollOptions,
  }) async {
    final userId = _supabase.auth.currentUser?.id;
    if (userId == null) {
      throw StateError('User must be authenticated to create a TimeScenario.');
    }

    final ownership = resolveTargetOwnership(
      context: _contextManager.currentContext,
      currentUserId: userId,
      explicitUserId: targetUserId,
      explicitGroupId: targetGroupId,
    );

    final nowIso = DateTime.now().toIso8601String();

    // 1. Create the parent Document first
    final docData = {
      'document_type': 'time_scenario',
      'title': scenario.title,
      'group_id': ownership.groupId,
      'user_id': ownership.userId,
      'created_at': nowIso,
      'updated_at': nowIso,
      'metadata': {},
    };

    final docResponse = await _supabase
        .from('documents')
        .insert(docData)
        .select()
        .single();

    final newDocumentId = docResponse['id'] as String;

    // 2. Link the generated documentId to the scenario and insert
    final scenarioData = scenario.toMap();
    scenarioData['document_id'] = newDocumentId;

    final response = await _supabase
        .from('time_scenarios')
        .insert(scenarioData)
        .select()
        .single();

    final created = TimeScenario.fromMap(response);

    if (participants != null && participants.isNotEmpty) {
      for (final p in participants) {
        final pMap = p.toMap();
        pMap['time_scenario_id'] = created.id;
        await _supabase.from('time_scenario_participants').insert(pMap);
      }
    }

    // 3. If outing included initial poll options, seed a real TimePoll
    if (initialPollOptions != null && initialPollOptions.isNotEmpty) {
      await createPoll(
        documentId: newDocumentId,
        title: scenario.title,
        options: initialPollOptions
            .where((o) => o.trim().isNotEmpty)
            .map((label) => (
                  startTime: scenario.startDate,
                  endTime: scenario.endDate,
                  label: label.trim(),
                ))
            .toList(),
      );
    }

    _triggerRefresh();
    return created;
  }

  /// Fetches the current authenticated user's profile nickname and avatar_url.
  Future<({String userId, String nickname, String? avatarUrl})?>
      getCurrentUserProfileSummary() async {
    final user = _supabase.auth.currentUser;
    if (user == null) return null;
    try {
      final profile = await _supabase
          .from('profiles')
          .select('nickname, email, avatar_url')
          .eq('id', user.id)
          .maybeSingle();
      final nick = (profile?['nickname'] as String?)?.trim();
      final email = (profile?['email'] as String?)?.trim() ?? user.email;
      final displayName = (nick != null && nick.isNotEmpty)
          ? nick
          : ((email != null && email.contains('@'))
              ? email.split('@').first
              : 'Tu');
      return (
        userId: user.id,
        nickname: displayName,
        avatarUrl: profile?['avatar_url'] as String?,
      );
    } catch (_) {
      return (userId: user.id, nickname: 'Tu', avatarUrl: null);
    }
  }

  /// Persists a user's activity votes and selected/proposed time slot on a Radar scenario.
  Future<TimeScenario> submitRadarResponse({
    required TimeScenario scenario,
    required Set<String> selectedActivities,
    String? selectedSlotId,
    String? newProposedSlotLabel,
  }) async {
    final userId = _supabase.auth.currentUser?.id;
    if (userId == null) {
      throw StateError('User must be authenticated to respond to a Radar slot.');
    }

    final radar = RadarAvailabilityData.fromScenario(scenario);
    final updatedMetadata = radar.applyUserResponse(
      userId: userId,
      selectedActivities: selectedActivities,
      selectedSlotId: selectedSlotId,
      newProposedSlotLabel: newProposedSlotLabel,
    );

    final updatedScenario = scenario.copyWith(metadata: updatedMetadata);
    await updateTimeScenario(updatedScenario);
    return updatedScenario;
  }

  /// Update Time Scenario and touch parent Document so streams re-emit.
  Future<void> updateTimeScenario(TimeScenario scenario) async {
    final nowIso = DateTime.now().toIso8601String();
    await _supabase
        .from('time_scenarios')
        .update(scenario.toMap())
        .eq('id', scenario.id);

    await _supabase
        .from('documents')
        .update({
          'title': scenario.title,
          'updated_at': nowIso,
        })
        .eq('id', scenario.documentId);

    _triggerRefresh();
  }

  /// Delete Time Scenario cleanly by deleting its parent `documents` row
  /// (and any linked Ghost Pantry `dispensa` document) so PostgreSQL
  /// `ON DELETE CASCADE` removes all child rows with zero orphans.
  Future<void> deleteTimeScenario(String scenarioId) async {
    final row = await _supabase
        .from('time_scenarios')
        .select('document_id, metadata')
        .eq('id', scenarioId)
        .maybeSingle();

    if (row == null) return;

    final documentId = row['document_id'] as String?;
    final metadata = row['metadata'] is Map
        ? Map<String, dynamic>.from(row['metadata'] as Map)
        : <String, dynamic>{};
    final ghostPantryDocId = metadata['ghost_pantry_document_id'] as String?;

    if (ghostPantryDocId != null && ghostPantryDocId.isNotEmpty) {
      await _supabase.from('documents').delete().eq('id', ghostPantryDocId);
    }

    if (documentId != null && documentId.isNotEmpty) {
      await _supabase.from('documents').delete().eq('id', documentId);
    } else {
      await _supabase.from('time_scenarios').delete().eq('id', scenarioId);
    }

    _triggerRefresh();
  }

  // ========================================
  // TRIP EXPENSES & GHOST PANTRY (M1)
  // ========================================

  /// Fetch expenses linked to a scenario via `expenses.time_scenario_id`
  Future<List<LinkedScenarioExpense>> getLinkedExpenses(String scenarioId) async {
    try {
      final data = await _supabase
          .from('expenses')
          .select('id, description, amount, date, type, created_at')
          .eq('time_scenario_id', scenarioId)
          .order('date', ascending: false);

      return (data as List)
          .map((m) => LinkedScenarioExpense.fromMap(m as Map<String, dynamic>))
          .toList();
    } catch (e) {
      debugPrint('TimeManagementService.getLinkedExpenses error: $e');
      return <LinkedScenarioExpense>[];
    }
  }

  /// Links an existing expense (created through the standard add-expense flow)
  /// to a scenario via `expenses.time_scenario_id`.
  Future<void> linkExpenseToScenario(int expenseId, String scenarioId) async {
    await _supabase
        .from('expenses')
        .update({'time_scenario_id': scenarioId})
        .eq('id', expenseId);
    _triggerRefresh();
  }

  /// Returns the group that owns [scenario]'s parent document, or `null` when
  /// the scenario is personal.
  Future<String?> getScenarioGroupId(TimeScenario scenario) async {
    final parentDoc = await _supabase
        .from('documents')
        .select('group_id')
        .eq('id', scenario.documentId)
        .single();
    return parentDoc['group_id'] as String?;
  }

  /// Creates an expense directly linked to [scenario] via `expenses.time_scenario_id`,
  /// inheriting the scenario's parent document ownership (`user_id` / `group_id`).
  Future<LinkedScenarioExpense> addLinkedExpense({
    required TimeScenario scenario,
    required String description,
    required double amount,
    String type = 'altro',
    DateTime? date,
  }) async {
    final currentUid = _supabase.auth.currentUser?.id;
    if (currentUid == null) {
      throw StateError('User must be authenticated to add a linked expense.');
    }

    final parentDoc = await _supabase
        .from('documents')
        .select('user_id, group_id')
        .eq('id', scenario.documentId)
        .single();

    final groupId = parentDoc['group_id'] as String?;
    final ownerUserId = groupId != null ? null : (parentDoc['user_id'] as String? ?? currentUid);

    final row = await _supabase
        .from('expenses')
        .insert({
          'description': description.trim(),
          'amount': amount.abs(),
          'date': (date ?? DateTime.now()).toIso8601String(),
          'type': type,
          'user_id': ownerUserId,
          'group_id': groupId,
          if (groupId != null) 'paid_by': currentUid,
          'time_scenario_id': scenario.id,
        })
        .select('id, description, amount, date, type, created_at')
        .single();

    _triggerRefresh();
    return LinkedScenarioExpense.fromMap(row);
  }

  /// Ensures a Trip scenario has a dedicated Ghost Pantry (`dispensa`) document
  /// inheriting the exact `user_id`/`group_id` of the scenario's parent document.
  Future<String> ensureGhostPantryDocument(TimeScenario scenario) async {
    final existing = scenario.ghostPantryDocumentId;
    if (existing != null && existing.isNotEmpty) {
      return existing;
    }

    final parentDoc = await _supabase
        .from('documents')
        .select('user_id, group_id')
        .eq('id', scenario.documentId)
        .single();

    final nowIso = DateTime.now().toIso8601String();
    final pantryDoc = await _supabase
        .from('documents')
        .insert({
          'document_type': 'dispensa',
          'title': 'Dispensa: ${scenario.title}',
          'user_id': parentDoc['user_id'],
          'group_id': parentDoc['group_id'],
          'created_at': nowIso,
          'updated_at': nowIso,
          'metadata': {
            'is_ghost_pantry': true,
            'linked_time_scenario_id': scenario.id,
          },
        })
        .select('id')
        .single();

    final pantryDocId = pantryDoc['id'] as String;
    final updatedMetadata = Map<String, dynamic>.from(scenario.metadata)
      ..['ghost_pantry_enabled'] = true
      ..['ghost_pantry_document_id'] = pantryDocId;

    await updateTimeScenario(scenario.copyWith(metadata: updatedMetadata));
    return pantryDocId;
  }

  // ========================================
  // RSVP (Participants)
  // ========================================

  Future<void> updateRsvp(String timeScenarioId, String status) async {
    final userId = _supabase.auth.currentUser?.id;
    if (userId == null) return;

    await _supabase.from('time_scenario_participants').upsert({
      'time_scenario_id': timeScenarioId,
      'user_id': userId,
      'rsvp_status': status,
      'updated_at': DateTime.now().toIso8601String(),
    });
    _triggerRefresh();
  }

  Stream<List<TimeScenarioParticipant>> getParticipantsStream(String timeScenarioId) {
    final supabaseStream = _supabase
        .from('time_scenario_participants')
        .stream(primaryKey: ['time_scenario_id', 'user_id'])
        .eq('time_scenario_id', timeScenarioId)
        .map((data) => data.map((map) => TimeScenarioParticipant.fromMap(map)).toList());

    return StreamGroup.merge([
      supabaseStream,
      _refreshTrigger.stream.asyncMap((_) async {
        final data = await _supabase
            .from('time_scenario_participants')
            .select()
            .eq('time_scenario_id', timeScenarioId);
        return (data as List)
            .map((m) => TimeScenarioParticipant.fromMap(m as Map<String, dynamic>))
            .toList();
      }),
    ]);
  }

  // ========================================
  // TIME POLLING (Outings — M1)
  // ========================================

  Future<List<TimePollWithOptions>> fetchPollsForDocument(String documentId) async {
    final pollRows = await _supabase
        .from('time_polls')
        .select()
        .eq('document_id', documentId)
        .order('created_at', ascending: false);

    final polls = (pollRows as List)
        .map((m) => TimePoll.fromMap(m as Map<String, dynamic>))
        .toList();
    if (polls.isEmpty) return <TimePollWithOptions>[];

    final pollIds = polls.map((p) => p.id).toList();
    final optionRows = await _supabase
        .from('time_poll_options')
        .select()
        .inFilter('poll_id', pollIds)
        .order('proposed_start_time', ascending: true);

    final options = (optionRows as List)
        .map((m) => TimePollOption.fromMap(m as Map<String, dynamic>))
        .toList();

    final optionIds = options.map((o) => o.id).toList();
    final votes = <TimePollVote>[];
    if (optionIds.isNotEmpty) {
      final voteRows = await _supabase
          .from('time_poll_votes')
          .select()
          .inFilter('option_id', optionIds);
      votes.addAll(
        (voteRows as List)
            .map((m) => TimePollVote.fromMap(m as Map<String, dynamic>)),
      );
    }

    final votesByOption = <String, List<TimePollVote>>{};
    for (final v in votes) {
      votesByOption.putIfAbsent(v.optionId, () => []).add(v);
    }

    return polls.map((poll) {
      final pollOpts = options.where((o) => o.pollId == poll.id).toList();
      final pollVotes = <String, List<TimePollVote>>{
        for (final opt in pollOpts) opt.id: votesByOption[opt.id] ?? const [],
      };
      return TimePollWithOptions(
        poll: poll,
        options: pollOpts,
        votesByOptionId: pollVotes,
      );
    }).toList();
  }

  Stream<List<TimePollWithOptions>> watchPollsForDocument(String documentId) {
    final pollsStream = _supabase
        .from('time_polls')
        .stream(primaryKey: ['id'])
        .eq('document_id', documentId)
        .asyncMap((_) => fetchPollsForDocument(documentId));

    final refreshStream = _refreshTrigger.stream.asyncMap(
      (_) => fetchPollsForDocument(documentId),
    );

    return StreamGroup.merge([pollsStream, refreshStream]);
  }

  Future<TimePoll> createPoll({
    required String documentId,
    required String title,
    required List<({DateTime startTime, DateTime? endTime, String? label})> options,
  }) async {
    final pollRow = await _supabase
        .from('time_polls')
        .insert({
          'document_id': documentId,
          'title': title,
          'is_closed': false,
        })
        .select()
        .single();

    final poll = TimePoll.fromMap(pollRow);

    if (options.isNotEmpty) {
      final optionPayload = options
          .map((opt) => {
                'poll_id': poll.id,
                'proposed_start_time': opt.startTime.toUtc().toIso8601String(),
                'proposed_end_time': opt.endTime?.toUtc().toIso8601String(),
                if (opt.label != null && opt.label!.isNotEmpty) 'label': opt.label,
              })
          .toList();
      await _supabase.from('time_poll_options').insert(optionPayload);
    }

    _triggerRefresh();
    return poll;
  }

  Future<void> togglePollVote(String optionId) async {
    final userId = _supabase.auth.currentUser?.id;
    if (userId == null) return;

    final existing = await _supabase
        .from('time_poll_votes')
        .select('option_id')
        .eq('option_id', optionId)
        .eq('user_id', userId)
        .maybeSingle();

    if (existing != null) {
      await _supabase
          .from('time_poll_votes')
          .delete()
          .eq('option_id', optionId)
          .eq('user_id', userId);
    } else {
      await _supabase.from('time_poll_votes').insert({
        'option_id': optionId,
        'user_id': userId,
      });
    }

    _triggerRefresh();
  }

  Future<void> closePoll(
    String pollId, {
    TimeScenario? scenarioToUpdate,
    TimePollOption? winningOption,
  }) async {
    await _supabase
        .from('time_polls')
        .update({
          'is_closed': true,
          'updated_at': DateTime.now().toIso8601String(),
        })
        .eq('id', pollId);

    if (scenarioToUpdate != null && winningOption != null) {
      final updated = scenarioToUpdate.copyWith(
        startDate: winningOption.proposedStartTime,
        endDate: winningOption.proposedEndTime ?? scenarioToUpdate.endDate,
        location: (winningOption.label != null && winningOption.label!.isNotEmpty)
            ? winningOption.label
            : scenarioToUpdate.location,
        metadata: {
          ...scenarioToUpdate.metadata,
          // Options about the place keep the placeholder date: nothing decided.
          if (!winningOption.proposedStartTime
              .isAtSameMomentAs(scenarioToUpdate.startDate))
            'date_decided': true,
        },
      );
      await updateTimeScenario(updated);
      return;
    }

    _triggerRefresh();
  }

  // ========================================
  // ROUTINES & ALARMS
  // ========================================

  /// Stream of RoutineTemplates strictly scoped to an [ExpenseContext]
  Stream<List<RoutineTemplate>> watchRoutinesForContext(ExpenseContext context) {
    final userId = _supabase.auth.currentUser?.id;
    if (userId == null) return Stream.value([]);

    final supabaseStream = _supabase
        .from('routine_templates')
        .stream(primaryKey: ['id'])
        .map((data) {
          final list = data.map((map) => RoutineTemplate.fromMap(map)).toList();
          return list.where((r) {
            if (context.isPersonal) {
              return r.userId == userId && r.groupId == null;
            } else if (context.isGroup) {
              return r.groupId == context.groupId;
            } else if (context.isView) {
              final inGroups = context.groupIds.contains(r.groupId);
              final isPersonalInView = context.includesPersonal &&
                  r.userId == userId &&
                  r.groupId == null;
              return inGroups || isPersonalInView;
            }
            return false;
          }).toList();
        });

    return StreamGroup.merge([
      supabaseStream,
      _refreshTrigger.stream.asyncMap((_) async {
        final data = await _supabase
            .from('routine_templates')
            .select()
            .filterByContext(context, currentUserId: userId);
        return (data as List)
            .map((m) => RoutineTemplate.fromMap(m as Map<String, dynamic>))
            .toList();
      }),
    ]);
  }

  Stream<List<RoutineTemplate>> get routinesStream =>
      watchRoutinesForContext(_contextManager.currentContext);

  /// One-off read of the routines of the current context (or all user
  /// contexts when [allContexts] is true, e.g. for the device alarm hub).
  Future<List<RoutineTemplate>> getRoutines({bool allContexts = false}) async {
    final userId = _supabase.auth.currentUser?.id;
    if (userId == null) return const [];
    final base = _supabase.from('routine_templates').select();
    final filtered = allContexts
        ? base.eq('user_id', userId)
        : base.filterByContext(_contextManager.currentContext, currentUserId: userId);
    final data = await filtered.order('name', ascending: true);
    return (data as List)
        .map((m) => RoutineTemplate.fromMap(m as Map<String, dynamic>))
        .toList();
  }

  Stream<List<RoutineAlarm>> getAlarmsStream(String templateId) {
    final supabaseStream = _supabase
        .from('routine_alarms')
        .stream(primaryKey: ['id'])
        .eq('routine_template_id', templateId)
        .order('offset_minutes', ascending: true)
        .map((data) => data.map((map) => RoutineAlarm.fromMap(map)).toList());

    return StreamGroup.merge([
      supabaseStream,
      _refreshTrigger.stream.asyncMap((_) async {
        final data = await _supabase
            .from('routine_alarms')
            .select()
            .eq('routine_template_id', templateId);
        return (data as List)
            .map((m) => RoutineAlarm.fromMap(m as Map<String, dynamic>))
            .toList();
      }),
    ]);
  }

  Stream<List<RoutineSchedule>> getSchedulesStream(String templateId) {
    final supabaseStream = _supabase
        .from('routine_schedules')
        .stream(primaryKey: ['id'])
        .eq('routine_template_id', templateId)
        .map((data) => data.map((map) => RoutineSchedule.fromMap(map)).toList());

    return StreamGroup.merge([
      supabaseStream,
      _refreshTrigger.stream.asyncMap((_) async {
        final data = await _supabase
            .from('routine_schedules')
            .select()
            .eq('routine_template_id', templateId);
        return (data as List)
            .map((m) => RoutineSchedule.fromMap(m as Map<String, dynamic>))
            .toList();
      }),
    ]);
  }

  /// Pauses (or resumes) every time slot [templateId] has today.
  Future<void> setRoutinePausedToday(String templateId, bool paused) async {
    final now = DateTime.now();
    await _supabase
        .from('routine_schedules')
        .update({'is_paused_for_today': paused ? formatDateOnly(now) : null})
        .eq('routine_template_id', templateId)
        .eq('day_of_week', now.weekday);
    await _syncAlarmsForTemplateId(templateId);
    _triggerRefresh();
  }

  /// Re-registers native alarms for every routine owned by the current user.
  ///
  /// Native alarms live only on the device that scheduled them, so this runs
  /// at startup/login to cover routines created before M4, on another device,
  /// or before a reinstall.
  Future<void> resyncAllRoutineAlarms() async {
    final userId = _supabase.auth.currentUser?.id;
    if (userId == null) return;
    try {
      final rows = await _supabase
          .from('routine_templates')
          .select()
          .eq('user_id', userId);
      final routines =
          (rows as List).map((m) => RoutineTemplate.fromMap(m as Map<String, dynamic>)).toList();
      final ids = routines.map((r) => r.id).toList();
      final schedules = await getSchedulesForTemplates(ids);
      final alarms = await getAlarmsForTemplates(ids);
      final clocks = await getAlarmClocks();
      final now = DateTime.now();
      final planned = <PlannedAlarm>[
        for (final r in routines)
          ...RoutineAlarmScheduler.planRoutine(
            template: r,
            schedules: schedules.where((s) => s.routineTemplateId == r.id).toList(),
            alarms: alarms.where((a) => a.routineTemplateId == r.id).toList(),
            now: now,
          ),
        for (final c in clocks) ...RoutineAlarmScheduler.planClock(c, now),
      ];
      // Only reached when everything was read: an offline start must never
      // wipe the alarms already registered.
      await RoutineAlarmScheduler().replaceAll(planned);
      await RoutineTaskLinkService()
          .resetStaleTasks(routines.map((r) => r.taskId).whereType<String>());
    } catch (e) {
      debugPrint('TimeManagementService.resyncAllRoutineAlarms warning: $e');
    }
  }

  Future<void> _syncAlarmsForTemplateId(String templateId) async {
    try {
      final template = await getRoutineById(templateId);
      if (template == null) return;
      final schedules = await getSchedulesForTemplate(templateId);
      final alarms = await getAlarmsForTemplate(templateId);
      await RoutineAlarmScheduler().syncRoutineAlarms(
        template: template,
        schedules: schedules,
        alarms: alarms,
      );
    } catch (e) {
      debugPrint('TimeManagementService._syncAlarmsForTemplateId warning: $e');
    }
  }

  /// Creates a routine with its task in the "Routine" list, whose sub-tasks are
  /// [steps]. Returns false when the routine was saved but its task was not.
  Future<bool> createRoutineTemplate(
    RoutineTemplate template,
    List<RoutineSchedule> schedules,
    List<RoutineAlarm> alarms, {
    List<String> steps = const [],
  }) async {
    final response = await _supabase
        .from('routine_templates')
        .insert(template.toMap())
        .select()
        .single();
    final created = RoutineTemplate.fromMap(response);
    await _insertSchedulesAndAlarms(created.id, schedules, alarms);
    await _syncAlarmsForTemplateId(created.id);

    var linked = true;
    try {
      final taskId = await RoutineTaskLinkService().ensureTask(created);
      await RoutineTaskLinkService()
          .addSteps(created.copyWith(taskId: taskId), steps);
    } catch (e) {
      debugPrint('TimeManagementService.createRoutineTemplate task link: $e');
      linked = false;
    }
    _triggerRefresh();
    return linked;
  }

  Future<void> _insertSchedulesAndAlarms(
    String templateId,
    List<RoutineSchedule> schedules,
    List<RoutineAlarm> alarms,
  ) async {
    if (schedules.isNotEmpty) {
      await _supabase.from('routine_schedules').insert([
        for (final s in schedules) s.toMap()..['routine_template_id'] = templateId,
      ]);
    }
    if (alarms.isNotEmpty) {
      await _supabase.from('routine_alarms').insert([
        for (final a in alarms) a.toMap()..['routine_template_id'] = templateId,
      ]);
    }
  }

  /// Update routine template status (active/inactive)
  Future<void> updateRoutineStatus(String id, bool isActive) async {
    await _supabase
        .from('routine_templates')
        .update({'is_active': isActive})
        .eq('id', id);
    await _syncAlarmsForTemplateId(id);
    _triggerRefresh();
  }

  /// Fetch a single [RoutineTemplate] by ID.
  Future<RoutineTemplate?> getRoutineById(String templateId) async {
    try {
      final response = await _supabase
          .from('routine_templates')
          .select()
          .eq('id', templateId)
          .maybeSingle();
      if (response == null) return null;
      return RoutineTemplate.fromMap(response);
    } catch (e) {
      debugPrint('TimeManagementService.getRoutineById error: $e');
      return null;
    }
  }

  /// Fetch schedules for a routine template once.
  Future<List<RoutineSchedule>> getSchedulesForTemplate(String templateId) async {
    final data = await _supabase
        .from('routine_schedules')
        .select()
        .eq('routine_template_id', templateId)
        .order('day_of_week', ascending: true);
    return (data as List)
        .map((m) => RoutineSchedule.fromMap(m as Map<String, dynamic>))
        .toList();
  }

  /// Fetch the schedules of several routines at once.
  Future<List<RoutineSchedule>> getSchedulesForTemplates(List<String> ids) async {
    if (ids.isEmpty) return const [];
    final data = await _supabase
        .from('routine_schedules')
        .select()
        .inFilter('routine_template_id', ids);
    return (data as List)
        .map((m) => RoutineSchedule.fromMap(m as Map<String, dynamic>))
        .toList();
  }

  /// Fetch the alarms of several routines at once.
  Future<List<RoutineAlarm>> getAlarmsForTemplates(List<String> ids) async {
    if (ids.isEmpty) return const [];
    final data = await _supabase
        .from('routine_alarms')
        .select()
        .inFilter('routine_template_id', ids);
    return (data as List)
        .map((m) => RoutineAlarm.fromMap(m as Map<String, dynamic>))
        .toList();
  }

  /// Which of [ids] the current user checked in on [date].
  Future<Set<String>> getCompletedRoutineIds(List<String> ids, DateTime date) async {
    final userId = _supabase.auth.currentUser?.id;
    if (userId == null || ids.isEmpty) return const {};
    final data = await _supabase
        .from('routine_completions')
        .select('routine_template_id')
        .eq('user_id', userId)
        .eq('completed_date', formatDateOnly(date))
        .inFilter('routine_template_id', ids);
    return {for (final m in (data as List)) m['routine_template_id'] as String};
  }

  /// Fetch alarms for a routine template once.
  Future<List<RoutineAlarm>> getAlarmsForTemplate(String templateId) async {
    final data = await _supabase
        .from('routine_alarms')
        .select()
        .eq('routine_template_id', templateId)
        .order('offset_minutes', ascending: true);
    return (data as List)
        .map((m) => RoutineAlarm.fromMap(m as Map<String, dynamic>))
        .toList();
  }

  /// Updates an existing routine template, replacing its schedules and alarms.
  Future<void> updateRoutineTemplate({
    required String templateId,
    required String name,
    String? description,
    required bool isActive,
    int? durationMinutes,
    required List<RoutineSchedule> schedules,
    required List<RoutineAlarm> alarms,
  }) async {
    await _supabase.from('routine_templates').update({
      'name': name,
      'description': description,
      'is_active': isActive,
      'duration_minutes': durationMinutes,
      'updated_at': DateTime.now().toIso8601String(),
    }).eq('id', templateId);

    await _supabase
        .from('routine_schedules')
        .delete()
        .eq('routine_template_id', templateId);
    await _supabase
        .from('routine_alarms')
        .delete()
        .eq('routine_template_id', templateId);
    await _insertSchedulesAndAlarms(templateId, schedules, alarms);

    try {
      final taskId = (await getRoutineById(templateId))?.taskId;
      if (taskId != null) await RoutineTaskLinkService().renameTask(taskId, name);
    } catch (e) {
      debugPrint('TimeManagementService.updateRoutineTemplate task rename: $e');
    }

    await _syncAlarmsForTemplateId(templateId);
    _triggerRefresh();
  }

  // ========================================
  // HABIT COMPLETIONS (M2)
  // ========================================

  /// Streams the current user's [RoutineCompletion] history for [templateId].
  Stream<List<RoutineCompletion>> watchRoutineCompletions(String templateId) {
    final userId = _supabase.auth.currentUser?.id;
    if (userId == null) return Stream.value(const []);

    final supabaseStream = _supabase
        .from('routine_completions')
        .stream(primaryKey: ['id'])
        .eq('routine_template_id', templateId)
        .map(
          (rows) => rows
              .map((m) => RoutineCompletion.fromMap(m))
              .where((c) => c.userId == userId)
              .toList(),
        );

    final refreshStream = _refreshTrigger.stream.asyncMap((_) async {
      final data = await _supabase
          .from('routine_completions')
          .select()
          .eq('routine_template_id', templateId)
          .eq('user_id', userId)
          .order('completed_date', ascending: false);
      return (data as List)
          .map((m) => RoutineCompletion.fromMap(m as Map<String, dynamic>))
          .toList();
    });

    return StreamGroup.merge([supabaseStream, refreshStream]);
  }

  /// Toggles a daily check-in for [templateId] on [date] for the current user.
  /// Returns `true` if the date is now marked completed, `false` if unmarked.
  Future<bool> toggleRoutineCompletionForDate(
    String templateId,
    DateTime date,
  ) async {
    final userId = _supabase.auth.currentUser?.id;
    if (userId == null) return false;

    final existing = await _supabase
        .from('routine_completions')
        .select('id')
        .eq('routine_template_id', templateId)
        .eq('user_id', userId)
        .eq('completed_date', formatDateOnly(date))
        .maybeSingle();
    final done = existing == null;
    await setRoutineCompletionForDate(templateId, date, done: done);
    return done;
  }

  /// Marks [templateId] as done (or not) on [date]. Today's check-in is also
  /// mirrored on the routine's task unless [syncTask] is false.
  Future<void> setRoutineCompletionForDate(
    String templateId,
    DateTime date, {
    required bool done,
    bool syncTask = true,
  }) async {
    final userId = _supabase.auth.currentUser?.id;
    if (userId == null) return;

    final dateKey = formatDateOnly(date);
    if (done) {
      await _supabase.from('routine_completions').upsert(
        {
          'routine_template_id': templateId,
          'user_id': userId,
          'completed_date': dateKey,
        },
        onConflict: 'routine_template_id,user_id,completed_date',
        ignoreDuplicates: true,
      );
    } else {
      await _supabase
          .from('routine_completions')
          .delete()
          .eq('routine_template_id', templateId)
          .eq('user_id', userId)
          .eq('completed_date', dateKey);
    }
    _triggerRefresh();

    if (!syncTask || dateKey != formatDateOnly(DateTime.now())) return;
    try {
      final taskId = (await getRoutineById(templateId))?.taskId;
      if (taskId != null) {
        await RoutineTaskLinkService().applyCheckInToTask(taskId, done: done);
        _triggerRefresh();
      }
    } catch (e) {
      debugPrint('TimeManagementService.setRoutineCompletionForDate task: $e');
    }
  }

  // ========================================
  // STANDALONE ALARMS
  // ========================================

  Future<List<AlarmClock>> getAlarmClocks() async {
    final userId = _supabase.auth.currentUser?.id;
    if (userId == null) return const [];
    final data = await _supabase
        .from('alarm_clocks')
        .select()
        .eq('user_id', userId)
        .order('alarm_time', ascending: true);
    return (data as List)
        .map((m) => AlarmClock.fromMap(m as Map<String, dynamic>))
        .toList();
  }

  /// Creates or updates [clock] and registers it on this device.
  Future<void> saveAlarmClock(AlarmClock clock) async {
    final row = await _supabase
        .from('alarm_clocks')
        .upsert(clock.toMap())
        .select()
        .single();
    await RoutineAlarmScheduler().syncClock(AlarmClock.fromMap(row));
    _triggerRefresh();
  }

  Future<void> deleteAlarmClock(String id) async {
    await _supabase.from('alarm_clocks').delete().eq('id', id);
    await RoutineAlarmScheduler().cancelClock(id);
    _triggerRefresh();
  }

  // ========================================
  // FOCUS SESSIONS (M3)
  // ========================================

  /// Persists a completed or abandoned Focus Mode session for the current user.
  Future<FocusSession?> recordFocusSession({
    required String label,
    required int plannedMinutes,
    required int actualSeconds,
    required DateTime startedAt,
    DateTime? completedAt,
    String status = 'completed',
  }) async {
    final userId = _supabase.auth.currentUser?.id;
    if (userId == null) return null;

    final ctx = _contextManager.currentContext;
    final now = completedAt ?? DateTime.now();
    final draft = FocusSession(
      id: '',
      userId: userId,
      groupId: ctx.isGroup ? ctx.groupId : null,
      label: label,
      plannedMinutes: plannedMinutes,
      actualSeconds: actualSeconds,
      status: status,
      startedAt: startedAt,
      completedAt: now,
      createdAt: now,
    );

    final row = await _supabase
        .from('focus_sessions')
        .insert(draft.toInsertMap())
        .select()
        .single();
    return FocusSession.fromMap(row);
  }

  /// Fetches the current user's recent Focus Mode sessions.
  Future<List<FocusSession>> getRecentFocusSessions({int limit = 15}) async {
    final userId = _supabase.auth.currentUser?.id;
    if (userId == null) return const <FocusSession>[];

    try {
      final data = await _supabase
          .from('focus_sessions')
          .select()
          .eq('user_id', userId)
          .order('completed_at', ascending: false)
          .limit(limit);
      return (data as List)
          .map((m) => FocusSession.fromMap(m as Map<String, dynamic>))
          .toList();
    } catch (e) {
      debugPrint('TimeManagementService.getRecentFocusSessions error: $e');
      return const <FocusSession>[];
    }
  }

  /// Delete Routine Template (cascades manually to avoid FK constraint errors)
  Future<void> deleteRoutine(String id) async {
    await RoutineAlarmScheduler().cancelRoutineAlarms(id);
    final taskId = (await getRoutineById(id))?.taskId;
    await _supabase.from('routine_completions').delete().eq('routine_template_id', id);
    await _supabase.from('routine_schedules').delete().eq('routine_template_id', id);
    await _supabase.from('routine_alarms').delete().eq('routine_template_id', id);
    await _supabase.from('routine_templates').delete().eq('id', id);
    if (taskId != null) {
      try {
        await TaskService().deleteTask(taskId);
      } catch (e) {
        debugPrint('TimeManagementService.deleteRoutine task: $e');
      }
    }
    _triggerRefresh();
  }
}
