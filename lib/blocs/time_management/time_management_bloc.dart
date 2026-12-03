import 'dart:async';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:solducci/service/context_manager.dart';
import 'package:solducci/service/time_management_service.dart';
import 'time_management_event.dart';
import 'time_management_state.dart';

class TimeManagementBloc extends Bloc<TimeManagementEvent, TimeManagementState> {
  final TimeManagementService _service;
  final ContextManager _contextManager;
  StreamSubscription? _scenariosSubscription;

  TimeManagementBloc({
    TimeManagementService? service,
    ContextManager? contextManager,
  })  : _service = service ?? TimeManagementService(),
        _contextManager = contextManager ?? ContextManager(),
        super(TimeManagementInitial()) {
    on<SubscribeToTimeScenarios>(_onSubscribeToTimeScenarios);
    on<TimeScenariosUpdated>(_onTimeScenariosUpdated);
    on<CreateTimeScenarioRequested>(_onCreateTimeScenarioRequested);
    on<DeleteTimeScenarioRequested>(_onDeleteTimeScenarioRequested);

    _contextManager.addListener(_onContextChanged);
  }

  void _onContextChanged() {
    add(SubscribeToTimeScenarios());
  }

  void _onSubscribeToTimeScenarios(
    SubscribeToTimeScenarios event,
    Emitter<TimeManagementState> emit,
  ) {
    emit(TimeManagementLoading());

    _scenariosSubscription?.cancel();
    _scenariosSubscription = _service.timeScenariosStream.listen(
      (scenarios) {
        add(TimeScenariosUpdated(scenarios));
      },
      onError: (error) {
        emit(TimeManagementError(error.toString()));
      },
    );
  }

  void _onTimeScenariosUpdated(
    TimeScenariosUpdated event,
    Emitter<TimeManagementState> emit,
  ) {
    emit(TimeManagementLoaded(scenarios: event.scenarios));
  }

  Future<void> _onCreateTimeScenarioRequested(
    CreateTimeScenarioRequested event,
    Emitter<TimeManagementState> emit,
  ) async {
    try {
      await _service.createTimeScenario(
        event.scenario,
        targetUserId: event.targetUserId,
        targetGroupId: event.targetGroupId,
      );
    } catch (e) {
      emit(TimeManagementError(e.toString()));
    }
  }

  Future<void> _onDeleteTimeScenarioRequested(
    DeleteTimeScenarioRequested event,
    Emitter<TimeManagementState> emit,
  ) async {
    try {
      await _service.deleteTimeScenario(event.scenarioId);
    } catch (e) {
      emit(TimeManagementError(e.toString()));
    }
  }

  @override
  Future<void> close() {
    _contextManager.removeListener(_onContextChanged);
    _scenariosSubscription?.cancel();
    return super.close();
  }
}
