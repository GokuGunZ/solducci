import 'dart:async';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:solducci/features/space/models/space_connection.dart';
import 'package:solducci/features/space/services/cross_space_link_service.dart';
import 'package:solducci/models/time_scenario.dart';
import 'package:solducci/service/time_management_service.dart';

// ============================================================================
// EVENTS
// ============================================================================

abstract class ScenarioDetailEvent extends Equatable {
  const ScenarioDetailEvent();

  @override
  List<Object?> get props => [];
}

class LoadScenarioDetail extends ScenarioDetailEvent {
  final String scenarioId;
  const LoadScenarioDetail(this.scenarioId);

  @override
  List<Object?> get props => [scenarioId];
}

class _ScenarioStreamUpdated extends ScenarioDetailEvent {
  final TimeScenario? scenario;
  const _ScenarioStreamUpdated(this.scenario);

  @override
  List<Object?> get props => [scenario];
}

class _ParticipantsStreamUpdated extends ScenarioDetailEvent {
  final List<TimeScenarioParticipant> participants;
  const _ParticipantsStreamUpdated(this.participants);

  @override
  List<Object?> get props => [participants];
}

class _PollsStreamUpdated extends ScenarioDetailEvent {
  final List<TimePollWithOptions> polls;
  const _PollsStreamUpdated(this.polls);

  @override
  List<Object?> get props => [polls];
}

class UpdateRsvpRequested extends ScenarioDetailEvent {
  final String status; // 'attending', 'maybe', 'declined'
  const UpdateRsvpRequested(this.status);

  @override
  List<Object?> get props => [status];
}

class CreatePollRequested extends ScenarioDetailEvent {
  final String title;
  final List<({DateTime startTime, DateTime? endTime, String? label})> options;

  const CreatePollRequested({
    required this.title,
    required this.options,
  });

  @override
  List<Object?> get props => [title, options];
}

class TogglePollVoteRequested extends ScenarioDetailEvent {
  final String optionId;
  const TogglePollVoteRequested(this.optionId);

  @override
  List<Object?> get props => [optionId];
}

class ClosePollRequested extends ScenarioDetailEvent {
  final String pollId;
  final TimePollOption? winningOption;

  const ClosePollRequested({
    required this.pollId,
    this.winningOption,
  });

  @override
  List<Object?> get props => [pollId, winningOption];
}

class OpenOrCreateGhostPantryRequested extends ScenarioDetailEvent {
  const OpenOrCreateGhostPantryRequested();
}

class UpdateScenarioRequested extends ScenarioDetailEvent {
  final TimeScenario scenario;
  const UpdateScenarioRequested(this.scenario);

  @override
  List<Object?> get props => [scenario];
}

class RefreshLinkedDocumentsRequested extends ScenarioDetailEvent {
  const RefreshLinkedDocumentsRequested();
}

/// Reloads the expenses linked to the scenario (after the standard
/// add-expense modal created one).
class RefreshLinkedExpensesRequested extends ScenarioDetailEvent {
  const RefreshLinkedExpensesRequested();
}

class AddLinkedExpenseRequested extends ScenarioDetailEvent {
  final String description;
  final double amount;

  const AddLinkedExpenseRequested({
    required this.description,
    required this.amount,
  });

  @override
  List<Object?> get props => [description, amount];
}

class DeleteCurrentScenarioRequested extends ScenarioDetailEvent {
  const DeleteCurrentScenarioRequested();
}

// ============================================================================
// STATES
// ============================================================================

abstract class ScenarioDetailState extends Equatable {
  const ScenarioDetailState();

  @override
  List<Object?> get props => [];
}

class ScenarioDetailInitial extends ScenarioDetailState {}

class ScenarioDetailLoading extends ScenarioDetailState {}

class ScenarioDetailNotFound extends ScenarioDetailState {}

class ScenarioDetailLoaded extends ScenarioDetailState {
  final TimeScenario scenario;
  final List<TimeScenarioParticipant> participants;
  final List<TimePollWithOptions> polls;
  final List<LinkedScenarioExpense> linkedExpenses;
  final List<LinkedSpaceDocument> linkedDocuments;
  final String? currentUserId;
  final bool isActionBusy;
  final String? openedGhostPantryDocId;
  final bool isDeleted;
  final String? actionError;

  const ScenarioDetailLoaded({
    required this.scenario,
    this.participants = const [],
    this.polls = const [],
    this.linkedExpenses = const [],
    this.linkedDocuments = const [],
    this.currentUserId,
    this.isActionBusy = false,
    this.openedGhostPantryDocId,
    this.isDeleted = false,
    this.actionError,
  });

