import 'dart:async';
import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:solducci/models/focus_session.dart';
import 'package:solducci/service/time_management_service.dart';

enum FocusTimerStatus { idle, running, paused, completed }

class FocusTimerState extends Equatable {
  final int plannedMinutes;
  final int remainingSeconds;
  final FocusTimerStatus status;
  final String label;
  final DateTime? startedAt;
  final List<FocusSession> recentSessions;
  final bool isSaving;
  final FocusSession? lastSavedSession;
  final String? errorMessage;

  const FocusTimerState({
    this.plannedMinutes = 25,
    this.remainingSeconds = 25 * 60,
    this.status = FocusTimerStatus.idle,
    this.label = '',
    this.startedAt,
    this.recentSessions = const [],
    this.isSaving = false,
    this.lastSavedSession,
    this.errorMessage,
  });

  int get totalSeconds => plannedMinutes * 60;

  int get elapsedSeconds =>
      (totalSeconds - remainingSeconds).clamp(0, totalSeconds);

  double get progress =>
      totalSeconds > 0 ? elapsedSeconds / totalSeconds : 0.0;

  String get formattedTime {
    final mins = (remainingSeconds ~/ 60).toString().padLeft(2, '0');
    final secs = (remainingSeconds % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  int todayCompletedMinutes([DateTime? reference]) {
    final ref = (reference ?? DateTime.now()).toLocal();
    int seconds = 0;
    for (final s in recentSessions) {
      final completed = s.completedAt.toLocal();
      if (s.isCompleted &&
          completed.year == ref.year &&
          completed.month == ref.month &&
          completed.day == ref.day) {
        seconds += s.actualSeconds;
      }
    }
    return (seconds / 60).round();
  }

  FocusTimerState copyWith({
    int? plannedMinutes,
    int? remainingSeconds,
    FocusTimerStatus? status,
    String? label,
    DateTime? startedAt,
    bool clearStartedAt = false,
    List<FocusSession>? recentSessions,
    bool? isSaving,
    FocusSession? lastSavedSession,
    bool clearLastSaved = false,
    String? errorMessage,
    bool clearError = false,
  }) {
    return FocusTimerState(
      plannedMinutes: plannedMinutes ?? this.plannedMinutes,
      remainingSeconds: remainingSeconds ?? this.remainingSeconds,
      status: status ?? this.status,
      label: label ?? this.label,
      startedAt: clearStartedAt ? null : (startedAt ?? this.startedAt),
      recentSessions: recentSessions ?? this.recentSessions,
      isSaving: isSaving ?? this.isSaving,
      lastSavedSession:
          clearLastSaved ? null : (lastSavedSession ?? this.lastSavedSession),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }

  @override
  List<Object?> get props => [
        plannedMinutes,
        remainingSeconds,
        status,
        label,
        startedAt,
        recentSessions,
        isSaving,
        lastSavedSession,
        errorMessage,
      ];
}

class FocusTimerCubit extends Cubit<FocusTimerState> {
  final TimeManagementService _service;
  Timer? _ticker;

  FocusTimerCubit({TimeManagementService? service})
      : _service = service ?? TimeManagementService(),
        super(const FocusTimerState());

  Future<void> loadRecentSessions() async {
    final sessions = await _service.getRecentFocusSessions();
    if (!isClosed) {
      emit(state.copyWith(recentSessions: sessions));
    }
  }

  void selectPresetMinutes(int minutes) {
    if (state.status == FocusTimerStatus.running ||
        state.status == FocusTimerStatus.paused) {
      return;
    }
    if (minutes <= 0) return;
    emit(
      state.copyWith(
        plannedMinutes: minutes,
        remainingSeconds: minutes * 60,
        status: FocusTimerStatus.idle,
        clearStartedAt: true,
        clearLastSaved: true,
        clearError: true,
      ),
    );
  }

  void updateLabel(String value) {
    emit(state.copyWith(label: value));
  }

  void start() {
    if (state.status == FocusTimerStatus.running) return;
    final remaining = state.status == FocusTimerStatus.completed
        ? state.totalSeconds
        : state.remainingSeconds;
    final started = state.startedAt ?? DateTime.now();

    emit(
      state.copyWith(
        remainingSeconds: remaining,
        status: FocusTimerStatus.running,
        startedAt: started,
        clearLastSaved: true,
        clearError: true,
      ),
    );

    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => tick());
  }

  void pause() {
    if (state.status != FocusTimerStatus.running) return;
    _ticker?.cancel();
    emit(state.copyWith(status: FocusTimerStatus.paused));
  }

  @visibleForTesting
  Future<void> tick() async {
    if (state.status != FocusTimerStatus.running) return;
    final next = state.remainingSeconds - 1;
    if (next <= 0) {
      _ticker?.cancel();
      emit(state.copyWith(remainingSeconds: 0, status: FocusTimerStatus.completed));
      await _persistSession(status: 'completed');
    } else {
      emit(state.copyWith(remainingSeconds: next));
    }
  }

  Future<void> completeNow() async {
    if (state.status != FocusTimerStatus.running &&
        state.status != FocusTimerStatus.paused) {
      return;
    }
    _ticker?.cancel();
    emit(state.copyWith(status: FocusTimerStatus.completed));
    await _persistSession(status: 'completed');
  }

  Future<void> reset({bool saveAbandoned = false}) async {
    _ticker?.cancel();
    if (saveAbandoned && state.elapsedSeconds >= 60) {
      await _persistSession(status: 'abandoned');
    }
    emit(
      state.copyWith(
        remainingSeconds: state.totalSeconds,
        status: FocusTimerStatus.idle,
        clearStartedAt: true,
        clearError: true,
      ),
    );
  }

  Future<void> _persistSession({required String status}) async {
    emit(state.copyWith(isSaving: true, clearError: true));
    try {
      final saved = await _service.recordFocusSession(
        label: state.label.trim().isEmpty ? 'Focus' : state.label.trim(),
        plannedMinutes: state.plannedMinutes,
        actualSeconds: state.elapsedSeconds > 0
            ? state.elapsedSeconds
            : state.totalSeconds,
        startedAt: state.startedAt ?? DateTime.now(),
        status: status,
      );
      final updatedList = saved != null
          ? [saved, ...state.recentSessions]
          : state.recentSessions;
      if (!isClosed) {
        emit(
          state.copyWith(
            isSaving: false,
            lastSavedSession: saved,
            recentSessions: updatedList,
          ),
        );
      }
    } catch (e) {
      if (!isClosed) {
        emit(state.copyWith(isSaving: false, errorMessage: e.toString()));
      }
    }
  }

  @override
  Future<void> close() {
    _ticker?.cancel();
    return super.close();
  }
}
