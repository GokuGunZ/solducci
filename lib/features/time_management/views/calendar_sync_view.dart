import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:solducci/features/time_management/services/calendar_sync_service.dart';
import 'package:solducci/features/time_management/services/device_calendar.dart';
import 'package:solducci/widgets/solducci_app_bar.dart';

/// Which phone calendars to show in Solducci, and where Solducci writes its own
/// programmes.
class CalendarSyncView extends StatefulWidget {
  final CalendarSyncService? service;

  const CalendarSyncView({super.key, this.service});

  @override
  State<CalendarSyncView> createState() => _CalendarSyncViewState();
}

class _CalendarSyncViewState extends State<CalendarSyncView> with WidgetsBindingObserver {
  static const _accent = Color(0xFF14B8A6);

  late final _service = widget.service ?? CalendarSyncService.instance;
  bool _busy = false;
  bool _denied = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _service.load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Accounts and permissions change in the system settings.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_busy) _service.load();
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Operazione non riuscita: $e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggle(bool on) => _run(() async {
        if (!on) return _service.disable();
        final granted = await _service.enable();
        if (mounted) setState(() => _denied = !granted);
      });

  Future<void> _syncNow() => _run(() async {
        await _service.platform.requestSync();
        await _service.sync();
        await _service.load();
      });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF121212),
      appBar: SolducciAppBar(
        // These settings belong to the phone, not to a context.
        showContextSwitcher: false,
        title: const Text('Sincronizza calendari'),
      ),
      body: ListenableBuilder(
        listenable: _service,
        builder: (context, _) => _service.isSupported
            ? _buildBody()
            : const Center(
                child: Padding(
                  padding: EdgeInsets.all(32),
                  child: Text(
                    'La sincronizzazione dei calendari è disponibile solo su Android.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white70),
                  ),
                ),
              ),
      ),
    );
  }

  Widget _buildBody() {
    final enabled = _service.isEnabled;
    return Column(
      children: [
        SizedBox(height: 3, child: _busy ? const LinearProgressIndicator() : null),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              _section(null, [
                SwitchListTile(
                  key: const Key('calendar_sync_switch'),
                  value: enabled,
                  activeColor: _accent,
                  onChanged: _busy ? null : _toggle,
                  title: const Text(
                    'Usa i calendari del telefono',
                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                  ),
                  subtitle: const Text(
                    'Google, Outlook/Exchange, Samsung, CalDAV e tutti gli altri '
                    'account già collegati al telefono.',
                    style: TextStyle(color: Colors.white54),
                  ),
                ),
                if (_denied && !enabled)
                  ListTile(
                    leading: const Icon(Icons.warning_amber, color: Colors.orangeAccent),
                    title: const Text(
                      'Permesso negato: aprilo dalle impostazioni dell\'app',
                      style: TextStyle(color: Colors.white),
                    ),
                    trailing: const Icon(Icons.chevron_right, color: Colors.white54),
                    onTap: () => _run(() => _service.platform.openSettings('appSettings')),
                  ),
              ]),
              if (enabled) ...[
                _buildShown(),
                _buildExport(),
                FilledButton.icon(
                  key: const Key('calendar_sync_now'),
                  onPressed: _busy ? null : _syncNow,
                  icon: const Icon(Icons.sync),
                  label: const Text('Sincronizza ora'),
                  style: FilledButton.styleFrom(
                    backgroundColor: _accent,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  _status,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: _service.lastError == null ? Colors.white38 : Colors.orangeAccent,
                    fontSize: 12,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  String get _status {
    if (_service.lastError case final error?) return 'Ultima scrittura non riuscita: $error';
    if (_service.lastSync case final at?) {
      return 'Aggiornato alle ${DateFormat('HH:mm').format(at)}';
    }
    return 'Si aggiorna da solo quando apri la tab Tempo o cambi qualcosa.';
  }

  Widget _buildShown() {
    final byAccount = <String, List<DeviceCalendar>>{};
    for (final c in _service.calendars) {
      final name = c.account.isEmpty || c.account == c.provider
          ? c.provider
          : '${c.provider} · ${c.account}';
      byAccount.putIfAbsent(name, () => []).add(c);
    }
    return _section('Mostra in Solducci', [
      for (final entry in byAccount.entries) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(entry.key, style: const TextStyle(color: Colors.white38, fontSize: 12)),
          ),
        ),
        for (final c in entry.value)
          CheckboxListTile(
            key: Key('calendar_show_${c.id}'),
            value: _service.isShown(c),
            activeColor: _accent,
            onChanged: (v) => _run(() => _service.setShown(c, v ?? false)),
            secondary: Icon(Icons.circle, color: c.color, size: 14),
            title: Text(c.name, style: const TextStyle(color: Colors.white)),
          ),
      ],
      if (byAccount.isEmpty)
        const ListTile(
          title: Text(
            'Nessun calendario sul telefono',
            style: TextStyle(color: Colors.white54),
          ),
        ),
      ListTile(
        key: const Key('calendar_add_account'),
        leading: const Icon(Icons.person_add_alt, color: Colors.white70),
        title: const Text('Collega un altro account', style: TextStyle(color: Colors.white)),
        subtitle: const Text(
          'Google, Outlook/Exchange… Per iCloud o un indirizzo ICS, aggiungilo a '
          'Google Calendar dal web oppure usa un\'app CalDAV: poi comparirà qui.',
          style: TextStyle(color: Colors.white54),
        ),
        onTap: () => _run(() => _service.platform.openSettings('addAccount')),
      ),
    ]);
  }

  Widget _buildExport() {
    final writable = _service.calendars.where((c) => c.canWrite).toList();
    final target =
        writable.any((c) => c.id == _service.targetId) ? _service.targetId : null;
    const labels = {
      ExportKind.scenario: ('Programmi', 'Eventi, viaggi e uscite con una data decisa'),
      ExportKind.routine: ('Routine', 'Come eventi che si ripetono ogni settimana'),
      ExportKind.task: ('Scadenze delle task', 'Solo quelle ancora da fare'),
    };
    return _section('Scrivi i dati di Solducci nel calendario', [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: DropdownButtonFormField<int?>(
          key: ValueKey('calendar_target_$target'),
          value: target,
          isExpanded: true,
          dropdownColor: const Color(0xFF1E1E1E),
          style: const TextStyle(color: Colors.white, fontSize: 16),
          decoration: const InputDecoration(
            labelText: 'Calendario di destinazione',
            labelStyle: TextStyle(color: Colors.white54),
          ),
          items: [
            const DropdownMenuItem(value: null, child: Text('Non scrivere')),
            for (final c in writable)
              DropdownMenuItem(
                value: c.id,
                child: Text('${c.name} (${c.provider})', overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: _busy ? null : (id) => _run(() => _service.setTarget(id)),
        ),
      ),
      if (target != null) ...[
        for (final kind in ExportKind.values)
          SwitchListTile(
            key: Key('calendar_export_${kind.name}'),
            value: _service.kinds.contains(kind),
            activeColor: _accent,
            onChanged: _busy ? null : (v) => _run(() => _service.setKind(kind, v)),
            title: Text(labels[kind]!.$1, style: const TextStyle(color: Colors.white)),
            subtitle: Text(labels[kind]!.$2, style: const TextStyle(color: Colors.white54)),
          ),
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Text(
            'Comprende tutti i tuoi contesti, gruppi inclusi: chi vede quel calendario '
            'vedrà anche questi eventi. Le modifiche vanno fatte in Solducci; cambiando '
            'calendario o spegnendo, gli eventi scritti vengono rimossi.',
            style: TextStyle(color: Colors.white38, fontSize: 12),
          ),
        ),
      ],
    ]);
  }

  Widget _section(String? title, List<Widget> children) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null)
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 8),
              child: Text(
                title,
                style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.bold),
              ),
            ),
          Material(
            color: const Color(0xFF1E1E1E),
            borderRadius: BorderRadius.circular(16),
            clipBehavior: Clip.antiAlias,
            child: Column(children: children),
          ),
        ],
      ),
    );
  }
}
