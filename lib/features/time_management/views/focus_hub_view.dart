import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:solducci/blocs/time_management/focus_timer_cubit.dart';
import 'package:solducci/widgets/solducci_app_bar.dart';

class FocusHubView extends StatelessWidget {
  final String? heroTag;
  final FocusTimerCubit? cubit;

  const FocusHubView({
    super.key,
    this.heroTag,
    this.cubit,
  });

  @override
  Widget build(BuildContext context) {
    final child = const _FocusHubBody();
    final provider = cubit != null
        ? BlocProvider<FocusTimerCubit>.value(value: cubit!, child: child)
        : BlocProvider<FocusTimerCubit>(
            create: (_) => FocusTimerCubit()..loadRecentSessions(),
            child: child,
          );

    if (heroTag != null) {
      return Hero(
        tag: heroTag!,
        child: Material(
          type: MaterialType.transparency,
          child: provider,
        ),
      );
    }
    return provider;
  }
}

class _FocusHubBody extends StatefulWidget {
  const _FocusHubBody();

  @override
  State<_FocusHubBody> createState() => _FocusHubBodyState();
}

class _FocusHubBodyState extends State<_FocusHubBody> {
  final _labelController = TextEditingController();
  static const _presets = [15, 25, 50, 90];

  @override
  void dispose() {
    _labelController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<FocusTimerCubit, FocusTimerState>(
      listener: (context, state) {
        if (state.errorMessage != null) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Errore salvataggio sessione: ${state.errorMessage}')),
          );
        } else if (state.status == FocusTimerStatus.completed &&
            state.lastSavedSession != null &&
            !state.isSaving) {
          HapticFeedback.mediumImpact();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Sessione "${state.lastSavedSession!.label}" salvata (${state.lastSavedSession!.actualMinutes} min)!',
              ),
              backgroundColor: const Color(0xFF10B981),
            ),
          );
        }
      },
      builder: (context, state) {
        final isRunning = state.status == FocusTimerStatus.running;
        final isPaused = state.status == FocusTimerStatus.paused;
        final isActive = isRunning || isPaused;
        final cubit = context.read<FocusTimerCubit>();
        final todayMins = state.todayCompletedMinutes();

        return Scaffold(
          backgroundColor: const Color(0xFF09090B),
          appBar: SolducciAppBar(
            backgroundColor: Colors.transparent,
            elevation: 0,
            title: const Text(
              'Focus Mode',
              style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
            ),
            iconTheme: const IconThemeData(color: Colors.white),
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
            children: [
              // Today summary badge
              Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF59E0B).withOpacity(0.14),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: const Color(0xFFF59E0B).withOpacity(0.35),
                    ),
                  ),
                  child: Text(
                    'Oggi: $todayMins min di focus',
                    key: const Key('focus_today_minutes'),
                    style: const TextStyle(
                      color: Color(0xFFF59E0B),
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 20),

              // Preset chips
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 10,
                children: _presets.map((mins) {
                  final selected = state.plannedMinutes == mins;
                  return ChoiceChip(
                    key: Key('focus_preset_$mins'),
                    label: Text(
                      '$mins min',
                      style: TextStyle(
                        color: selected ? Colors.black : Colors.white70,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    selected: selected,
                    selectedColor: const Color(0xFFF59E0B),
                    backgroundColor: const Color(0xFF141417),
                    onSelected: isActive
                        ? null
                        : (_) {
                            HapticFeedback.selectionClick();
                            cubit.selectPresetMinutes(mins);
                          },
                  );
                }).toList(),
              ),
              const SizedBox(height: 18),

              // Session label input
              TextField(
                key: const Key('focus_label_field'),
                controller: _labelController,
                enabled: !isRunning,
                style: const TextStyle(color: Colors.white),
                textAlign: TextAlign.center,
                decoration: InputDecoration(
                  hintText: 'Su cosa ti stai concentrando? (es. Studio, Deep Work)',
                  hintStyle: const TextStyle(color: Colors.white30, fontSize: 14),
                  filled: true,
                  fillColor: const Color(0xFF141417),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                ),
                onChanged: cubit.updateLabel,
              ),
              const SizedBox(height: 28),

              // Circular progress ring
              Center(
                child: SizedBox(
                  width: 240,
                  height: 240,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Container(
                        width: 240,
                        height: 240,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFFF59E0B).withOpacity(isRunning ? 0.18 : 0.08),
                              blurRadius: 40,
                              spreadRadius: 8,
                            ),
                          ],
                        ),
                      ),
                      SizedBox(
                        width: 230,
                        height: 230,
                        child: CircularProgressIndicator(
                          value: state.progress,
                          strokeWidth: 8,
                          backgroundColor: const Color(0xFF1E1E22),
                          valueColor: const AlwaysStoppedAnimation<Color>(
                            Color(0xFFF59E0B),
                          ),
                        ),
                      ),
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            state.formattedTime,
                            key: const Key('focus_timer_display'),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 48,
                              fontWeight: FontWeight.w300,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            _statusSubtitle(state.status),
                            style: const TextStyle(
                              color: Colors.white54,
                              fontSize: 12,
                              letterSpacing: 1.1,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 32),

              // Controls
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (isActive) ...[
                    OutlinedButton.icon(
                      key: const Key('focus_reset_btn'),
                      onPressed: () {
                        HapticFeedback.lightImpact();
                        cubit.reset();
                      },
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      label: const Text('Reset'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white70,
                        side: const BorderSide(color: Colors.white24),
                        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(28),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                  ],
                  ElevatedButton.icon(
                    key: const Key('focus_primary_btn'),
                    onPressed: state.isSaving
                        ? null
                        : () {
                            HapticFeedback.mediumImpact();
                            if (isRunning) {
                              cubit.pause();
                            } else {
                              cubit.start();
                            }
                          },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFF59E0B),
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(horizontal: 34, vertical: 16),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(32),
                      ),
                    ),
                    icon: Icon(
                      isRunning ? Icons.pause_rounded : Icons.play_arrow_rounded,
                    ),
                    label: Text(
                      isRunning
                          ? 'PAUSA'
                          : (isPaused ? 'RIPRENDI' : 'START'),
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 1.5,
                      ),
                    ),
                  ),
                ],
              ),
              if (isPaused) ...[
                const SizedBox(height: 12),
                Center(
                  child: TextButton.icon(
                    key: const Key('focus_complete_now_btn'),
                    onPressed: state.isSaving ? null : () => cubit.completeNow(),
                    icon: const Icon(Icons.check_circle_outline, size: 16),
                    label: const Text('Termina e salva sessione'),
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xFF10B981),
                    ),
                  ),
                ),
              ],

              const SizedBox(height: 36),
              const Text(
                'Sessioni Recenti',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 12),
              if (state.recentSessions.isEmpty)
                const Text(
                  'Nessuna sessione registrata. Avvia un timer per iniziare.',
                  style: TextStyle(color: Colors.white38, fontSize: 13),
                )
              else
                ...state.recentSessions.take(8).map((s) {
                  final fmt = DateFormat('dd MMM · HH:mm', 'it_IT');
                  return Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFF141417),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: Colors.white10),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          s.isCompleted
                              ? Icons.check_circle_rounded
                              : Icons.timelapse_rounded,
                          color: s.isCompleted
                              ? const Color(0xFF10B981)
                              : Colors.white38,
                          size: 20,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                s.label,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                fmt.format(s.completedAt.toLocal()),
                                style: const TextStyle(
                                  color: Colors.white38,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          '${s.actualMinutes} min',
                          style: const TextStyle(
                            color: Color(0xFFF59E0B),
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  );
                }),
            ],
          ),
        );
      },
    );
  }

  String _statusSubtitle(FocusTimerStatus status) {
    switch (status) {
      case FocusTimerStatus.idle:
        return 'PRONTO';
      case FocusTimerStatus.running:
        return 'IN FOCUS';
      case FocusTimerStatus.paused:
        return 'IN PAUSA';
      case FocusTimerStatus.completed:
        return 'COMPLETATA';
    }
  }
}
