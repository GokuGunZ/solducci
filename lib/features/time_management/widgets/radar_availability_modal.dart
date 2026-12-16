import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:solducci/features/time_management/models/radar_availability.dart';
import 'package:solducci/features/time_management/widgets/radar_mosaic_tile.dart';
import 'package:solducci/service/time_management_service.dart';

/// Opens the interactive Radar availability modal showing:
/// - Proposed activities with live vote counts (multi-selectable by current user)
/// - Proposed time slots with vote counts + ability to propose a new time slot
/// - Sticky bottom bar with "Conferma" action button
Future<void> showRadarAvailabilityModal(
  BuildContext context, {
  required RadarAvailabilityData data,
  TimeManagementService? service,
  VoidCallback? onDeleted,
}) {
  final effectiveService = service ?? TimeManagementService();

  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: const Color(0xFF141417),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (sheetCtx) => _RadarModalContent(
      data: data,
      service: effectiveService,
      onDeleted: onDeleted,
    ),
  );
}

class _RadarModalContent extends StatefulWidget {
  final RadarAvailabilityData data;
  final TimeManagementService service;
  final VoidCallback? onDeleted;

  const _RadarModalContent({
    required this.data,
    required this.service,
    this.onDeleted,
  });

  @override
  State<_RadarModalContent> createState() => _RadarModalContentState();
}

