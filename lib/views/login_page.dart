import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:solducci/service/auth_service.dart';
import 'package:solducci/service/device_data_service.dart';
import 'package:solducci/views/confirm_email_page.dart';
import 'package:solducci/widgets/auth/auth_form.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class LoginPage extends StatefulWidget {
  final AuthService? authService;
  final DeviceDataService? deviceData;

  const LoginPage({super.key, this.authService, this.deviceData});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  late final _authService = widget.authService ?? AuthService();
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _isLoading = false;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    if (_isLoading || !_formKey.currentState!.validate()) return;
    setState(() => _isLoading = true);
    final email = _emailController.text.trim();
    try {
      await _authService.signInWithPassword(email, _passwordController.text);
      // Even if the router has already left this page
      if (await (widget.deviceData ?? DeviceDataService()).claimAfterSignIn()) return;
      if (mounted) context.go('/home');
    } catch (e) {
      if (!mounted) return;
      if (e is AuthException && e.code == 'email_not_confirmed') {
        context.go('/confirm_email', extra: ConfirmEmailArgs(email, sendNow: true));
      } else {
        showAuthError(context, e);
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AuthForm(
      title: 'Accesso',
      formKey: _formKey,
      children: [
        EmailField(controller: _emailController),
        const SizedBox(height: 20),
        PasswordField(controller: _passwordController),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            onPressed: () => context.push('/forgot_password'),
            child: const Text('Password dimenticata?'),
          ),
        ),
        const SizedBox(height: 20),
        SubmitButton(label: 'Accedi', isLoading: _isLoading, onPressed: _login),
        const SizedBox(height: 20),
        OutlinedButton(
          onPressed: () => context.push('/signup'),
          child: const Text('Crea un account'),
        ),
      ],
    );
  }
}
