import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:solducci/models/time_scenario.dart';

/// Opens a dark modal bottom sheet to edit a [TimeScenario]'s title, dates,
/// location, and countdown flag.
Future<void> showEditScenarioSheet(
  BuildContext context, {
  required TimeScenario scenario,
  required ValueChanged<TimeScenario> onSave,
}) async {
  final titleController = TextEditingController(text: scenario.title);
  final locationController = TextEditingController(text: scenario.location ?? '');
  DateTime startDate = scenario.startDate.toLocal();
  DateTime? endDate = scenario.endDate?.toLocal();
  bool hasCountdown = scenario.hasCountdown;
  final showEndDate = scenario.scenarioType == 'trip' || endDate != null;

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: const Color(0xFF141417),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
    ),
    builder: (sheetCtx) {
      return StatefulBuilder(
        builder: (ctx, setSheetState) {
          final dateFmt = DateFormat('dd MMM yyyy', 'it_IT');
          final timeFmt = DateFormat('HH:mm', 'it_IT');

          Future<void> pickStart() async {
            final d = await showDatePicker(
              context: ctx,
              initialDate: startDate,
              firstDate: DateTime(2020),
              lastDate: DateTime(2035),
            );
            if (d == null || !ctx.mounted) return;
            final t = await showTimePicker(
              context: ctx,
              initialTime: TimeOfDay.fromDateTime(startDate),
            );
            if (!ctx.mounted) return;
            setSheetState(() {
              startDate = DateTime(
                d.year,
                d.month,
                d.day,
                t?.hour ?? startDate.hour,
                t?.minute ?? startDate.minute,
              );
              if (endDate != null && endDate!.isBefore(startDate)) {
                endDate = startDate.add(const Duration(hours: 2));
              }
            });
          }

          Future<void> pickEnd() async {
            final base = endDate ?? startDate.add(const Duration(days: 1));
            final d = await showDatePicker(
              context: ctx,
              initialDate: base,
              firstDate: startDate,
              lastDate: DateTime(2035),
            );
            if (d == null || !ctx.mounted) return;
            final t = await showTimePicker(
              context: ctx,
              initialTime: TimeOfDay.fromDateTime(base),
            );
            if (!ctx.mounted) return;
            setSheetState(() {
              endDate = DateTime(
                d.year,
                d.month,
                d.day,
                t?.hour ?? base.hour,
                t?.minute ?? base.minute,
              );
            });
          }

          return Padding(
            padding: EdgeInsets.only(
              left: 20,
              right: 20,
              top: 20,
              bottom: MediaQuery.of(ctx).viewInsets.bottom + 24,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Modifica Dettagli',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 19,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    key: const Key('edit_scenario_title_field'),
                    controller: titleController,
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
                    decoration: const InputDecoration(
                      labelText: 'Titolo',
                      labelStyle: TextStyle(color: Colors.white54),
                      filled: true,
                      fillColor: Color(0xFF1E1E22),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.all(Radius.circular(12)),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const Key('edit_scenario_location_field'),
                    controller: locationController,
                    style: const TextStyle(color: Colors.white),
                    decoration: const InputDecoration(
                      labelText: 'Luogo / Destinazione',
                      labelStyle: TextStyle(color: Colors.white54),
                      prefixIcon: Icon(Icons.place_rounded, color: Colors.white54, size: 18),
                      filled: true,
                      fillColor: Color(0xFF1E1E22),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.all(Radius.circular(12)),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: _TwoLineDateTimeButton(
                          label: showEndDate ? 'Inizio' : 'Data e Ora',
                          dateText: dateFmt.format(startDate),
                          timeText: timeFmt.format(startDate),
                          onTap: pickStart,
                        ),
                      ),
                      if (showEndDate) ...[
                        const SizedBox(width: 10),
                        Expanded(
                          child: _TwoLineDateTimeButton(
                            label: 'Fine',
                            dateText: endDate != null
                                ? dateFmt.format(endDate!)
                                : 'Imposta fine',
                            timeText: endDate != null
                                ? timeFmt.format(endDate!)
                                : '--:--',
                            onTap: pickEnd,
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 10),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'Mostra Countdown',
                      style: TextStyle(color: Colors.white, fontSize: 14),
                    ),
                    value: hasCountdown,
                    activeColor: const Color(0xFF6366F1),
                    onChanged: (val) => setSheetState(() => hasCountdown = val),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      key: const Key('edit_scenario_save_btn'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF6366F1),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: () {
                        final newTitle = titleController.text.trim();
                        if (newTitle.isEmpty) return;

                        final newMetadata = Map<String, dynamic>.from(scenario.metadata)
                          ..['title'] = newTitle;
                        if (!startDate.isAtSameMomentAs(scenario.startDate)) {
                          newMetadata['date_decided'] = true;
                        }
                        final loc = locationController.text.trim();
                        final updated = scenario.copyWith(
                          startDate: startDate,
                          endDate: endDate,
                          location: loc.isEmpty ? null : loc,
                          hasCountdown: hasCountdown,
                          metadata: newMetadata,
                        );
                        onSave(updated);
                        Navigator.pop(sheetCtx);
                      },
                      child: const Text(
                        'Salva Modifiche',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}

class _TwoLineDateTimeButton extends StatelessWidget {
  final String label;
  final String dateText;
  final String timeText;
  final VoidCallback onTap;

  const _TwoLineDateTimeButton({
    required this.label,
    required this.dateText,
    required this.timeText,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: const Color(0xFF1E1E22),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.white12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: const TextStyle(color: Colors.white38, fontSize: 11),
            ),
            const SizedBox(height: 4),
            Text(
              dateText,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
            Text(
              timeText,
              style: const TextStyle(
                color: Color(0xFF6366F1),
                fontSize: 14,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
