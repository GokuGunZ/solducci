import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:solducci/features/time_management/utils/scenario_dates.dart';
import 'package:solducci/features/time_management/widgets/scenario_responders_sheets.dart';
import 'package:solducci/models/time_scenario.dart';

/// Shared header card for Trip, Event, and Outing detail screens.
class ScenarioHeaderCard extends StatelessWidget {
  final TimeScenario scenario;
  final Color accentColor;
  final String typeLabel;
  final IconData icon;
  final VoidCallback? onEditTap;

  const ScenarioHeaderCard({
    super.key,
    required this.scenario,
    required this.accentColor,
    required this.typeLabel,
    required this.icon,
    this.onEditTap,
  });

  @override
  Widget build(BuildContext context) {
    final dateFmt = DateFormat('dd MMM yyyy · HH:mm', 'it_IT');
    final startStr = scenario.isDateTentative
        ? describeScenarioDate(scenario)
        : dateFmt.format(scenario.startDate.toLocal());
    final endStr = !scenario.isDateTentative && scenario.endDate != null
        ? dateFmt.format(scenario.endDate!.toLocal())
        : null;

    final daysLeft = scenario.startDate.difference(DateTime.now()).inDays;
    final showCountdown =
        scenario.hasCountdown && !scenario.isDateTentative && daysLeft >= 0;

    return InkWell(
      onTap: onEditTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: const Color(0xFF141417),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: accentColor.withOpacity(0.35), width: 1.2),
        ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: accentColor.withOpacity(0.18),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, color: accentColor, size: 14),
                    const SizedBox(width: 6),
                    Text(
                      typeLabel.toUpperCase(),
                      style: TextStyle(
                        color: accentColor,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.6,
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              if (showCountdown)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: Colors.white10,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    daysLeft == 0 ? 'Oggi' : 'Tra $daysLeft gg',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            scenario.title,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 24,
              fontWeight: FontWeight.bold,
              letterSpacing: -0.3,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              const Icon(Icons.schedule_rounded, size: 16, color: Colors.white54),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  endStr != null ? '$startStr  →  $endStr' : startStr,
                  style: const TextStyle(color: Colors.white70, fontSize: 14),
                ),
              ),
            ],
          ),
          if (scenario.location != null && scenario.location!.trim().isNotEmpty) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                const Icon(Icons.place_rounded, size: 16, color: Colors.white54),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    scenario.location!,
                    style: const TextStyle(color: Colors.white70, fontSize: 14),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
      ),
    );
  }
}

/// Interactive RSVP selector and participant summary card.
class ScenarioRsvpSection extends StatelessWidget {
  final String? currentStatus;
  final int attendingCount;
  final int maybeCount;
  final int declinedCount;
  final bool isBusy;
  final ValueChanged<String> onSelectStatus;

  /// When provided, tapping a counter opens the responders sheet.
  final List<TimeScenarioParticipant>? participants;

  const ScenarioRsvpSection({
    super.key,
    required this.currentStatus,
    required this.attendingCount,
    required this.maybeCount,
    required this.declinedCount,
    required this.isBusy,
    required this.onSelectStatus,
    this.participants,
  });

