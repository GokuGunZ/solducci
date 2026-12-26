import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:solducci/service/auth_service.dart';
import 'package:solducci/widgets/auth/auth_form.dart';

class ForgotPasswordPage extends StatefulWidget {
  final AuthService? authService;

  const ForgotPasswordPage({super.key, this.authService});

  @override
  State<ForgotPasswordPage> createState() => _ForgotPasswordPageState();
}

class _ForgotPasswordPageState extends State<ForgotPasswordPage> {
  late final _authService = widget.authService ?? AuthService();
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  bool _isLoading = false;

  @override
  void dispose() {
    _emailController.dispose();
    super.dispose();
  }

  /// `go`, not `push`: with the login page underneath, the router would leave
  /// the reset page as soon as the code signs the user in.
  void _openReset() => context.go('/reset_password', extra: _emailController.text.trim());

  Future<void> _sendCode() async {
    if (_isLoading || !_formKey.currentState!.validate()) return;
    setState(() => _isLoading = true);
    try {
      await _authService.resetPasswordForEmail(_emailController.text.trim());
      if (mounted) _openReset();
    } catch (e) {
      if (mounted) showAuthError(context, e);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AuthForm(
      title: 'Password dimenticata',
      formKey: _formKey,
      onBack: () => context.go('/login'),
      children: [
        const Text(
          'Inserisci la tua email: ti mandiamo un codice per scegliere una nuova password.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 16),
        ),
        const SizedBox(height: 24),
        EmailField(controller: _emailController),
        const SizedBox(height: 32),
        SubmitButton(label: 'Invia codice', isLoading: _isLoading, onPressed: _sendCode),
        const SizedBox(height: 12),
        TextButton(
          onPressed: () {
            if (_formKey.currentState!.validate()) _openReset();
          },
          child: const Text('Ho già un codice'),
        ),
        TextButton(
          onPressed: () => context.go('/login'),
          child: const Text('Torna al login'),
        ),
      ],
    );
  }
}
