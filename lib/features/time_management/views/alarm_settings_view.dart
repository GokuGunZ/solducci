import 'package:flutter/material.dart';
import 'package:solducci/features/time_management/services/alarm_platform.dart';
import 'package:solducci/widgets/solducci_app_bar.dart';

/// How alarms ring on this phone: sound, vibration, volume, snooze, permissions.
class AlarmSettingsView extends StatefulWidget {
  final AlarmPlatform platform;

  const AlarmSettingsView({super.key, this.platform = const AlarmPlatform()});

  @override
  State<AlarmSettingsView> createState() => _AlarmSettingsViewState();
}

class _AlarmSettingsViewState extends State<AlarmSettingsView>
    with WidgetsBindingObserver {
  static const _accent = Color(0xFFEF4444);

  AlarmSoundSettings? _settings;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _run(widget.platform.getSettings);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Permissions are granted in the system settings: re-read when coming back.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _run(widget.platform.getSettings);
  }

  Future<void> _run(Future<AlarmSoundSettings> Function() action) async {
    try {
      final settings = await action();
      if (mounted) setState(() => _settings = settings);
    } catch (e) {
      if (!mounted) return;
      if (_settings == null) {
        setState(() => _error =
            'Le impostazioni della sveglia sono disponibili solo su Android.');
      } else {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Impostazione non salvata: $e')));
      }
    }
  }

  void _save(AlarmSoundSettings next) {
    setState(() => _settings = next);
    _run(() => widget.platform.saveSettings(next));
  }

  Future<void> _test() async {
    await widget.platform.test();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('La sveglia suona tra 5 secondi: blocca lo schermo per provarla.'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = _settings;
    return Scaffold(
      backgroundColor: const Color(0xFF121212),
      appBar: SolducciAppBar(
        // These settings belong to the phone, not to a context.
        showContextSwitcher: false,
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: const Text(
          'Impostazioni sveglie',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
      ),
      body: s == null
          ? Center(
              child: _error == null
                  ? const CircularProgressIndicator(color: _accent)
                  : Padding(
                      padding: const EdgeInsets.all(32),
                      child: Text(
                        _error!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white70),
                      ),
                    ),
            )
          : _buildBody(s),
    );
  }

  Widget _buildBody(AlarmSoundSettings s) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (!s.canNotify || !s.canExact || !s.canFullScreen) _buildMissingPermissions(s),
        _section('Tipo di allarme', [
          for (final (mode, label, icon) in const [
            ('sound_vibrate', 'Suono e vibrazione', Icons.vibration),
            ('sound', 'Solo suono', Icons.volume_up),
            ('vibrate', 'Solo vibrazione', Icons.smartphone),
          ])
            RadioListTile<String>(
              key: Key('alarm_mode_$mode'),
              value: mode,
              groupValue: s.mode,
              activeColor: _accent,
              controlAffinity: ListTileControlAffinity.trailing,
              secondary: Icon(icon, color: Colors.white70),
              title: Text(label, style: const TextStyle(color: Colors.white)),
              onChanged: (value) => _save(s.copyWith(mode: value)),
            ),
        ]),
        if (s.mode != 'vibrate')
          _section('Suono', [
            ListTile(
              key: const Key('alarm_sound_tile'),
              leading: const Icon(Icons.music_note, color: Colors.white70),
              title: const Text('Suoneria', style: TextStyle(color: Colors.white)),
              subtitle: Text(s.soundTitle, style: const TextStyle(color: Colors.white54)),
              trailing: const Icon(Icons.chevron_right, color: Colors.white54),
              onTap: () => _run(widget.platform.pickSound),
            ),
            ListTile(
              leading: const Icon(Icons.volume_down, color: Colors.white70),
              title: const Text('Volume', style: TextStyle(color: Colors.white)),
              subtitle: Slider(
                value: s.volume.clamp(0.0, 1.0),
                activeColor: _accent,
                onChanged: (v) => setState(() => _settings = s.copyWith(volume: v)),
                onChangeEnd: (v) => widget.platform.setVolume(v),
              ),
            ),
            SwitchListTile(
              value: s.crescendo,
              activeColor: _accent,
              secondary: const Icon(Icons.trending_up, color: Colors.white70),
              title: const Text('Volume crescente', style: TextStyle(color: Colors.white)),
              subtitle: const Text(
                'Parte piano e arriva al massimo in 30 secondi',
                style: TextStyle(color: Colors.white54),
              ),
              onChanged: (v) => _save(s.copyWith(crescendo: v)),
            ),
          ]),
        _section('Comportamento', [
          _minutesTile(
            key: 'alarm_snooze_minutes',
            icon: Icons.snooze,
            title: 'Posticipa di',
            value: s.snoozeMinutes,
            options: const [1, 5, 10, 15, 20, 30],
            onChanged: (v) => _save(s.copyWith(snoozeMinutes: v)),
          ),
          _minutesTile(
            key: 'alarm_silence_minutes',
            icon: Icons.notifications_off_outlined,
            title: 'Silenzia da sola dopo',
            value: s.autoSilenceMinutes,
            options: const [1, 5, 10, 15, 20, 30],
            onChanged: (v) => _save(s.copyWith(autoSilenceMinutes: v)),
          ),
          if (!s.canOverlay)
            ListTile(
              key: const Key('alarm_overlay_tile'),
              leading: const Icon(Icons.open_in_full, color: Colors.white70),
              title: const Text(
                'Schermo intero anche mentre usi il telefono',
                style: TextStyle(color: Colors.white),
              ),
              subtitle: const Text(
                'Senza questo permesso, a telefono sbloccato la sveglia appare '
                'come avviso in alto con Posticipa e Spegni.',
                style: TextStyle(color: Colors.white54),
              ),
              trailing: const Icon(Icons.chevron_right, color: Colors.white54),
              onTap: () => widget.platform.openPermission('overlay'),
            ),
        ]),
        const SizedBox(height: 8),
        FilledButton.icon(
          key: const Key('alarm_test_btn'),
          onPressed: _test,
          icon: const Icon(Icons.play_arrow),
          label: const Text('Prova la sveglia tra 5 secondi'),
          style: FilledButton.styleFrom(
            backgroundColor: _accent,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 16),
          ),
        ),
        const SizedBox(height: 16),
        const Text(
          'Queste impostazioni valgono per tutte le sveglie di questo telefono.',
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.white38, fontSize: 12),
        ),
      ],
    );
  }

  Widget _buildMissingPermissions(AlarmSoundSettings s) {
    return _section(
      'Permessi mancanti',
      [
        for (final (kind, granted, label) in [
          ('notifications', s.canNotify, 'Consenti le notifiche'),
          ('exact', s.canExact, 'Consenti sveglie all\'ora esatta'),
          ('fullScreen', s.canFullScreen, 'Consenti lo schermo intero'),
        ])
          if (!granted)
            ListTile(
              leading: const Icon(Icons.warning_amber, color: Colors.orangeAccent),
              title: Text(label, style: const TextStyle(color: Colors.white)),
              subtitle: const Text(
                'Senza, la sveglia può non suonare in tempo',
                style: TextStyle(color: Colors.white54),
              ),
              trailing: const Icon(Icons.chevron_right, color: Colors.white54),
              onTap: () => widget.platform.openPermission(kind),
            ),
      ],
    );
  }

  Widget _minutesTile({
    required String key,
    required IconData icon,
    required String title,
    required int value,
    required List<int> options,
    required ValueChanged<int> onChanged,
  }) {
    final values = {...options, value}.toList()..sort();
    return ListTile(
      leading: Icon(icon, color: Colors.white70),
      title: Text(title, style: const TextStyle(color: Colors.white)),
      trailing: DropdownButton<int>(
        key: Key(key),
        value: value,
        dropdownColor: const Color(0xFF1E1E1E),
        underline: const SizedBox.shrink(),
        style: const TextStyle(color: Colors.white, fontSize: 16),
        items: [
          for (final m in values) DropdownMenuItem(value: m, child: Text('$m min')),
        ],
        onChanged: (v) {
          if (v != null) onChanged(v);
        },
      ),
    );
  }

  Widget _section(String title, List<Widget> children) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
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
