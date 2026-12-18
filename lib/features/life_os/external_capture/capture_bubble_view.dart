import 'package:flutter/material.dart';
import 'package:solducci/features/life_os/external_capture/capture_bridge.dart';
import 'package:solducci/features/life_os/external_capture/main_session_host.dart';
import 'package:solducci/theme/app_theme.dart';

/// Switches on and off the floating icon that captures a seed over other apps.
class CaptureBubbleView extends StatefulWidget {
  final CaptureBridge bridge;

  const CaptureBubbleView({super.key, this.bridge = const CaptureBridge()});

  @override
  State<CaptureBubbleView> createState() => _CaptureBubbleViewState();
}

class _CaptureBubbleViewState extends State<CaptureBubbleView> {
  late final AppLifecycleListener _lifecycle;
  BubbleState? _state;

  /// The user went to grant the permission in order to switch the bubble on.
  bool _askedPermission = false;
  bool _permissionRefused = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _onResume);
    MainSessionHost.bubbleChanges.addListener(_refresh);
    _refresh();
  }

  @override
  void dispose() {
    MainSessionHost.bubbleChanges.removeListener(_refresh);
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    final state = await widget.bridge.bubbleState();
    if (mounted) setState(() => _state = state);
  }

  Future<void> _onResume() async {
    await _refresh();
    if (!mounted || !_askedPermission) return;
    _askedPermission = false;
    if (_state!.permitted) {
      await _switch(true);
    } else {
      setState(() => _permissionRefused = true);
    }
  }

  Future<void> _switch(bool on) async {
    if (on && !_state!.permitted) {
      _askedPermission = true;
      await widget.bridge.openOverlaySettings();
      return;
    }
    _permissionRefused = false;
    await widget.bridge.setBubbleEnabled(on);
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final state = _state;
    return Scaffold(
      appBar: AppBar(title: const Text('Bolla di cattura')),
      body: state == null
          ? const SizedBox.shrink()
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                SwitchListTile(
                  secondary: const Icon(Icons.all_inclusive_rounded, color: AppTheme.primary),
                  title: const Text('Mostra la bolla'),
                  subtitle: const Text('Un\'icona sopra le altre app per catturare un seme al volo. '
                      'Da aperta, tienila premuta per scegliere la modalità.'),
                  value: state.enabled && state.permitted,
                  onChanged: state.supported ? _switch : null,
                ),
                if (!state.supported)
                  const _Note('Non disponibile su questo dispositivo.')
                else if (!state.permitted)
                  ..._permissionHelp(revoked: state.enabled),
                const SizedBox(height: 8),
                const _Note(
                  'Trascinala dove preferisci: si aggancia al bordo. '
                  'Lasciala sulla X in basso per spegnerla.',
                ),
                const _Note(
                  'Finché è accesa, Android mostra una notifica silenziosa.',
                ),
                const _Note(
                  'Non può apparire sulla schermata di blocco e in alcune app protette, '
                  'come le Impostazioni e spesso quelle bancarie.',
                ),
              ],
            ),
    );
  }

  List<Widget> _permissionHelp({required bool revoked}) {
    return [
      _Note(
        revoked
            ? 'La bolla è spenta perché il permesso "Mostra sopra altre app" è stato tolto. '
                'Riattivala per concederlo di nuovo.'
            : 'Serve il permesso "Mostra sopra altre app": attivando la bolla si apre '
                'la pagina di Android per concederlo.',
      ),
      if (_permissionRefused) ...[
        const _Note(
          'Il permesso non risulta concesso. Se Android lo mostra bloccato: apri le '
          'informazioni dell\'app, tocca ⋮ in alto, scegli "Consenti impostazioni con '
          'restrizioni", poi riattiva la bolla.',
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: widget.bridge.openAppInfo,
            icon: const Icon(Icons.info_outline_rounded),
            label: const Text('Informazioni app'),
          ),
        ),
      ],
    ];
  }
}

class _Note extends StatelessWidget {
  final String text;
  const _Note(this.text);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Text(text, style: const TextStyle(color: Colors.white60, fontSize: 13, height: 1.4)),
      );
}
