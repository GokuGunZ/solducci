import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:solducci/service/auth_service.dart';
import 'package:solducci/service/device_data_service.dart';
import 'package:solducci/views/confirm_email_page.dart';
import 'package:solducci/widgets/auth/auth_form.dart';

class SignupPage extends StatefulWidget {
  final AuthService? authService;
  final DeviceDataService? deviceData;

  const SignupPage({super.key, this.authService, this.deviceData});

  @override
  State<SignupPage> createState() => _SignupPageState();
}

class _SignupPageState extends State<SignupPage> {
  late final _authService = widget.authService ?? AuthService();
  final _formKey = GlobalKey<FormState>();
  final _nicknameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmationController = TextEditingController();
  bool _isLoading = false;

  @override
  void dispose() {
    _nicknameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmationController.dispose();
    super.dispose();
  }

  Future<void> _signup() async {
    if (_isLoading || !_formKey.currentState!.validate()) return;
    setState(() => _isLoading = true);
    final email = _emailController.text.trim();
    try {
      final signedIn = await _authService.signUpWithPassword(
        email,
        _passwordController.text,
        nickname: _nicknameController.text.trim(),
      );
      if (signedIn && await (widget.deviceData ?? DeviceDataService()).claimAfterSignIn()) return;
      if (!mounted) return;
      if (signedIn) {
        context.go('/home');
      } else {
        context.go('/confirm_email', 
            extra: ConfirmEmailArgs(email, password: _passwordController.text));
      }
    } catch (e) {
      if (mounted) showAuthError(context, e);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AuthForm(
      title: 'Registrati',
      formKey: _formKey,
      children: [
        TextFormField(
          controller: _nicknameController,
          decoration: const InputDecoration(
            labelText: 'Nickname',
            helperText: 'Il nome che vedranno i membri dei tuoi gruppi',
          ),
          maxLength: 40,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.next,
          autofillHints: const [AutofillHints.nickname],
          validator: (value) =>
              (value ?? '').trim().isEmpty ? 'Scegli un nickname' : null,
        ),
        const SizedBox(height: 12),
        EmailField(controller: _emailController),
        const SizedBox(height: 20),
        NewPasswordFields(
          password: _passwordController,
          confirmation: _confirmationController,
          label: 'Password',
        ),
        const SizedBox(height: 32),
        SubmitButton(label: 'Registrati', isLoading: _isLoading, onPressed: _signup),
      ],
    );
  }
}
