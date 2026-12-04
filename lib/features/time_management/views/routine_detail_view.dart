import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:solducci/models/routine.dart';
import 'package:solducci/service/time_management_service.dart';
import 'package:solducci/widgets/solducci_app_bar.dart';
import 'package:uuid/uuid.dart';

class RoutineDetailView extends StatefulWidget {
  final String routineId;
  final TimeManagementService? service;

  const RoutineDetailView({
    super.key,
    required this.routineId,
    this.service,
  });

  @override
  State<RoutineDetailView> createState() => _RoutineDetailViewState();
}

class _RoutineDetailViewState extends State<RoutineDetailView> {
  late final TimeManagementService _service;
  final _nameController = TextEditingController();
  final _descriptionController = TextEditingController();

  bool _isLoading = true;
  bool _isSaving = false;
  bool _notFound = false;
  bool _isActive = true;
  TimeOfDay _targetTime = const TimeOfDay(hour: 8, minute: 0);
  final Set<int> _selectedDays = {};
  final List<Map<String, dynamic>> _alarms = [];

  @override
  void initState() {
    super.initState();
    _service = widget.service ?? TimeManagementService();
    _loadRoutine();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  Future<void> _loadRoutine() async {
    try {
      final template = await _service.getRoutineById(widget.routineId);
      if (!mounted) return;
      if (template == null) {
        setState(() {
          _notFound = true;
          _isLoading = false;
        });
        return;
      }

      final schedules = await _service.getSchedulesForTemplate(template.id);
      final alarms = await _service.getAlarmsForTemplate(template.id);
      if (!mounted) return;

      _nameController.text = template.name;
      _descriptionController.text = template.description ?? '';
      _isActive = template.isActive;
      _selectedDays
        ..clear()
        ..addAll(schedules.map((s) => s.dayOfWeek));
      if (schedules.isNotEmpty) {
        _targetTime = schedules.first.targetTime;
      }
      _alarms
        ..clear()
        ..addAll(
          alarms.map(
            (a) => {
              'offset': a.offsetMinutes,
              'label': a.label,
              'type': a.alarmType,
            },
          ),
        );

      setState(() => _isLoading = false);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Errore caricamento routine: $e')),
      );
    }
  }

  void _addAlarm(int offset, String label, String type) {
    setState(() {
      _alarms.add({'offset': offset, 'label': label, 'type': type});
      _alarms.sort((a, b) => (a['offset'] as int).compareTo(b['offset'] as int));
    });
  }

