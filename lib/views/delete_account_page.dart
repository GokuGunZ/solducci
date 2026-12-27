import 'package:flutter/material.dart';
import 'package:solducci/service/account_deletion_service.dart';
import 'package:solducci/widgets/auth/auth_form.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Explains what a deletion removes and keeps, then asks for the password.
class DeleteAccountPage extends StatefulWidget {
  final AccountDeletionService? service;

  const DeleteAccountPage({super.key, this.service});

  @override
  State<DeleteAccountPage> createState() => _DeleteAccountPageState();
}

class _DeleteAccountPageState extends State<DeleteAccountPage> {
  late final _service = widget.service ?? AccountDeletionService();
  final _formKey = GlobalKey<FormState>();
  final _passwordController = TextEditingController();
  bool _understood = false;
  bool _isLoading = false;

  @override
  void dispose() {
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    if (_isLoading || !_formKey.currentState!.validate()) return;
    if (!_understood) {
      showAuthFailure(context, 'Conferma di aver capito che non si può annullare.');
      return;
    }
    setState(() => _isLoading = true);
    try {
      await _service.deleteAccount(_passwordController.text);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      if (e is AuthException && e.code == 'invalid_credentials') {
        showAuthFailure(context, 'La password non è corretta.');
      } else {
        showAuthError(context, e);
      }
      return;
    }
    if (mounted) {
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (context) => PopScope(
          canPop: false,
          child: AlertDialog(
            title: const Text('Account eliminato'),
            content: const Text("Ora l'app cancella i dati da questo dispositivo e si riavvia."),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('OK')),
            ],
          ),
        ),
      );
    }
    await _service.leaveDevice();
  }

  @override
  Widget build(BuildContext context) {
    return AuthForm(
      title: 'Elimina account',
      formKey: _formKey,
      children: [
        const Text('Viene cancellato', style: TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 4),
        const Text(
          'Email, nickname e foto; spese, conti, note, liste, routine e sveglie personali; '
          'i gruppi in cui sei rimasto solo tu.',
        ),
        const SizedBox(height: 16),
        const Text('Resta nei gruppi', style: TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 4),
        const Text(
          'Le spese condivise e le tue quote, a nome "Utente eliminato", con i conti ancora '
          'aperti. I gruppi creati da te passano a un altro membro.',
        ),
        const SizedBox(height: 24),
        PasswordField(controller: _passwordController),
        const SizedBox(height: 12),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          value: _understood,
          onChanged: _isLoading ? null : (value) => setState(() => _understood = value!),
          title: const Text('Ho capito che non si può annullare'),
        ),
        const SizedBox(height: 20),
        SubmitButton(
          label: 'Elimina definitivamente',
          isLoading: _isLoading,
          onPressed: _delete,
          color: Colors.red[700],
        ),
      ],
    );
  }
}
