import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:solducci/service/auth_service.dart';
import 'package:solducci/widgets/auth/auth_form.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Changes the password of the signed-in user.
class ChangePasswordPage extends StatefulWidget {
  final AuthService? authService;

  const ChangePasswordPage({super.key, this.authService});

  @override
  State<ChangePasswordPage> createState() => _ChangePasswordPageState();
}

class _ChangePasswordPageState extends State<ChangePasswordPage> {
  late final _authService = widget.authService ?? AuthService();
  final _formKey = GlobalKey<FormState>();
  final _currentController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmationController = TextEditingController();
  bool _isLoading = false;

  @override
  void dispose() {
    _currentController.dispose();
    _passwordController.dispose();
    _confirmationController.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_isLoading) return;
    setState(() => _isLoading = true);
    try {
      await action();
    } catch (e) {
      if (mounted) showAuthError(context, e);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    await _run(() async {
      try {
        await _authService.checkCurrentPassword(_currentController.text);
      } on AuthException catch (e) {
        if (e.code != 'invalid_credentials') rethrow;
        if (mounted) showAuthFailure(context, 'La password attuale non è corretta.');
        return;
      }
      final othersSignedOut = await _authService.updatePassword(_passwordController.text);
      if (!mounted) return;
      showAuthMessage(
        context,
        othersSignedOut
            ? 'Password aggiornata. Gli altri dispositivi dovranno accedere di nuovo.'
            : 'Password aggiornata, ma gli altri dispositivi potrebbero essere ancora collegati.',
      );
      context.pop();
    });
  }

  Future<void> _sendCode() => _run(() async {
        final email = _authService.currentEmail;
        if (email == null) return;
        await _authService.resetPasswordForEmail(email);
        if (mounted) context.pushReplacement('/reset_password', extra: email);
      });

  @override
  Widget build(BuildContext context) {
    return AuthForm(
      title: 'Cambia password',
      formKey: _formKey,
      children: [
        PasswordField(controller: _currentController, label: 'Password attuale'),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            onPressed: _isLoading ? null : _sendCode,
            child: const Text('Non la ricordi? Usa un codice via email'),
          ),
        ),
        const SizedBox(height: 12),
        NewPasswordFields(
          password: _passwordController,
          confirmation: _confirmationController,
        ),
        const SizedBox(height: 32),
        SubmitButton(label: 'Salva password', isLoading: _isLoading, onPressed: _save),
      ],
    );
  }
}