  String? get myRsvpStatus {
    if (currentUserId == null) return null;
    for (final p in participants) {
      if (p.userId == currentUserId) return p.rsvpStatus;
    }
    return null;
  }

  int get attendingCount =>
      participants.where((p) => p.rsvpStatus == 'attending').length;
  int get maybeCount =>
      participants.where((p) => p.rsvpStatus == 'maybe').length;
  int get declinedCount =>
      participants.where((p) => p.rsvpStatus == 'declined').length;

  double get totalLinkedExpenses =>
      linkedExpenses.fold(0.0, (sum, e) => sum + e.amount.abs());

  ScenarioDetailLoaded copyWith({
    TimeScenario? scenario,
    List<TimeScenarioParticipant>? participants,
    List<TimePollWithOptions>? polls,
    List<LinkedScenarioExpense>? linkedExpenses,
    List<LinkedSpaceDocument>? linkedDocuments,
    String? currentUserId,
    bool? isActionBusy,
    String? openedGhostPantryDocId,
    bool clearGhostPantryNav = false,
    bool? isDeleted,
    String? actionError,
    bool clearActionError = false,
  }) {
    return ScenarioDetailLoaded(
      scenario: scenario ?? this.scenario,
      participants: participants ?? this.participants,
      polls: polls ?? this.polls,
      linkedExpenses: linkedExpenses ?? this.linkedExpenses,
      linkedDocuments: linkedDocuments ?? this.linkedDocuments,
      currentUserId: currentUserId ?? this.currentUserId,
      isActionBusy: isActionBusy ?? this.isActionBusy,
      openedGhostPantryDocId: clearGhostPantryNav
          ? null
          : (openedGhostPantryDocId ?? this.openedGhostPantryDocId),
      isDeleted: isDeleted ?? this.isDeleted,
      actionError: clearActionError ? null : (actionError ?? this.actionError),
    );
  }

  @override
  List<Object?> get props => [
        scenario,
        participants,
        polls,
        linkedExpenses,
        linkedDocuments,
        currentUserId,
        isActionBusy,
        openedGhostPantryDocId,
        isDeleted,
        actionError,
      ];
}

class ScenarioDetailError extends ScenarioDetailState {
  final String message;
  const ScenarioDetailError(this.message);

  @override
  List<Object?> get props => [message];
}

// ============================================================================
// BLOC
// ============================================================================

class ScenarioDetailBloc extends Bloc<ScenarioDetailEvent, ScenarioDetailState> {
  final TimeManagementService _service;
  final CrossSpaceLinkService _crossSpaceService;
  StreamSubscription<TimeScenario?>? _scenarioSub;
  StreamSubscription<List<TimeScenarioParticipant>>? _participantsSub;
  StreamSubscription<List<TimePollWithOptions>>? _pollsSub;

  ScenarioDetailBloc({
    TimeManagementService? service,
    CrossSpaceLinkService? crossSpaceService,
  })  : _service = service ?? TimeManagementService(),
        _crossSpaceService = crossSpaceService ?? CrossSpaceLinkService(),
        super(ScenarioDetailInitial()) {
    on<LoadScenarioDetail>(_onLoad);
    on<_ScenarioStreamUpdated>(_onScenarioUpdated);
    on<_ParticipantsStreamUpdated>(_onParticipantsUpdated);
    on<_PollsStreamUpdated>(_onPollsUpdated);
    on<UpdateRsvpRequested>(_onUpdateRsvp);
    on<CreatePollRequested>(_onCreatePoll);
    on<TogglePollVoteRequested>(_onTogglePollVote);
    on<ClosePollRequested>(_onClosePoll);
    on<OpenOrCreateGhostPantryRequested>(_onOpenOrCreateGhostPantry);
    on<UpdateScenarioRequested>(_onUpdateScenario);
    on<RefreshLinkedDocumentsRequested>(_onRefreshLinkedDocuments);
    on<RefreshLinkedExpensesRequested>(_onRefreshLinkedExpenses);
    on<AddLinkedExpenseRequested>(_onAddLinkedExpense);
    on<DeleteCurrentScenarioRequested>(_onDeleteScenario);
  }

