import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:solducci/features/time_management/services/device_calendar.dart';

/// "sab 19 dicembre · 20:30 – 22:00", "19 dicembre – 22 dicembre · tutto il giorno".
String describeDeviceEventTime(DeviceEvent e) {
  final day = DateFormat('EEE d MMMM', 'it_IT');
  final time = DateFormat('HH:mm');
  if (e.allDay) {
    // The end is exclusive.
    final last = DateTime(e.end.year, e.end.month, e.end.day - 1);
    return last.isAfter(e.start)
        ? '${day.format(e.start)} – ${day.format(last)} · tutto il giorno'
        : '${day.format(e.start)} · tutto il giorno';
  }
  final from = '${day.format(e.start)} · ${time.format(e.start)}';
  if (!e.end.isAfter(e.start)) return from;
  return DateUtils.isSameDay(e.start, e.end)
      ? '$from – ${time.format(e.end)}'
      : '$from – ${day.format(e.end)} · ${time.format(e.end)}';
}

/// Details of an event of the phone. It can be edited only in its own app.
Future<void> showDeviceEventSheet(
  BuildContext context,
  DeviceEvent event, {
  required VoidCallback onOpenExternally,
}) =>
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF1E1E1E),
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                event.title.isEmpty ? '(senza titolo)' : event.title,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 16),
              for (final (icon, text, color) in [
                (Icons.schedule, describeDeviceEventTime(event), Colors.white54),
                if (event.location.isNotEmpty)
                  (Icons.place_outlined, event.location, Colors.white54),
                (Icons.calendar_today, event.calendarName, event.color),
              ])
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Row(
                    children: [
                      Icon(icon, size: 20, color: color),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(text, style: const TextStyle(color: Colors.white70)),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 8),
              FilledButton.tonalIcon(
                key: const Key('device_event_open'),
                onPressed: () {
                  Navigator.pop(sheet);
                  onOpenExternally();
                },
                icon: const Icon(Icons.open_in_new, size: 18),
                label: const Text('Apri nell\'app calendario'),
              ),
            ],
          ),
        ),
      ),
    );
