import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:solducci/features/time_management/services/routine_task_link_service.dart';
import 'package:solducci/models/routine.dart';
import 'package:solducci/models/task.dart';
import 'package:solducci/service/task_service.dart';
import 'package:solducci/service/time_management_service.dart';

/// Text field + button to append a step.
class AddStepField extends StatefulWidget {
  final ValueChanged<String> onAdd;

  const AddStepField({super.key, required this.onAdd});

  @override
  State<AddStepField> createState() => _AddStepFieldState();
}

class _AddStepFieldState extends State<AddStepField> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    _controller.clear();
    widget.onAdd(text);
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      key: const Key('routine_step_field'),
      controller: _controller,
      style: const TextStyle(color: Colors.white),
      textInputAction: TextInputAction.next,
      // Keeps the keyboard open to type several steps in a row.
      onEditingComplete: _submit,
      decoration: InputDecoration(
        hintText: 'Aggiungi un passo (es. Bere un bicchiere d\'acqua)',
        hintStyle: const TextStyle(color: Colors.white30, fontSize: 14),
        border: InputBorder.none,
        suffixIcon: IconButton(
          key: const Key('routine_add_step_btn'),
          tooltip: 'Aggiungi passo',
          icon: const Icon(Icons.add_circle, color: Color(0xFF8B5CF6)),
          onPressed: _submit,
        ),
      ),
    );
  }
}

/// The practical steps of a saved routine: they are the sub-tasks of its task
/// in the "Routine" list, so they can be checked off from here or from Task.
class RoutineStepsSection extends StatefulWidget {
  final RoutineTemplate routine;
  final TimeManagementService service;
  final RoutineTaskLinkService? links;

  const RoutineStepsSection({
    super.key,
    required this.routine,
    required this.service,
    this.links,
  });

  @override
  State<RoutineStepsSection> createState() => _RoutineStepsSectionState();
}

class _RoutineStepsSectionState extends State<RoutineStepsSection> {
  late final RoutineTaskLinkService _links = widget.links ?? RoutineTaskLinkService();
  late RoutineTemplate _routine = widget.routine;
  List<Task>? _steps;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final taskId = _routine.taskId;
    if (taskId != null) await _links.resetStaleTasks([taskId]);
    final steps = await _links.getSteps(_routine);
    if (mounted) setState(() => _steps = steps);
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
      if (_routine.taskId == null) {
        _routine = await widget.service.getRoutineById(_routine.id) ?? _routine;
      }
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Passo non aggiornato: $e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openTask() async {
    final task = await TaskService().getTaskById(_routine.taskId!);
    if (task != null && mounted) context.push('/space/tasks/${task.documentId}');
  }

  @override
  Widget build(BuildContext context) {
    final steps = _steps;
    final done = steps?.where((s) => s.isCompleted).length ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                steps == null || steps.isEmpty
                    ? 'Passi della routine'
                    : 'Passi della routine · $done/${steps.length} oggi',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            if (_routine.taskId != null)
              TextButton.icon(
                key: const Key('routine_open_task'),
                onPressed: _openTask,
                icon: const Icon(Icons.checklist_rounded, size: 16),
                label: const Text('Apri in Task'),
              ),
          ],
        ),
        if (steps == null || _busy) const LinearProgressIndicator(minHeight: 2),
        for (final step in steps ?? const <Task>[])
          CheckboxListTile(
            key: Key('routine_step_${step.id}'),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            dense: true,
            activeColor: const Color(0xFF10B981),
            value: step.isCompleted,
            onChanged: _busy
                ? null
                : (value) => _run(
                      () => value == true
                          ? TaskService().completeTask(step.id)
                          : TaskService().uncompleteTask(step.id),
                    ),
            title: Text(
              step.title,
              style: TextStyle(
                color: step.isCompleted ? Colors.white38 : Colors.white,
                decoration: step.isCompleted ? TextDecoration.lineThrough : null,
              ),
            ),
            secondary: IconButton(
              tooltip: 'Rimuovi passo',
              icon: const Icon(Icons.close, size: 18, color: Colors.white38),
              onPressed: _busy ? null : () => _run(() => TaskService().deleteTask(step.id)),
            ),
          ),
        AddStepField(onAdd: (title) => _run(() => _links.addSteps(_routine, [title]))),
        const Text(
          'I passi sono sotto-task della lista "Routine" e ripartono da zero ogni giorno. '
          'Quando li completi tutti la routine risulta fatta.',
          style: TextStyle(color: Colors.white38, fontSize: 12),
        ),
      ],
    );
  }
}