class _RadarModalContentState extends State<_RadarModalContent> {
  late Set<String> _selectedActivities;
  String? _selectedSlotId;
  final _newSlotController = TextEditingController();
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    final uid = widget.service.currentUserId;
    _selectedActivities = widget.data.activities
        .where((act) => widget.data.hasUserVotedActivity(act, uid))
        .toSet();
    _selectedSlotId = widget.data.selectedSlotIdForUser(uid) ??
        (widget.data.proposedSlots.isNotEmpty
            ? widget.data.proposedSlots.first.id
            : null);
  }

  @override
  void dispose() {
    _newSlotController.dispose();
    super.dispose();
  }

  Future<void> _pickProposedTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.now(),
    );
    if (picked == null || !mounted) return;
    final formatted =
        '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
    setState(() {
      _newSlotController.text = formatted;
      _selectedSlotId = null;
    });
  }

  Future<void> _confirm() async {
    setState(() => _isSaving = true);
    try {
      await widget.service.submitRadarResponse(
        scenario: widget.data.scenario,
        selectedActivities: _selectedActivities,
        selectedSlotId: _newSlotController.text.trim().isEmpty
            ? _selectedSlotId
            : null,
        newProposedSlotLabel: _newSlotController.text.trim().isEmpty
            ? null
            : _newSlotController.text.trim(),
      );
      if (mounted) {
        HapticFeedback.mediumImpact();
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSaving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Errore salvataggio voto: $e')),
        );
      }
    }
  }

  Future<void> _deleteAvailability() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dCtx) => AlertDialog(
        backgroundColor: const Color(0xFF1E1E1E),
        title: const Text('Rimuovi disponibilità?', style: TextStyle(color: Colors.white)),
        content: const Text(
          'Vuoi rimuovere questo segnale dal Radar?',
          style: TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dCtx, false),
            child: const Text('Annulla', style: TextStyle(color: Colors.white54)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dCtx, true),
            child: const Text('Rimuovi', style: TextStyle(color: Colors.redAccent)),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    await widget.service.deleteTimeScenario(widget.data.scenario.id);
    if (mounted) {
      Navigator.pop(context);
      widget.onDeleted?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final maxHeight = MediaQuery.of(context).size.height * 0.82;
    final viewInsetsBottom = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.only(bottom: viewInsetsBottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Drag pill
            const SizedBox(height: 10),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.white24,
                borderRadius: BorderRadius.circular(2),
              ),
            ),

            // Scrollable body
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Header
                    Row(
                      children: [
                        SizedBox(
                          width: 56,
                          height: 56,
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              RadarActivityMosaic(
                                activities: widget.data.activities,
                                size: 54,
                              ),
                              Positioned(
                                right: -2,
                                bottom: -2,
                                child: RadarCreatorAvatarBadge(
                                  name: widget.data.creatorName,
                                  avatarUrl: widget.data.creatorAvatarUrl,
                                  size: 22,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                widget.data.creatorName,
                                style: const TextStyle(
                                  color: Color(0xFFFBBF24),
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Disponibile · ${widget.data.timeframeLabel}',
                                style: const TextStyle(
                                  color: Color(0xFFA78BFA),
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Rimuovi disponibilità',
                          icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
                          onPressed: _isSaving ? null : _deleteAvailability,
                        ),
                      ],
                    ),
                    const SizedBox(height: 22),

                    // Section 1: Activities with votes
                    const Text(
                      'Possibilità proposte',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 10),
                    ...widget.data.activities.map((activityLabel) {
                      final opt = RadarActivityOption.resolve(activityLabel);
                      final isChecked = _selectedActivities.contains(activityLabel);
                      final baseVotes = widget.data.voteCountForActivity(activityLabel);
                      final wasVoted = widget.data.hasUserVotedActivity(
                        activityLabel,
                        widget.service.currentUserId,
                      );
                      final previewVotes = baseVotes +
                          (isChecked && !wasVoted ? 1 : 0) -
                          (!isChecked && wasVoted ? 1 : 0);

                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: InkWell(
                          key: Key('radar_modal_act_$activityLabel'),
                          borderRadius: BorderRadius.circular(14),
                          onTap: _isSaving
                              ? null
                              : () {
                                  HapticFeedback.selectionClick();
                                  setState(() {
                                    if (isChecked) {
                                      _selectedActivities.remove(activityLabel);
                                    } else {
                                      _selectedActivities.add(activityLabel);
                                    }
                                  });
                                },
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                            decoration: BoxDecoration(
                              color: isChecked
                                  ? opt.color.withOpacity(0.18)
                                  : const Color(0xFF1E1E22),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: isChecked ? opt.color : Colors.white10,
                                width: isChecked ? 1.5 : 1,
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(opt.icon, color: opt.color, size: 22),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    opt.label,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w600,
                                      fontSize: 14,
                                    ),
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.white10,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Text(
                                    previewVotes == 1
                                        ? '1 voto'
                                        : '$previewVotes voti',
                                    style: const TextStyle(
                                      color: Colors.white70,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Icon(
                                  isChecked
                                      ? Icons.check_circle_rounded
                                      : Icons.radio_button_unchecked,
                                  color: isChecked ? opt.color : Colors.white38,
                                  size: 20,
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    }),

                    const SizedBox(height: 18),

                    // Section 2: Proposed time slots + propose new slot
                    const Text(
                      'Orari proposti',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 10),
                    ...widget.data.proposedSlots.map((slot) {
                      final isSelected = _selectedSlotId == slot.id &&
                          _newSlotController.text.trim().isEmpty;
                      final count = slot.voterIds.length;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: InkWell(
                          key: Key('radar_modal_slot_${slot.id}'),
                          borderRadius: BorderRadius.circular(14),
                          onTap: _isSaving
                              ? null
                              : () {
                                  HapticFeedback.selectionClick();
                                  setState(() {
                                    _selectedSlotId = slot.id;
                                    _newSlotController.clear();
                                  });
                                },
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? const Color(0xFF8B5CF6).withOpacity(0.18)
                                  : const Color(0xFF1E1E22),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: isSelected
                                    ? const Color(0xFF8B5CF6)
                                    : Colors.white10,
                                width: isSelected ? 1.5 : 1,
                              ),
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.schedule_rounded,
                                  color: Color(0xFFA78BFA),
                                  size: 20,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    slot.label,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w600,
                                      fontSize: 14,
                                    ),
                                  ),
                                ),
                                Text(
                                  count == 1 ? '1 voto' : '$count voti',
                                  style: const TextStyle(
                                    color: Colors.white60,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Icon(
                                  isSelected
                                      ? Icons.radio_button_checked
                                      : Icons.radio_button_unchecked,
                                  color: isSelected
                                      ? const Color(0xFF8B5CF6)
                                      : Colors.white38,
                                  size: 20,
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    }),

                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            key: const Key('radar_modal_new_slot_field'),
                            controller: _newSlotController,
                            style: const TextStyle(color: Colors.white, fontSize: 14),
                            decoration: const InputDecoration(
                              hintText: 'Proponi un altro orario (es. 19:30)',
                              hintStyle: TextStyle(color: Colors.white30, fontSize: 13),
                              filled: true,
                              fillColor: Color(0xFF1E1E22),
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 12,
                              ),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.all(Radius.circular(12)),
                                borderSide: BorderSide.none,
                              ),
                            ),
                            onChanged: (_) => setState(() {}),
                          ),
                        ),
                        const SizedBox(width: 8),
                        InkWell(
                          onTap: _isSaving ? null : _pickProposedTime,
                          borderRadius: BorderRadius.circular(12),
                          child: Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: const Color(0xFF1E1E22),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: Colors.white12),
                            ),
                            child: const Icon(
                              Icons.access_time_rounded,
                              color: Color(0xFFA78BFA),
                              size: 20,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),

            // Fixed Bottom Bar with Confirm CTA
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
              decoration: const BoxDecoration(
                color: Color(0xFF0E0E11),
                border: Border(top: BorderSide(color: Colors.white10)),
              ),
              child: SafeArea(
                top: false,
                child: ElevatedButton(
                  key: const Key('radar_modal_confirm_btn'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF8B5CF6),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 15),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: _isSaving ? null : _confirm,
                  child: _isSaving
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            color: Colors.white,
                            strokeWidth: 2,
                          ),
                        )
                      : const Text(
                          'Conferma',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
