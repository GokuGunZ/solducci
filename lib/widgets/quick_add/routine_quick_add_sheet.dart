import 'package:flutter/material.dart';
import 'package:solducci/service/time_management_service.dart';
import 'package:solducci/features/time_management/widgets/routine_editor_sections.dart';
import 'package:solducci/models/routine.dart';
import 'package:solducci/service/context_manager.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import 'base_quick_add_sheet.dart';
import 'package:solducci/widgets/common/view_group_picker_sheet.dart';

class RoutineQuickAddForm extends StatefulWidget {
  final String? selectedFolderId; // Usato qui come 'Categoria' per coerenza
  final VoidCallback onAdded;

  const RoutineQuickAddForm({
    super.key,
    this.selectedFolderId,
    required this.onAdded,
  });

  static Future<void> show({
    required BuildContext context,
    required Future<List<CollectionFolder>> foldersFuture,
    required VoidCallback onAdded,
  }) {
    return BaseQuickAddSheet.show(
      context: context,
      title: 'Nuova Routine',
      themeColor: const Color(0xFFF59E0B),
      folderSelectorLabel: 'Categoria',
      foldersFuture: foldersFuture,
      childBuilder: (ctx, folderId) => RoutineQuickAddForm(
        selectedFolderId: folderId,
        onAdded: onAdded,
      ),
    );
  }

  @override
  State<RoutineQuickAddForm> createState() => _RoutineQuickAddFormState();
}

class _RoutineQuickAddFormState extends State<RoutineQuickAddForm> {
  final _nameController = TextEditingController();
  List<RoutineSlot> _slots = [
    for (int day = 1; day <= 5; day++)
      (day: day, time: const TimeOfDay(hour: 8, minute: 0)),
  ];
  List<RoutineAlarmDraft> _alarms = [];
  int? _durationMinutes;
  bool _isSaving = false;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _nameController.text.trim();
    if (name.isEmpty || _slots.isEmpty) return;

    final userId = Supabase.instance.client.auth.currentUser?.id;
    if (userId == null) return;

    final currentContext = ContextManager().currentContext;
    String? targetGroupId = currentContext.groupId;
    String? targetUserId = currentContext.isPersonal ? userId : null;

    if (currentContext.isView) {
      final choice = await ViewGroupPickerSheet.show(
        context,
        title: 'Nuova Routine',
        subtitle: 'Scegli in quale contesto creare questa routine',
      );
      if (choice == null) return;
      if (choice.isPersonal) {
        targetUserId = userId;
        targetGroupId = null;
      } else {
        targetGroupId = choice.groupId;
        targetUserId = null;
      }
    }

    setState(() => _isSaving = true);
    try {
      final categoryName = ['Mattina', 'Sera', 'Lavoro', 'Fitness'].elementAtOrNull(int.tryParse(widget.selectedFolderId ?? '0') ?? 0) ?? 'Generale';
      
      final templateId = const Uuid().v4();
      final template = RoutineTemplate(
        id: templateId,
        userId: targetUserId ?? userId, 
        groupId: targetGroupId,
        name: name,
        description: 'Categoria: $categoryName',
        isActive: true,
        durationMinutes: _durationMinutes,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final schedules = _slots.map((slot) => RoutineSchedule(
        id: const Uuid().v4(),
        routineTemplateId: templateId,
        dayOfWeek: slot.day,
        targetTime: slot.time,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      )).toList();

      final alarmObjects = _alarms.map((a) => RoutineAlarm(
        id: const Uuid().v4(),
        routineTemplateId: templateId,
        offsetMinutes: a.offset,
        label: a.label,
        alarmType: a.type,
        trigger: a.trigger,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      )).toList();

      await TimeManagementService().createRoutineTemplate(template, schedules, alarmObjects);
      
      if (mounted) {
        widget.onAdded();
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Errore durante l'aggiunta")));
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: _nameController,
          style: const TextStyle(color: Colors.white),
          decoration: InputDecoration(
            labelText: 'Nome Routine *',
            labelStyle: const TextStyle(color: Colors.white54),
            filled: true,
            fillColor: const Color(0xFF2A2A2D),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
          ),
        ),
        const SizedBox(height: 16),
        RoutineScheduleEditor(
          slots: _slots,
          color: const Color(0xFFF59E0B),
          onChanged: (slots) => setState(() => _slots = slots),
        ),
        const SizedBox(height: 16),
        RoutineAlarmsEditor(
          alarms: _alarms,
          color: const Color(0xFFF59E0B),
          onAlarmsChanged: (alarms) => setState(() => _alarms = alarms),
          durationMinutes: _durationMinutes,
          onDurationChanged: (d) => setState(() => _durationMinutes = d),
          slots: _slots,
        ),
        const SizedBox(height: 32),
        ElevatedButton(
          onPressed: _isSaving ? null : _save,
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFFF59E0B),
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 16),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            disabledBackgroundColor: const Color(0xFFF59E0B).withOpacity(0.5),
          ),
          child: _isSaving
              ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : const Text('Aggiungi', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        ),
      ],
    );
  }
}
