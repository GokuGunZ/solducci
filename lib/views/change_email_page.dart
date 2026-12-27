import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:solducci/service/auth_service.dart';
import 'package:solducci/utils/auth_rules.dart';
import 'package:solducci/widgets/auth/auth_form.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Moves the account to another address, confirmed by a code sent to each one.
class ChangeEmailPage extends StatefulWidget {
  final AuthService? authService;

  const ChangeEmailPage({super.key, this.authService});

  @override
  State<ChangeEmailPage> createState() => _ChangeEmailPageState();
}

class _ChangeEmailPageState extends State<ChangeEmailPage> {
  late final _authService = widget.authService ?? AuthService();
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _oldCodeController = TextEditingController();
  final _newCodeController = TextEditingController();
  bool _isLoading = false;

  /// Set once the codes are on their way.
  String? _newEmail;
  late String _oldEmail;

  /// Each code works once, so an accepted one is not sent again.
  final _accepted = <String>{};

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _oldCodeController.dispose();
    _newCodeController.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_isLoading || !_formKey.currentState!.validate()) return;
    setState(() => _isLoading = true);
    try {
      await action();
    } catch (e) {
      if (mounted) showAuthError(context, e);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _sendCodes() => _run(() async {
        final newEmail = _emailController.text.trim();
        try {
          await _authService.checkCurrentPassword(_passwordController.text);
        } on AuthException catch (e) {
          if (e.code != 'invalid_credentials') rethrow;
          if (mounted) showAuthFailure(context, 'La password non è corretta.');
          return;
        }
        _oldEmail = _authService.currentEmail!;
        await _authService.requestEmailChange(newEmail);
        _newEmail = newEmail;
      });

  Future<void> _confirm() => _run(() async {
        for (final (email, controller) in [
          (_newEmail!, _newCodeController),
          (_oldEmail, _oldCodeController),
        ]) {
          if (_accepted.contains(email)) continue;
          final complete = await _authService.confirmEmailChange(email, controller.text);
          _accepted.add(email);
          if (complete) {
            if (!mounted) return;
            showAuthMessage(context, 'Email aggiornata: da ora accedi con $_newEmail.');
            context.pop();
            return;
          }
        }
        if (mounted) showAuthFailure(context, 'Cambio non completato: chiedi due nuovi codici.');
      });

  Future<void> _resend() async {
    await _authService.requestEmailChange(_newEmail!);
    // New codes restart the confirmation of both addresses
    if (mounted) setState(_accepted.clear);
  }

  @override
  Widget build(BuildContext context) {
    final newEmail = _newEmail;
    return AuthForm(
      title: 'Cambia email',
      formKey: _formKey,
      children: newEmail == null
          ? [
              Text(
                'Ora accedi con ${_authService.currentEmail ?? ''}.',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 16),
              ),
              const SizedBox(height: 24),
              EmailField(
                controller: _emailController,
                label: 'Nuova email',
                validator: (value) =>
                    value?.trim().toLowerCase() == _authService.currentEmail?.toLowerCase()
                        ? 'È già la tua email'
                        : validateEmail(value),
              ),
              const SizedBox(height: 20),
              PasswordField(controller: _passwordController),
              const SizedBox(height: 32),
              SubmitButton(label: 'Invia i codici', isLoading: _isLoading, onPressed: _sendCodes),
            ]
          : [
              const Text(
                'Abbiamo inviato due codici diversi, uno per indirizzo.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 16),
              ),
              const SizedBox(height: 24),
              for (final (email, controller) in [
                (_oldEmail, _oldCodeController),
                (newEmail, _newCodeController),
              ]) ...[
                Text(
                  _accepted.contains(email) ? '$email: confermato' : 'Codice inviato a $email',
                ),
                if (!_accepted.contains(email))
                  CodeField(
                    key: ValueKey(email),
                    controller: controller,
                    label: email == newEmail ? 'Codice nuova email' : 'Codice email attuale',
                  ),
                const SizedBox(height: 20),
              ],
              const SizedBox(height: 12),
              SubmitButton(label: 'Conferma', isLoading: _isLoading, onPressed: _confirm),
              const SizedBox(height: 12),
              ResendCodeButton(onResend: _resend),
            ],
    );
  }
}