  Future<void> _onLoad(
    LoadScenarioDetail event,
    Emitter<ScenarioDetailState> emit,
  ) async {
    emit(ScenarioDetailLoading());
    await _cancelSubscriptions();

    try {
      final scenario = await _service.getScenarioById(event.scenarioId);
      if (scenario == null) {
        emit(ScenarioDetailNotFound());
        return;
      }

      final expenses = scenario.scenarioType == 'trip'
          ? await _service.getLinkedExpenses(scenario.id)
          : const <LinkedScenarioExpense>[];
      final linkedDocs = await _crossSpaceService
          .getLinkedDocumentsForSource(scenario.documentId);

      emit(
        ScenarioDetailLoaded(
          scenario: scenario,
          linkedExpenses: expenses,
          linkedDocuments: linkedDocs,
          currentUserId: _service.currentUserId,
        ),
      );

      _scenarioSub = _service.watchScenarioById(scenario.id).listen(
        (updated) => add(_ScenarioStreamUpdated(updated)),
      );

      _participantsSub = _service.getParticipantsStream(scenario.id).listen(
        (participants) => add(_ParticipantsStreamUpdated(participants)),
      );

      if (scenario.scenarioType == 'outing') {
        _pollsSub = _service.watchPollsForDocument(scenario.documentId).listen(
          (polls) => add(_PollsStreamUpdated(polls)),
        );
      }
    } catch (e) {
      emit(ScenarioDetailError(e.toString()));
    }
  }

  void _onScenarioUpdated(
    _ScenarioStreamUpdated event,
    Emitter<ScenarioDetailState> emit,
  ) {
    final current = state;
    if (event.scenario == null) {
      if (current is ScenarioDetailLoaded && current.isDeleted) return;
      emit(ScenarioDetailNotFound());
      return;
    }
    if (current is ScenarioDetailLoaded) {
      emit(current.copyWith(scenario: event.scenario));
    }
  }

  void _onParticipantsUpdated(
    _ParticipantsStreamUpdated event,
    Emitter<ScenarioDetailState> emit,
  ) {
    final current = state;
    if (current is ScenarioDetailLoaded) {
      emit(current.copyWith(participants: event.participants));
    }
  }

  void _onPollsUpdated(
    _PollsStreamUpdated event,
    Emitter<ScenarioDetailState> emit,
  ) {
    final current = state;
    if (current is ScenarioDetailLoaded) {
      emit(current.copyWith(polls: event.polls));
    }
  }

  Future<void> _onUpdateRsvp(
    UpdateRsvpRequested event,
    Emitter<ScenarioDetailState> emit,
  ) async {
    final current = state;
    if (current is! ScenarioDetailLoaded) return;

    emit(current.copyWith(isActionBusy: true, clearActionError: true));
    try {
      await _service.updateRsvp(current.scenario.id, event.status);
      final after = state;
      if (after is ScenarioDetailLoaded) {
        emit(after.copyWith(isActionBusy: false));
      }
    } catch (e) {
      final after = state;
      if (after is ScenarioDetailLoaded) {
        emit(after.copyWith(isActionBusy: false, actionError: e.toString()));
      }
    }
  }

  Future<void> _onCreatePoll(
    CreatePollRequested event,
    Emitter<ScenarioDetailState> emit,
  ) async {
    final current = state;
    if (current is! ScenarioDetailLoaded) return;

    emit(current.copyWith(isActionBusy: true, clearActionError: true));
    try {
      await _service.createPoll(
        documentId: current.scenario.documentId,
        title: event.title,
        options: event.options,
      );
      final after = state;
      if (after is ScenarioDetailLoaded) {
        emit(after.copyWith(isActionBusy: false));
      }
    } catch (e) {
      final after = state;
      if (after is ScenarioDetailLoaded) {
        emit(after.copyWith(isActionBusy: false, actionError: e.toString()));
      }
    }
  }

  Future<void> _onTogglePollVote(
    TogglePollVoteRequested event,
    Emitter<ScenarioDetailState> emit,
  ) async {
    final current = state;
    if (current is! ScenarioDetailLoaded) return;

    try {
      await _service.togglePollVote(event.optionId);
    } catch (e) {
      final after = state;
      if (after is ScenarioDetailLoaded) {
        emit(after.copyWith(actionError: e.toString()));
      }
    }
  }

  Future<void> _onClosePoll(
    ClosePollRequested event,
    Emitter<ScenarioDetailState> emit,
  ) async {
    final current = state;
    if (current is! ScenarioDetailLoaded) return;

    emit(current.copyWith(isActionBusy: true, clearActionError: true));
    try {
      await _service.closePoll(
        event.pollId,
        scenarioToUpdate: event.winningOption != null ? current.scenario : null,
        winningOption: event.winningOption,
      );
      final after = state;
      if (after is ScenarioDetailLoaded) {
        emit(after.copyWith(isActionBusy: false));
      }
    } catch (e) {
      final after = state;
      if (after is ScenarioDetailLoaded) {
        emit(after.copyWith(isActionBusy: false, actionError: e.toString()));
      }
    }
  }