  VoidCallback? _openResponders(BuildContext context, String status) {
    final list = participants;
    if (list == null) return null;
    return () => showRsvpRespondersSheet(
          context,
          participants: list,
          initialStatus: status,
        );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFF141417),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.how_to_reg_rounded, color: Color(0xFF10B981), size: 20),
              SizedBox(width: 8),
              Text(
                'Partecipazione (RSVP)',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              _RsvpButton(
                label: 'Partecipo',
                statusKey: 'attending',
                icon: Icons.check_circle_outline_rounded,
                color: const Color(0xFF10B981),
                isSelected: currentStatus == 'attending',
                disabled: isBusy,
                onTap: () {
                  HapticFeedback.lightImpact();
                  onSelectStatus('attending');
                },
              ),
              const SizedBox(width: 8),
              _RsvpButton(
                label: 'Forse',
                statusKey: 'maybe',
                icon: Icons.help_outline_rounded,
                color: const Color(0xFFF59E0B),
                isSelected: currentStatus == 'maybe',
                disabled: isBusy,
                onTap: () {
                  HapticFeedback.lightImpact();
                  onSelectStatus('maybe');
                },
              ),
              const SizedBox(width: 8),
              _RsvpButton(
                label: 'Non vengo',
                statusKey: 'declined',
                icon: Icons.cancel_outlined,
                color: const Color(0xFFF43F5E),
                isSelected: currentStatus == 'declined',
                disabled: isBusy,
                onTap: () {
                  HapticFeedback.lightImpact();
                  onSelectStatus('declined');
                },
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _CountPill(
                key: const Key('rsvp_count_attending'),
                label: 'Confermati: $attendingCount',
                color: const Color(0xFF10B981),
                onTap: _openResponders(context, 'attending'),
              ),
              _CountPill(
                key: const Key('rsvp_count_maybe'),
                label: 'Forse: $maybeCount',
                color: const Color(0xFFF59E0B),
                onTap: _openResponders(context, 'maybe'),
              ),
              _CountPill(
                key: const Key('rsvp_count_declined'),
                label: 'Assenti: $declinedCount',
                color: const Color(0xFFF43F5E),
                onTap: _openResponders(context, 'declined'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _RsvpButton extends StatelessWidget {
  final String label;
  final String statusKey;
  final IconData icon;
  final Color color;
  final bool isSelected;
  final bool disabled;
  final VoidCallback onTap;

  const _RsvpButton({
    required this.label,
    required this.statusKey,
    required this.icon,
    required this.color,
    required this.isSelected,
    required this.disabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        key: Key('rsvp_btn_$statusKey'),
        onTap: disabled ? null : onTap,
        borderRadius: BorderRadius.circular(12),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
          decoration: BoxDecoration(
            color: isSelected ? color.withOpacity(0.22) : const Color(0xFF1E1E22),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isSelected ? color : Colors.white12,
              width: isSelected ? 1.5 : 1,
            ),
          ),
          child: Column(
            children: [
              Icon(icon, size: 18, color: isSelected ? color : Colors.white54),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: isSelected ? Colors.white : Colors.white70,
                  fontSize: 12,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CountPill extends StatelessWidget {
  final String label;
  final Color color;
  final VoidCallback? onTap;

  const _CountPill({
    super.key,
    required this.label,
    required this.color,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: color.withOpacity(0.12),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w600),
            ),
            if (onTap != null) ...[
              const SizedBox(width: 2),
              Icon(Icons.chevron_right_rounded, size: 14, color: color),
            ],
          ],
        ),
      ),
    );
  }
}

/// Graceful fallback when a scenario is deleted or unauthorized.
class ScenarioNotFoundBody extends StatelessWidget {
  const ScenarioNotFoundBody({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.event_busy_rounded, size: 48, color: Colors.white38),
            const SizedBox(height: 16),
            const Text(
              'Evento non trovato',
              style: TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Potrebbe essere stato eliminato o non appartenere al contesto attivo.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white54, fontSize: 14),
            ),
            const SizedBox(height: 20),
            OutlinedButton(
              onPressed: () => Navigator.of(context).maybePop(),
              child: const Text('Torna indietro'),
            ),
          ],
        ),
      ),
    );
  }
}

Future<bool> confirmDeleteScenarioDialog(BuildContext context, String title) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (dialogCtx) => AlertDialog(
      backgroundColor: const Color(0xFF1E1E1E),
      title: const Text('Elimina scenario?', style: TextStyle(color: Colors.white)),
      content: Text(
        'Vuoi eliminare "$title"? Verranno rimossi anche RSVP e sondaggi collegati.',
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
  return result == true;
}
