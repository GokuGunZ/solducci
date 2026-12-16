import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:solducci/features/time_management/widgets/routine_editor_sections.dart';
import 'package:solducci/features/time_management/widgets/routine_steps_section.dart';
import 'package:solducci/models/routine.dart';
import 'package:solducci/service/context_manager.dart';
import 'package:solducci/service/time_management_service.dart';
import 'package:solducci/widgets/common/view_group_picker_sheet.dart';
import 'package:solducci/widgets/solducci_app_bar.dart';
import 'package:uuid/uuid.dart';

/// Shows and edits a routine; with [routineId] null it creates a new one.
class RoutineDetailView extends StatefulWidget {
  final String? routineId;
  final TimeManagementService? service;

  const RoutineDetailView({
    super.key,
    this.routineId,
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
  RoutineTemplate? _routine;
  int? _durationMinutes;
  List<RoutineSlot> _slots = [];
  List<RoutineAlarmDraft> _alarms = [];

  /// Steps typed before the routine exists.
  final List<String> _newSteps = [];

  /// Days currently paused, carried over when the schedule is saved.
  final Map<int, DateTime> _pausedDays = {};

  bool get _isNew => widget.routineId == null;

  @override
  void initState() {
    super.initState();
    _service = widget.service ?? TimeManagementService();
    if (_isNew) {
      _isLoading = false;
      _slots = [
        for (int day = 1; day <= 5; day++)
          (day: day, time: const TimeOfDay(hour: 8, minute: 0)),
      ];
    } else {
      _loadRoutine();
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  Future<void> _loadRoutine() async {
    try {
      final template = await _service.getRoutineById(widget.routineId!);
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
      _routine = template;
      _durationMinutes = template.durationMinutes;
      _slots = [for (final s in schedules) (day: s.dayOfWeek, time: s.targetTime)];
      for (final s in schedules) {
        if (s.isPausedForToday != null) _pausedDays[s.dayOfWeek] = s.isPausedForToday!;
      }
      _alarms = [
        for (final a in alarms)
          (
            trigger: a.trigger,
            offset: a.offsetMinutes,
            label: a.label,
            type: a.alarmType,
          ),
      ];

      setState(() => _isLoading = false);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Errore caricamento routine: $e')),
      );
    }
  }

  Future<void> _save() async {
    final name = _nameController.text.trim();
    if (name.isEmpty || _slots.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Inserisci un nome e almeno un giorno con un orario.')),
      );
      return;
    }

    setState(() => _isSaving = true);
    final now = DateTime.now();
    final templateId = widget.routineId ?? const Uuid().v4();
    final schedules = [
      for (final slot in _slots)
        RoutineSchedule(
          id: const Uuid().v4(),
          routineTemplateId: templateId,
          targetTime: slot.time,
          dayOfWeek: slot.day,
          isPausedForToday: _pausedDays[slot.day],
          createdAt: now,
          updatedAt: now,
        ),
    ];
    final alarms = [
      for (final a in _alarms)
        RoutineAlarm(
          id: const Uuid().v4(),
          routineTemplateId: templateId,
          offsetMinutes: a.offset,
          label: a.label,
          alarmType: a.type,
          trigger: a.trigger,
          createdAt: now,
          updatedAt: now,
        ),
    ];
    final description = _descriptionController.text.trim().isEmpty
        ? null
        : _descriptionController.text.trim();

    try {
      if (_isNew) {
        final created = await _create(
          RoutineTemplate(
            id: templateId,
            userId: '',
            name: name,
            description: description,
            isActive: _isActive,
            durationMinutes: _durationMinutes,
            createdAt: now,
            updatedAt: now,
          ),
          schedules,
          alarms,
        );
        if (!created) return;
      } else {
        await _service.updateRoutineTemplate(
          templateId: templateId,
          name: name,
          description: description,
          isActive: _isActive,
          durationMinutes: _durationMinutes,
          schedules: schedules,
          alarms: alarms,
        );
      }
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

  /// Asks for the context when several are open. False = the user backed out.
  Future<bool> _create(
    RoutineTemplate draft,
    List<RoutineSchedule> schedules,
    List<RoutineAlarm> alarms,
  ) async {
    final userId = _service.currentUserId;
    if (userId == null) throw StateError('accedi di nuovo');
    final currentContext = ContextManager().currentContext;
    String? groupId = currentContext.groupId;
    if (currentContext.isView) {
      final choice = await ViewGroupPickerSheet.show(
        context,
        title: 'Nuova Routine',
        subtitle: 'Scegli in quale contesto creare questa routine',
      );
      if (choice == null) {
        if (mounted) setState(() => _isSaving = false);
        return false;
      }
      groupId = choice.isPersonal ? null : choice.groupId;
    }
    final linked = await _service.createRoutineTemplate(
      draft.copyWith(userId: userId, groupId: groupId),
      schedules,
      alarms,
      steps: _newSteps,
    );
    if (!linked && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Routine salvata, ma i passi no: riaggiungili dalla routine.'),
        ),
      );
    }
    return true;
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
    await _service.deleteRoutine(widget.routineId!);
    if (mounted) Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF09090B),
      appBar: SolducciAppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: Text(
          _isNew ? 'Nuova Routine' : 'Modifica Routine',
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        iconTheme: const IconThemeData(color: Colors.white),
        actions: [
          if (!_isNew && !_isLoading && !_notFound)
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
        RoutineScheduleEditor(
          slots: _slots,
          onChanged: (slots) => setState(() => _slots = slots),
        ),
        const SizedBox(height: 24),
        if (_routine != null)
          RoutineStepsSection(routine: _routine!, service: _service)
        else
          ..._buildNewSteps(),
        const SizedBox(height: 24),
        RoutineAlarmsEditor(
          alarms: _alarms,
          onAlarmsChanged: (alarms) => setState(() => _alarms = alarms),
          durationMinutes: _durationMinutes,
          onDurationChanged: (d) => setState(() => _durationMinutes = d),
          slots: _slots,
        ),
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
              : Text(
                  _isNew ? 'Crea Routine' : 'Salva Modifiche',
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white),
                ),
        ),
      ],
    );
  }

  List<Widget> _buildNewSteps() {
    return [
      const Text(
        'Passi della routine',
        style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
      ),
      for (final (i, step) in _newSteps.indexed)
        ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.radio_button_unchecked, color: Colors.white38, size: 20),
          title: Text(step, style: const TextStyle(color: Colors.white)),
          trailing: IconButton(
            tooltip: 'Rimuovi passo',
            icon: const Icon(Icons.close, size: 18, color: Colors.white38),
            onPressed: () => setState(() => _newSteps.removeAt(i)),
          ),
        ),
      AddStepField(onAdd: (step) => setState(() => _newSteps.add(step))),
    ];
  }
}
