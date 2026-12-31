import 'package:flutter/material.dart';
import 'package:solducci/service/device_data_service.dart';

/// Asks for confirmation, then signs out and restarts the app.
Future<void> showSignOutDialog(BuildContext context, {DeviceDataService? service}) =>
    showDialog<void>(
      context: context,
      builder: (_) => SignOutDialog(service: service),
    );

class SignOutDialog extends StatefulWidget {
  final DeviceDataService? service;

  const SignOutDialog({super.key, this.service});

  @override
  State<SignOutDialog> createState() => _SignOutDialogState();
}

class _SignOutDialogState extends State<SignOutDialog> {
  late final _service = widget.service ?? DeviceDataService();

  /// Null until it is known: signing out waits for it.
  bool? _hasUnsent;
  bool _isLeaving = false;
  bool _hasFailed = false;

  @override
  void initState() {
    super.initState();
    _service.hasUnsentCaptures().then((value) {
      if (mounted) setState(() => _hasUnsent = value);
    });
  }

  Future<void> _leave() async {
    if (_isLeaving) return;
    setState(() => _isLeaving = true);
    try {
      await _service.signOut();
    } catch (e) {
      debugPrint('Sign-out failed: $e');
      if (!mounted) return;
      setState(() {
        _isLeaving = false;
        _hasFailed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_isLeaving,
      child: AlertDialog(
        title: const Text('Vuoi uscire?'),
        scrollable: true,
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Le tue sveglie non suoneranno su questo telefono finché non rientri.',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            const Text('Per rientrare servono internet, email e password.'),
            const SizedBox(height: 12),
            const Text(
              'Viste, regole e importazioni in sospeso restano su questo telefono per '
              'quando torni. Se accede un altro account vengono cancellate.',
            ),
            if (_hasUnsent ?? false) ...[
              const SizedBox(height: 16),
              const Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.warning_amber_rounded, color: Colors.orange),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text('Hai una cattura non ancora salvata: uscendo la perdi.'),
                  ),
                ],
              ),
            ],
            if (_hasFailed) ...[
              const SizedBox(height: 16),
              const Text('Uscita non completata. Chiudi l\'app e riaprila.'),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: _isLeaving ? null : () => Navigator.pop(context),
            child: const Text('Annulla'),
          ),
          TextButton(
            onPressed: _isLeaving || _hasUnsent == null ? null : _leave,
            child: _isLeaving
                ? const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Esci'),
          ),
        ],
      ),
    );
  }
}
