import 'package:flutter/material.dart';
import 'package:solducci/features/time_management/services/calendar_sync_service.dart';
import 'package:solducci/features/time_management/services/device_calendar.dart';

/// Phone calendars to show in Solducci, grouped by account. The checkbox of an
/// account switches all of its calendars at once.
class CalendarPicker extends StatelessWidget {
  final CalendarSyncService service;

  const CalendarPicker({super.key, required this.service});

  static const _accent = Color(0xFF14B8A6);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: service,
        builder: (context, _) {
          final byAccount = <String, List<DeviceCalendar>>{};
          for (final c in service.calendars) {
            final name = c.account.isEmpty || c.account == c.provider
                ? c.provider
                : '${c.provider} · ${c.account}';
            byAccount.putIfAbsent(name, () => []).add(c);
          }
          if (byAccount.isEmpty) {
            return const ListTile(
              title: Text(
                'Nessun calendario sul telefono',
                style: TextStyle(color: Colors.white54),
              ),
            );
          }
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final entry in byAccount.entries) ..._buildAccount(entry.key, entry.value),
            ],
          );
        },
      );

  List<Widget> _buildAccount(String name, List<DeviceCalendar> calendars) {
    final shown = calendars.where(service.isShown).length;
    final all = shown == calendars.length;
    return [
      CheckboxListTile(
        key: Key('calendar_account_$name'),
        tristate: true,
        value: all ? true : (shown == 0 ? false : null),
        activeColor: _accent,
        tileColor: Colors.white10,
        dense: true,
        onChanged: (_) => service.setShown(calendars, !all),
        title: Text(
          name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.bold),
        ),
        subtitle: Text(
          '$shown di ${calendars.length} visibili · tocca per '
          '${all ? 'nasconderli' : 'mostrarli'} tutti',
          style: const TextStyle(color: Colors.white38, fontSize: 12),
        ),
      ),
      for (final c in calendars)
        CheckboxListTile(
          key: Key('calendar_show_${c.id}'),
          value: service.isShown(c),
          activeColor: _accent,
          onChanged: (v) => service.setShown([c], v ?? false),
          secondary: Icon(Icons.circle, color: c.color, size: 14),
          title: Text(c.name, style: const TextStyle(color: Colors.white)),
        ),
    ];
  }
}

/// Quick access to [CalendarPicker] from the calendar.
Future<void> showCalendarPicker(
  BuildContext context, {
  required CalendarSyncService service,
  required VoidCallback onOpenSettings,
}) =>
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF1E1E1E),
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(sheet).height * 0.75),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Calendari da mostrare',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 12),
              Flexible(
                child: SingleChildScrollView(child: CalendarPicker(service: service)),
              ),
              TextButton.icon(
                key: const Key('calendar_picker_settings'),
                onPressed: () {
                  Navigator.pop(sheet);
                  onOpenSettings();
                },
                icon: const Icon(Icons.settings_outlined, size: 18),
                label: const Text('Impostazioni calendari'),
              ),
            ],
          ),
        ),
      ),
    );