  Future<void> _onOpenOrCreateGhostPantry(
    OpenOrCreateGhostPantryRequested event,
    Emitter<ScenarioDetailState> emit,
  ) async {
    final current = state;
    if (current is! ScenarioDetailLoaded) return;

    emit(current.copyWith(isActionBusy: true, clearActionError: true, clearGhostPantryNav: true));
    try {
      final pantryDocId = await _service.ensureGhostPantryDocument(current.scenario);
      final after = state;
      if (after is ScenarioDetailLoaded) {
        emit(after.copyWith(isActionBusy: false, openedGhostPantryDocId: pantryDocId));
      }
    } catch (e) {
      final after = state;
      if (after is ScenarioDetailLoaded) {
        emit(after.copyWith(isActionBusy: false, actionError: e.toString()));
      }
    }
  }

  Future<void> _onUpdateScenario(
    UpdateScenarioRequested event,
    Emitter<ScenarioDetailState> emit,
  ) async {
    final current = state;
    if (current is! ScenarioDetailLoaded) return;

    emit(current.copyWith(isActionBusy: true, clearActionError: true));
    try {
      await _service.updateTimeScenario(event.scenario);
      final after = state;
      if (after is ScenarioDetailLoaded) {
        emit(after.copyWith(scenario: event.scenario, isActionBusy: false));
      }
    } catch (e) {
      final after = state;
      if (after is ScenarioDetailLoaded) {
        emit(after.copyWith(isActionBusy: false, actionError: e.toString()));
      }
    }
  }

  Future<void> _onRefreshLinkedExpenses(
    RefreshLinkedExpensesRequested event,
    Emitter<ScenarioDetailState> emit,
  ) async {
    final current = state;
    if (current is! ScenarioDetailLoaded) return;
    try {
      final expenses = await _service.getLinkedExpenses(current.scenario.id);
      final after = state;
      if (after is ScenarioDetailLoaded) {
        emit(after.copyWith(linkedExpenses: expenses));
      }
    } catch (e) {
      final after = state;
      if (after is ScenarioDetailLoaded) {
        emit(after.copyWith(actionError: e.toString()));
      }
    }
  }

  Future<void> _onRefreshLinkedDocuments(
    RefreshLinkedDocumentsRequested event,
    Emitter<ScenarioDetailState> emit,
  ) async {
    final current = state;
    if (current is! ScenarioDetailLoaded) return;
    final linkedDocs = await _crossSpaceService
        .getLinkedDocumentsForSource(current.scenario.documentId);
    final after = state;
    if (after is ScenarioDetailLoaded) {
      emit(after.copyWith(linkedDocuments: linkedDocs));
    }
  }

  Future<void> _onAddLinkedExpense(
    AddLinkedExpenseRequested event,
    Emitter<ScenarioDetailState> emit,
  ) async {
    final current = state;
    if (current is! ScenarioDetailLoaded) return;

    emit(current.copyWith(isActionBusy: true, clearActionError: true));
    try {
      final created = await _service.addLinkedExpense(
        scenario: current.scenario,
        description: event.description,
        amount: event.amount,
      );
      final after = state;
      if (after is ScenarioDetailLoaded) {
        emit(
          after.copyWith(
            isActionBusy: false,
            linkedExpenses: [created, ...after.linkedExpenses],
          ),
        );
      }
    } catch (e) {
      final after = state;
      if (after is ScenarioDetailLoaded) {
        emit(after.copyWith(isActionBusy: false, actionError: e.toString()));
      }
    }
  }

  Future<void> _onDeleteScenario(
    DeleteCurrentScenarioRequested event,
    Emitter<ScenarioDetailState> emit,
  ) async {
    final current = state;
    if (current is! ScenarioDetailLoaded) return;

    emit(current.copyWith(isActionBusy: true, clearActionError: true));
    try {
      await _service.deleteTimeScenario(current.scenario.id);
      emit(current.copyWith(isActionBusy: false, isDeleted: true));
    } catch (e) {
      final after = state;
      if (after is ScenarioDetailLoaded) {
        emit(after.copyWith(isActionBusy: false, actionError: e.toString()));
      }
    }
  }

  Future<void> _cancelSubscriptions() async {
    await _scenarioSub?.cancel();
    await _participantsSub?.cancel();
    await _pollsSub?.cancel();
    _scenarioSub = null;
    _participantsSub = null;
    _pollsSub = null;
  }

  @override
  Future<void> close() async {
    await _cancelSubscriptions();
    return super.close();
  }
}
