import 'package:solducci/widgets/solducci_app_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:solducci/service/time_management_service.dart';
import 'package:solducci/models/routine.dart';

class RoutineHub extends StatelessWidget {
  const RoutineHub({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF121212),
      appBar: SolducciAppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: const Text(
          'Hub Sveglie',
          style: TextStyle(
            fontFamily: 'Inter',
            fontWeight: FontWeight.w700,
            color: Colors.white,
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Abitudini',
            onPressed: () => context.push('/habits'),
            icon: const Icon(Icons.check_circle_outline),
          ),
          IconButton(
            onPressed: () => context.push('/space/time_management/create_routine'),
            icon: const Icon(Icons.add),
          ),
        ],
      ),
      body: StreamBuilder<List<RoutineTemplate>>(
        stream: TimeManagementService().routinesStream,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator(color: Color(0xFF8B5CF6)));
          }

          if (snapshot.hasError) {
            return Center(child: Text('Errore: ${snapshot.error}', style: const TextStyle(color: Colors.red)));
          }

          final routines = snapshot.data ?? [];

          if (routines.isEmpty) {
            return const Center(
              child: Text('Nessuna routine impostata.', style: TextStyle(color: Colors.white54)),
            );
          }

          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: routines.length,
            separatorBuilder: (context, index) => const SizedBox(height: 16),
            itemBuilder: (context, index) {
              return RoutineCard(template: routines[index]);
            },
          );
        },
      ),
    );
  }
}

class RoutineCard extends StatelessWidget {
  final RoutineTemplate template;

  const RoutineCard({super.key, required this.template});

  @override
  Widget build(BuildContext context) {
    final color = template.isActive ? const Color(0xFF3B82F6) : const Color(0xFFEF4444);

    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF1E1E1E),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: template.isActive ? color.withOpacity(0.5) : Colors.transparent, width: 1),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () {
              context.push('/space/time_management/routines/${template.id}');
            },
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          template.name,
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontWeight: FontWeight.bold,
                            fontSize: 18,
                            color: template.isActive ? Colors.white : Colors.white54,
                          ),
                        ),
                        const SizedBox(height: 8),
                        StreamBuilder<List<RoutineSchedule>>(
                          stream: TimeManagementService().getSchedulesStream(template.id),
                          builder: (context, snapshot) {
                            if (!snapshot.hasData || snapshot.data!.isEmpty) {
                              return const Text('Nessuna programmazione', style: TextStyle(color: Colors.white30));
                            }

                            final schedules = snapshot.data!;
                            final firstSchedule = schedules.first;
                            final targetTimeStr = '${firstSchedule.targetTime.hour.toString().padLeft(2, '0')}:${firstSchedule.targetTime.minute.toString().padLeft(2, '0')}';
                            
                            final days = schedules.map((s) => s.dayOfWeek).toSet().toList()..sort();
                            String daysStr = '${days.length} giorni'; 
                            if (days.length == 7) {
                              daysStr = 'Tutti i giorni';
                            } else if (days.length == 5 && days.contains(1) && days.contains(5)) {
                              daysStr = 'Lun - Ven';
                            } else if (days.length == 2 && days.contains(6) && days.contains(7)) {
                              daysStr = 'Sab - Dom';
                            } else if (days.length == 1) {
                              daysStr = '1 giorno a settimana';
                            }

                            final now = DateTime.now();
                            final todaySchedule = TimeManagementService.scheduleForWeekday(
                              schedules,
                              now.weekday,
                            );
                            final isPausedToday = todaySchedule != null &&
                                TimeManagementService.isPausedOnDate(
                                  todaySchedule.isPausedForToday,
                                  now,
                                );

                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Text(
                                      targetTimeStr,
                                      style: TextStyle(
                                        fontFamily: 'Inter',
                                        fontSize: 24,
                                        fontWeight: FontWeight.w800,
                                        color: template.isActive ? color : Colors.white30,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                      decoration: BoxDecoration(
                                        color: Colors.white10,
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(daysStr, style: const TextStyle(fontSize: 12, color: Colors.white70)),
                                    ),
                                  ],
                                ),
                                if (template.isActive && todaySchedule != null)
                                  _TodayCheckButton(templateId: template.id),
                                if (template.isActive && todaySchedule != null)
                                  TextButton.icon(
                                    onPressed: () {
                                      TimeManagementService().toggleRoutinePauseForToday(todaySchedule);
                                    },
                                    icon: Icon(isPausedToday ? Icons.play_circle_outline : Icons.pause_circle_outline, size: 16),
                                    label: Text(isPausedToday ? 'Riprendi Oggi' : 'Pausa Oggi', style: const TextStyle(fontSize: 12)),
                                    style: TextButton.styleFrom(
                                      foregroundColor: isPausedToday ? Colors.greenAccent : Colors.orangeAccent,
                                      padding: EdgeInsets.zero,
                                    ),
                                  ),
                              ],
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
                        onPressed: () async {
                          final confirmed = await showDialog<bool>(
                            context: context,
                            builder: (dialogCtx) => AlertDialog(
                              backgroundColor: const Color(0xFF1E1E1E),
                              title: const Text('Elimina routine?', style: TextStyle(color: Colors.white)),
                              content: Text(
                                'Vuoi eliminare "${template.name}" e tutte le sue sveglie?',
                                style: const TextStyle(color: Colors.white70),
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(dialogCtx, false),
                                  child: const Text('Annulla', style: TextStyle(color: Colors.white54)),
                                ),
                                TextButton(
                                  onPressed: () => Navigator.pop(dialogCtx, true),
                                  child: const Text('Elimina', style: TextStyle(color: Colors.redAccent)),
                                ),
                              ],
                            ),
                          );
                          if (confirmed == true) {
                            await TimeManagementService().deleteRoutine(template.id);
                          }
                        },
                      ),
                      Switch(
                        value: template.isActive,
                        onChanged: (val) {
                          TimeManagementService().updateRoutineStatus(template.id, val);
                        },
                        activeColor: const Color(0xFF10B981),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Quick "done today" check-in for a routine, shown on its card so habits can
/// be ticked without opening the dedicated Habits hub.
class _TodayCheckButton extends StatelessWidget {
  final String templateId;

  const _TodayCheckButton({required this.templateId});

  @override
  Widget build(BuildContext context) {
    final service = TimeManagementService();
    final today = DateTime.now();
    final todayKey = TimeManagementService.formatDateOnly(today);

    return StreamBuilder<List<RoutineCompletion>>(
      stream: service.watchRoutineCompletions(templateId),
      builder: (context, snapshot) {
        final isDone = (snapshot.data ?? const <RoutineCompletion>[])
            .any((c) => c.dateKey == todayKey);
        return TextButton.icon(
          key: Key('routine_today_check_$templateId'),
          onPressed: () {
            HapticFeedback.lightImpact();
            service.toggleRoutineCompletionForDate(templateId, today);
          },
          icon: Icon(
            isDone ? Icons.check_circle : Icons.radio_button_unchecked,
            size: 16,
          ),
          label: Text(
            isDone ? 'Fatto oggi' : 'Segna come fatto',
            style: const TextStyle(fontSize: 12),
          ),
          style: TextButton.styleFrom(
            foregroundColor:
                isDone ? const Color(0xFF10B981) : Colors.white70,
            padding: EdgeInsets.zero,
          ),
        );
      },
    );
  }
}
