import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:solducci/service/auth_service.dart';
import 'package:solducci/service/device_data_service.dart';
import 'package:solducci/widgets/auth/auth_form.dart';

class ConfirmEmailArgs {
  final String email;

  /// True when no code was sent just now, e.g. coming from the login page.
  final bool sendNow;

  /// The password chosen on the sign-up page, null coming from the login page.
  final String? password;

  const ConfirmEmailArgs(this.email, {this.sendNow = false, this.password});
}

/// Confirms a new account with the code received by email.
class ConfirmEmailPage extends StatefulWidget {
  final ConfirmEmailArgs args;
  final AuthService? authService;
  final DeviceDataService? deviceData;

  const ConfirmEmailPage({super.key, required this.args, this.authService, this.deviceData});

  @override
  State<ConfirmEmailPage> createState() => _ConfirmEmailPageState();
}

class _ConfirmEmailPageState extends State<ConfirmEmailPage> {
  late final _authService = widget.authService ?? AuthService();
  final _formKey = GlobalKey<FormState>();
  final _codeController = TextEditingController();
  bool _isLoading = false;

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _confirm() async {
    if (_isLoading || !_formKey.currentState!.validate()) return;
    setState(() => _isLoading = true);
    try {
      await _authService.confirmSignUp(
        widget.args.email,
        _codeController.text,
        password: widget.args.password,
      );
      // Even if the router has already left this page
      if (await (widget.deviceData ?? DeviceDataService()).claimAfterSignIn()) return;
      if (mounted) context.go('/home');
    } catch (e) {
      if (mounted) showAuthError(context, e);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AuthForm(
      title: 'Conferma email',
      formKey: _formKey,
      onBack: () => context.go('/login'),
      children: [
        Text(
          'Scrivi il codice inviato a ${widget.args.email}.',
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 16),
        ),
        const SizedBox(height: 24),
        CodeField(controller: _codeController),
        const SizedBox(height: 32),
        SubmitButton(label: 'Conferma', isLoading: _isLoading, onPressed: _confirm),
        const SizedBox(height: 12),
        ResendCodeButton(
          sendNow: widget.args.sendNow,
          onResend: () => _authService.resendSignUpCode(widget.args.email),
        ),
        const SizedBox(height: 24),
        const Text(
          'Non lo trovi? Guarda anche nello spam. Se avevi già un account con '
          'questa email il codice non arriva: accedi, o reimposta la password.',
          textAlign: TextAlign.center,
        ),
        TextButton(
          onPressed: () => context.go('/login'),
          child: const Text('Vai al login'),
        ),
      ],
    );
  }
}
