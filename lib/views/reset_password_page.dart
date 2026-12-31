import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:solducci/service/auth_service.dart';
import 'package:solducci/service/device_data_service.dart';
import 'package:solducci/widgets/auth/auth_form.dart';

/// Sets a new password with the code received by email.
class ResetPasswordPage extends StatefulWidget {
  final String email;
  final AuthService? authService;
  final DeviceDataService? deviceData;

  const ResetPasswordPage({super.key, required this.email, this.authService, this.deviceData});

  @override
  State<ResetPasswordPage> createState() => _ResetPasswordPageState();
}

class _ResetPasswordPageState extends State<ResetPasswordPage> {
  late final _authService = widget.authService ?? AuthService();
  final _formKey = GlobalKey<FormState>();
  final _codeController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmationController = TextEditingController();
  bool _isLoading = false;

  /// The code works once: after that, only the password is sent again.
  bool _codeAccepted = false;

  @override
  void dispose() {
    _codeController.dispose();
    _passwordController.dispose();
    _confirmationController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_isLoading || !_formKey.currentState!.validate()) return;
    setState(() => _isLoading = true);
    try {
      if (!_codeAccepted) {
        await _authService.verifyRecoveryCode(widget.email, _codeController.text);
        _codeAccepted = true;
      }
      final othersSignedOut = await _authService.updatePassword(_passwordController.text);
      if (await (widget.deviceData ?? DeviceDataService()).claimAfterSignIn()) return;
      if (!mounted) return;
      showAuthMessage(
        context,
        othersSignedOut
            ? 'Password aggiornata. Gli altri dispositivi dovranno accedere di nuovo.'
            : 'Password aggiornata, ma gli altri dispositivi potrebbero essere ancora collegati.',
      );
      context.go('/home');
    } catch (e) {
      if (mounted) showAuthError(context, e);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AuthForm(
      title: 'Nuova password',
      formKey: _formKey,
      // Once the code is accepted the user is signed in, and /login leads home
      onBack: () => context.canPop() ? context.pop() : context.go('/login'),
      children: [
        Text(
          _codeAccepted
              ? 'Codice accettato: manca solo la nuova password.'
              : 'Se ${widget.email} ha un account, riceverai un codice. '
                  'Scrivilo qui insieme alla nuova password.',
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 16),
        ),
        const SizedBox(height: 24),
        if (!_codeAccepted) ...[
          CodeField(controller: _codeController),
          const SizedBox(height: 20),
        ],
        NewPasswordFields(
          password: _passwordController,
          confirmation: _confirmationController,
        ),
        const SizedBox(height: 32),
        SubmitButton(label: 'Salva password', isLoading: _isLoading, onPressed: _save),
        const SizedBox(height: 12),
        if (!_codeAccepted) ...[
          ResendCodeButton(
            onResend: () => _authService.resetPasswordForEmail(widget.email),
          ),
          const Text(
            'Non lo trovi? Guarda anche nello spam.',
            textAlign: TextAlign.center,
          ),
        ],
      ],
    );
  }
}