  void _showAddAlarmSheet() {
    int localOffset = -30;
    String localLabel = '';
    String localType = 'push';

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF141417),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(ctx).viewInsets.bottom + 24,
                left: 24,
                right: 24,
                top: 24,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Nuovo Allarme Relativo',
                    style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      const Text('Offset (minuti): ', style: TextStyle(color: Colors.white70)),
                      Text(
                        localOffset > 0 ? '+$localOffset' : '$localOffset',
                        style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                  Slider(
                    value: localOffset.toDouble(),
                    min: -120,
                    max: 60,
                    divisions: 36,
                    activeColor: const Color(0xFF8B5CF6),
                    onChanged: (val) => setSheetState(() => localOffset = val.toInt()),
                  ),
                  TextField(
                    style: const TextStyle(color: Colors.white),
                    decoration: const InputDecoration(
                      labelText: 'Etichetta (es. Prepara borsa)',
                      labelStyle: TextStyle(color: Colors.white54),
                    ),
                    onChanged: (val) => localLabel = val,
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Expanded(
                        child: ChoiceChip(
                          label: const Text('Notifica'),
                          selected: localType == 'push',
                          selectedColor: const Color(0xFF8B5CF6),
                          onSelected: (val) {
                            if (val) setSheetState(() => localType = 'push');
                          },
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: ChoiceChip(
                          label: const Text('Sveglia'),
                          selected: localType == 'native_aggressive',
                          selectedColor: const Color(0xFFEF4444),
                          onSelected: (val) {
                            if (val) setSheetState(() => localType = 'native_aggressive');
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF8B5CF6)),
                      onPressed: () {
                        final label = localLabel.trim().isEmpty ? 'Allarme' : localLabel.trim();
                        _addAlarm(localOffset, label, localType);
                        Navigator.pop(ctx);
                      },
                      child: const Text('Aggiungi', style: TextStyle(color: Colors.white)),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _save() async {
    final name = _nameController.text.trim();
    if (name.isEmpty || _selectedDays.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Inserisci un nome e seleziona almeno un giorno.')),
      );
      return;
    }

    setState(() => _isSaving = true);
    final now = DateTime.now();
    final schedules = (_selectedDays.toList()..sort())
        .map(
          (day) => RoutineSchedule(
            id: const Uuid().v4(),
            routineTemplateId: widget.routineId,
            targetTime: _targetTime,
            dayOfWeek: day,
            createdAt: now,
            updatedAt: now,
          ),
        )
        .toList();

    final alarms = _alarms
        .map(
          (a) => RoutineAlarm(
            id: const Uuid().v4(),
            routineTemplateId: widget.routineId,
            offsetMinutes: a['offset'] as int,
            label: a['label'] as String,
            alarmType: a['type'] as String,
            createdAt: now,
            updatedAt: now,
          ),
        )
        .toList();

    try {
      await _service.updateRoutineTemplate(
        templateId: widget.routineId,
        name: name,
        description: _descriptionController.text.trim().isEmpty
            ? null
            : _descriptionController.text.trim(),
        isActive: _isActive,
        schedules: schedules,
        alarms: alarms,
      );
      if (mounted) {
        if (context.canPop()) {
          context.pop();
        } else {
          Navigator.of(context).maybePop();
        }
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Errore salvataggio: $e')),
      );
    }
  }

  Future<void> _delete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: const Color(0xFF1E1E1E),
        title: const Text('Elimina routine?', style: TextStyle(color: Colors.white)),
        content: Text(
          'Vuoi eliminare "${_nameController.text.trim()}" e tutta la cronologia?',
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
    if (confirmed != true || !mounted) return;

    setState(() => _isSaving = true);
    await _service.deleteRoutine(widget.routineId);
    if (mounted) Navigator.of(context).maybePop();
  }

  String _formatTime(TimeOfDay time, int offset) {
    int totalMinutes = time.hour * 60 + time.minute + offset;
    if (totalMinutes < 0) totalMinutes += 24 * 60;
    final h = (totalMinutes ~/ 60) % 24;
    final m = totalMinutes % 60;
    return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF09090B),
      appBar: SolducciAppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: const Text(
          'Modifica Routine',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        iconTheme: const IconThemeData(color: Colors.white),
        actions: [
          if (!_isLoading && !_notFound)
            IconButton(
              icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
              onPressed: _isSaving ? null : _delete,
            ),
        ],
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator(color: Color(0xFF8B5CF6)));
    }
    if (_notFound) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.alarm_off_rounded, size: 48, color: Colors.white38),
              const SizedBox(height: 16),
              const Text(
                'Routine non trovata',
                style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 16),
              OutlinedButton(
                onPressed: () => Navigator.of(context).maybePop(),
                child: const Text('Torna indietro'),
              ),
            ],
          ),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        TextField(
          key: const Key('routine_name_field'),
          controller: _nameController,
          style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.bold),
          decoration: const InputDecoration(
            hintText: 'Nome Routine',
            hintStyle: TextStyle(color: Colors.white30, fontSize: 24),
            border: InputBorder.none,
          ),
        ),
        TextField(
          controller: _descriptionController,
          style: const TextStyle(color: Colors.white70, fontSize: 14),
          decoration: const InputDecoration(
            hintText: 'Descrizione o nota (opzionale)',
            hintStyle: TextStyle(color: Colors.white30, fontSize: 14),
            border: InputBorder.none,
          ),
        ),
        const SizedBox(height: 12),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Routine Attiva', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
          value: _isActive,
          activeColor: const Color(0xFF10B981),
          onChanged: (val) => setState(() => _isActive = val),
        ),
        const SizedBox(height: 16),
        InkWell(
          onTap: () async {
            final t = await showTimePicker(context: context, initialTime: _targetTime);
            if (t != null) setState(() => _targetTime = t);
          },
          child: Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: const Color(0xFF141417),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFF8B5CF6).withOpacity(0.5)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('Ora X (Target)', style: TextStyle(color: Colors.white70, fontSize: 16)),
                Text(
                  '${_targetTime.hour.toString().padLeft(2, '0')}:${_targetTime.minute.toString().padLeft(2, '0')}',
                  style: const TextStyle(color: Color(0xFF8B5CF6), fontSize: 24, fontWeight: FontWeight.w900),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 24),
        const Text('Giorni', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            _buildDayBubble('L', 1),
            _buildDayBubble('M', 2),
            _buildDayBubble('M', 3),
            _buildDayBubble('G', 4),
            _buildDayBubble('V', 5),
            _buildDayBubble('S', 6),
            _buildDayBubble('D', 7),
          ],
        ),
        const SizedBox(height: 24),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text('Timeline Allarmi', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
            IconButton(
              icon: const Icon(Icons.add_circle, color: Color(0xFF8B5CF6)),
              onPressed: _showAddAlarmSheet,
            ),
          ],
        ),
        Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFF141417),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.white10),
          ),
          child: const Row(
            children: [
              Icon(Icons.info_outline_rounded, color: Colors.white54, size: 16),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Gli allarmi vengono salvati nella programmazione; il suono/notifica locale su dispositivo arriverà nella milestone dedicata.',
                  style: TextStyle(color: Colors.white54, fontSize: 12),
                ),
              ),
            ],
          ),
        ),
        if (_alarms.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Text('Nessun allarme impostato.', style: TextStyle(color: Colors.white38)),
          )
        else
          ..._alarms.map((a) {
            final isNative = a['type'] == 'native_aggressive';
            final color = isNative ? const Color(0xFFEF4444) : const Color(0xFF3B82F6);
            final icon = isNative ? Icons.notifications_active : Icons.phone_iphone;
            final offset = a['offset'] as int;

            return Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFF141417),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: color.withOpacity(0.3)),
              ),
              child: Row(
                children: [
                  Icon(icon, color: color, size: 20),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(a['label'] as String, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                        Text(
                          offset < 0 ? '${offset}m prima' : '+${offset}m dopo',
                          style: const TextStyle(color: Colors.white54, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    _formatTime(_targetTime, offset),
                    style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, color: Colors.white30, size: 16),
                    onPressed: () => setState(() => _alarms.remove(a)),
                  ),
                ],
              ),
            );
          }),
        const SizedBox(height: 32),
        ElevatedButton(
          key: const Key('save_routine_btn'),
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF8B5CF6),
            padding: const EdgeInsets.symmetric(vertical: 16),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          onPressed: _isSaving ? null : _save,
          child: _isSaving
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                )
              : const Text(
                  'Salva Modifiche',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white),
                ),
        ),
      ],
    );
  }

  Widget _buildDayBubble(String label, int dayIndex) {
    final isSelected = _selectedDays.contains(dayIndex);
    return GestureDetector(
      key: Key('routine_day_$dayIndex'),
      onTap: () {
        setState(() {
          if (isSelected) {
            _selectedDays.remove(dayIndex);
          } else {
            _selectedDays.add(dayIndex);
          }
        });
      },
      child: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: isSelected ? const Color(0xFF8B5CF6) : const Color(0xFF1E1E22),
        ),
        child: Center(
          child: Text(
            label,
            style: TextStyle(
              color: isSelected ? Colors.white : Colors.white54,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      ),
    );
  }
}
