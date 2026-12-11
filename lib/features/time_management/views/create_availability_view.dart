import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:solducci/features/time_management/models/radar_availability.dart';
import 'package:solducci/features/time_management/utils/context_target_helper.dart';
import 'package:solducci/models/time_scenario.dart';
import 'package:solducci/service/time_management_service.dart';
import 'package:solducci/widgets/solducci_app_bar.dart';
import 'package:uuid/uuid.dart';

class CreateAvailabilityView extends StatefulWidget {
  const CreateAvailabilityView({super.key});

  @override
  State<CreateAvailabilityView> createState() => _CreateAvailabilityViewState();
}

class _CreateAvailabilityViewState extends State<CreateAvailabilityView> {
  final Set<String> _selectedActivities = {'Caffè'};
  String _selectedTimeframe = 'Ora';
  TimeOfDay? _customTime;
  bool _isLoading = false;

  static const List<String> _timeframes = [
    'Ora',
    'Tra 1 ora',
    'Stasera',
    'Domani',
  ];

  void _toggleActivity(String label) {
    HapticFeedback.selectionClick();
    setState(() {
      if (_selectedActivities.contains(label)) {
        if (_selectedActivities.length > 1) {
          _selectedActivities.remove(label);
        }
      } else {
        _selectedActivities.add(label);
      }
    });
  }

  Future<void> _pickCustomTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _customTime ?? TimeOfDay.now(),
    );
    if (picked == null || !mounted) return;
    final formatted =
        '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
    setState(() {
      _customTime = picked;
      _selectedTimeframe = formatted;
    });
  }

  Future<void> _submit() async {
    if (_selectedActivities.isEmpty) return;

    final target = await resolveScenarioCreationTarget(
      context,
      title: 'Nuova Disponibilità',
      subtitle: 'Scegli in quale contesto condividere il radar',
    );
    if (target == null || !mounted) return;

    setState(() => _isLoading = true);

    final service = TimeManagementService();
    final profile = await service.getCurrentUserProfileSummary();
    final userId = profile?.userId;

    DateTime targetDate = DateTime.now();
    if (_customTime != null) {
      targetDate = DateTime(
        targetDate.year,
        targetDate.month,
        targetDate.day,
        _customTime!.hour,
        _customTime!.minute,
      );
    } else if (_selectedTimeframe == 'Tra 1 ora') {
      targetDate = targetDate.add(const Duration(hours: 1));
    } else if (_selectedTimeframe == 'Stasera') {
      targetDate = DateTime(targetDate.year, targetDate.month, targetDate.day, 21, 0);
    } else if (_selectedTimeframe == 'Domani') {
      targetDate = targetDate.add(const Duration(days: 1));
    }

    final orderedActivities = RadarActivityOption.catalog
        .map((a) => a.label)
        .where(_selectedActivities.contains)
        .toList();

    final initialVotes = <String, List<String>>{
      for (final act in orderedActivities) act: userId != null ? [userId] : <String>[],
    };

    final scenario = TimeScenario(
      id: const Uuid().v4(),
      documentId: const Uuid().v4(),
      scenarioType: 'availability',
      startDate: targetDate,
      metadata: {
        'title': orderedActivities.join(' · '),
        'activities': orderedActivities,
        'timeframe_label': _selectedTimeframe,
        if (userId != null) 'user_id': userId,
        'userName': profile?.nickname ?? 'Tu',
        if (profile?.avatarUrl != null) 'userAvatarUrl': profile!.avatarUrl,
        'activity_votes': initialVotes,
        'proposed_slots': [
          {
            'id': 'initial',
            'label': _selectedTimeframe,
            if (userId != null) 'proposed_by': userId,
            'votes': userId != null ? [userId] : <String>[],
          },
        ],
      },
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );

    try {
      await service.createTimeScenario(
        scenario,
        targetUserId: target.userId,
        targetGroupId: target.groupId,
      );
      if (mounted) context.pop();
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Errore creazione disponibilità: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isCustomSelected = _customTime != null && !_timeframes.contains(_selectedTimeframe);

    return Scaffold(
      backgroundColor: const Color(0xFF09090B),
      appBar: SolducciAppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: const Text(
          'Disponibilità',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      body: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'A cosa sei aperto?',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFF8B5CF6).withOpacity(0.18),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '${_selectedActivities.length} sel.',
                    style: const TextStyle(
                      color: Color(0xFFA78BFA),
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            const Text(
              'Puoi selezionare più attività: verranno mostrate a mosaico nel Radar.',
              style: TextStyle(color: Colors.white54, fontSize: 13),
            ),
            const SizedBox(height: 20),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
                childAspectRatio: 1,
              ),
              itemCount: RadarActivityOption.catalog.length,
              itemBuilder: (context, index) {
                final activity = RadarActivityOption.catalog[index];
                final isSelected = _selectedActivities.contains(activity.label);

                return GestureDetector(
                  key: Key('radar_act_${activity.label}'),
                  onTap: () => _toggleActivity(activity.label),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? activity.color.withOpacity(0.24)
                          : const Color(0xFF141417),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: isSelected ? activity.color : Colors.white12,
                        width: isSelected ? 2 : 1,
                      ),
                    ),
                    child: Stack(
                      children: [
                        Center(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                activity.icon,
                                size: 30,
                                color: isSelected ? activity.color : Colors.white54,
                              ),
                              const SizedBox(height: 8),
                              Text(
                                activity.label,
                                style: TextStyle(
                                  color: isSelected ? Colors.white : Colors.white70,
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (isSelected)
                          Positioned(
                            top: 6,
                            right: 6,
                            child: Icon(
                              Icons.check_circle,
                              size: 16,
                              color: activity.color,
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 32),
            const Text(
              'Quando?',
              style: TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                ..._timeframes.map((t) {
                  final isSelected = _selectedTimeframe == t;
                  return ChoiceChip(
                    label: Text(
                      t,
                      style: TextStyle(
                        color: isSelected ? Colors.white : Colors.white70,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    selected: isSelected,
                    selectedColor: const Color(0xFF8B5CF6),
                    backgroundColor: const Color(0xFF141417),
                    onSelected: (bool selected) {
                      if (selected) {
                        setState(() {
                          _selectedTimeframe = t;
                          _customTime = null;
                        });
                      }
                    },
                  );
                }),
                ActionChip(
                  avatar: Icon(
                    Icons.schedule_rounded,
                    size: 16,
                    color: isCustomSelected ? Colors.white : const Color(0xFFA78BFA),
                  ),
                  label: Text(
                    isCustomSelected ? _selectedTimeframe : 'Orario preciso',
                    style: TextStyle(
                      color: isCustomSelected ? Colors.white : Colors.white70,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  backgroundColor: isCustomSelected
                      ? const Color(0xFF8B5CF6)
                      : const Color(0xFF141417),
                  onPressed: _pickCustomTime,
                ),
              ],
            ),
            const Spacer(),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF8B5CF6),
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: _isLoading ? null : _submit,
                child: _isLoading
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          color: Colors.white,
                          strokeWidth: 2,
                        ),
                      )
                    : const Text(
                        'Lancia Segnale',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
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
