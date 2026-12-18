import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:solducci/features/time_management/widgets/routine_editor_sections.dart';
import 'package:solducci/models/routine.dart';
import 'package:solducci/service/context_manager.dart';
import 'package:solducci/service/time_management_service.dart';
import 'package:solducci/widgets/solducci_app_bar.dart';

class HabitHubView extends StatelessWidget {
  final String? heroTag;
  final TimeManagementService? service;
  final DateTime? referenceDate;

  const HabitHubView({
    super.key,
    this.heroTag,
    this.service,
    this.referenceDate,
  });

  @override
  Widget build(BuildContext context) {
    final effectiveService = service ?? TimeManagementService();
    final contextManager = ContextManager();
    final today = referenceDate ?? DateTime.now();

    Widget content = Scaffold(
      backgroundColor: const Color(0xFF09090B),
      appBar: SolducciAppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: const Text(
          'Routine',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        iconTheme: const IconThemeData(color: Colors.white),
        actions: [
          IconButton(
            tooltip: 'Sveglie',
            icon: const Icon(Icons.alarm, color: Colors.white),
            onPressed: () => context.push('/space/time_management/routines'),
          ),
          IconButton(
            tooltip: 'Nuova routine',
            icon: const Icon(Icons.add, color: Colors.white),
            onPressed: () => context.push('/space/time_management/create_routine'),
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: contextManager,
        builder: (context, _) {
          return StreamBuilder<List<RoutineTemplate>>(
            stream: effectiveService.routinesStream,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting &&
                  !snapshot.hasData) {
                return const Center(
                  child: CircularProgressIndicator(color: Color(0xFFF59E0B)),
                );
              }
              if (snapshot.hasError) {
                return Center(
                  child: Text(
                    'Errore: ${snapshot.error}',
                    style: const TextStyle(color: Colors.redAccent),
                  ),
                );
              }

              final routines = snapshot.data ?? [];
              if (routines.isEmpty) {
                return const Center(
                  child: Text(
                    'Non hai ancora creato nessuna routine.\nCreala dal tasto "+"',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white54, fontSize: 16),
                  ),
                );
              }

              const palette = [
                Color(0xFFF59E0B),
                Color(0xFF10B981),
                Color(0xFF6366F1),
                Color(0xFF3B82F6),
              ];

              return ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: routines.length,
                itemBuilder: (context, index) {
                  return _HabitCard(
                    routine: routines[index],
                    color: palette[index % palette.length],
                    service: effectiveService,
                    referenceDate: today,
                  );
                },
              );
            },
          );
        },
      ),
    );

    if (heroTag != null) {
      content = Hero(
        tag: heroTag!,
        child: Material(
          type: MaterialType.transparency,
          child: content,
        ),
      );
    }

    return content;
  }
}

class _HabitCard extends StatelessWidget {
  final RoutineTemplate routine;
  final Color color;
  final TimeManagementService service;
  final DateTime referenceDate;

  const _HabitCard({
    required this.routine,
    required this.color,
    required this.service,
    required this.referenceDate,
  });

  static const _weekdayInitials = ['L', 'M', 'M', 'G', 'V', 'S', 'D'];

  @override
  Widget build(BuildContext context) {
    final days = RoutineCompletion.lastSevenDays(referenceDate);
    final todayKey = TimeManagementService.formatDateOnly(referenceDate);

    return StreamBuilder<List<RoutineSchedule>>(
      stream: service.getSchedulesStream(routine.id),
      builder: (context, scheduleSnapshot) {
        final scheduledWeekdays = (scheduleSnapshot.data ?? const <RoutineSchedule>[])
            .map((s) => s.dayOfWeek)
            .toSet();

        return StreamBuilder<List<RoutineCompletion>>(
          stream: service.watchRoutineCompletions(routine.id),
          builder: (context, snapshot) {
            final completions = snapshot.data ?? const <RoutineCompletion>[];
            final completedKeys = completions.map((c) => c.dateKey).toSet();
            final streak = RoutineCompletion.calculateConsecutiveStreak(
              completedKeys,
              referenceDate,
              scheduledWeekdays: scheduledWeekdays,
            );
            final isDoneToday = completedKeys.contains(todayKey);

        return Container(
          margin: const EdgeInsets.only(bottom: 16),
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: const Color(0xFF141417),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: isDoneToday ? color.withOpacity(0.55) : Colors.white10,
              width: 1.2,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: InkWell(
                      onTap: () =>
                          context.push('/space/time_management/routines/${routine.id}'),
                      child: Row(
                        children: [
                          Flexible(
                            child: Text(
                              routine.name,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 6),
                          const Icon(Icons.edit_outlined, size: 15, color: Colors.white38),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.local_fire_department,
                        color: streak > 0 ? Colors.orange : Colors.white30,
                        size: 20,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        streak == 1 ? '1 giorno' : '$streak giorni',
                        key: Key('habit_streak_${routine.id}'),
                        style: TextStyle(
                          color: streak > 0 ? Colors.orange : Colors.white38,
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              RoutineScheduleSummary(routine: routine, service: service),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: days.map((day) {
                  final key = TimeManagementService.formatDateOnly(day);
                  final isCompleted = completedKeys.contains(key);
                  final isToday = key == todayKey;
                  final initial = _weekdayInitials[day.weekday - 1];

                  return Column(
                    children: [
                      Text(
                        initial,
                        style: TextStyle(
                          color: isToday ? Colors.white : Colors.white38,
                          fontSize: 11,
                          fontWeight: isToday ? FontWeight.bold : FontWeight.normal,
                        ),
                      ),
                      const SizedBox(height: 6),
                      InkWell(
                        key: Key('habit_day_${routine.id}_$key'),
                        borderRadius: BorderRadius.circular(10),
                        onTap: () {
                          HapticFeedback.lightImpact();
                          service.toggleRoutineCompletionForDate(routine.id, day);
                        },
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 160),
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: isCompleted
                                ? color.withOpacity(0.85)
                                : const Color(0xFF222226),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: isToday
                                  ? Colors.white60
                                  : Colors.transparent,
                              width: 1.2,
                            ),
                          ),
                          child: isCompleted
                              ? const Icon(Icons.check, color: Colors.white, size: 18)
                              : Center(
                                  child: Text(
                                    '${day.day}',
                                    style: const TextStyle(
                                      color: Colors.white38,
                                      fontSize: 11,
                                    ),
                                  ),
                                ),
                        ),
                      ),
                    ],
                  );
                }).toList(),
              ),
            ],
          ),
        );
          },
        );
      },
    );
  }
}

/// "07:30 · Lun - Ven" line under a routine name.
class RoutineScheduleSummary extends StatefulWidget {
  final RoutineTemplate routine;
  final TimeManagementService service;

  const RoutineScheduleSummary({super.key, required this.routine, required this.service});

  @override
  State<RoutineScheduleSummary> createState() => _RoutineScheduleSummaryState();
}

class _RoutineScheduleSummaryState extends State<RoutineScheduleSummary> {
  late final Stream<List<RoutineSchedule>> _schedules =
      widget.service.getSchedulesStream(widget.routine.id);

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<RoutineSchedule>>(
      stream: _schedules,
      builder: (context, snapshot) {
        final schedules = snapshot.data;
        if (schedules == null) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            widget.routine.isActive
                ? describeSlots(schedules.map((s) => (day: s.dayOfWeek, time: s.targetTime)))
                : 'In pausa',
            style: const TextStyle(color: Colors.white54, fontSize: 12),
          ),
        );
      },
    );
  }
}
