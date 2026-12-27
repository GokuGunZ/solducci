import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:solducci/ui_elements/solducci_logo.dart';
import 'package:solducci/utils/auth_error_messages.dart';
import 'package:solducci/utils/auth_rules.dart';

/// Common frame of the account pages: one column, readable on any width.
class AuthForm extends StatelessWidget {
  final String title;
  final GlobalKey<FormState> formKey;
  final List<Widget> children;

  /// Set on the pages that have nothing below them in the navigation stack.
  final VoidCallback? onBack;

  const AuthForm({
    super.key,
    required this.title,
    required this.formKey,
    required this.children,
    this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    final page = Scaffold(
      appBar: AppBar(
        title: Text(title),
        leading: onBack == null ? null : BackButton(onPressed: onBack),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Form(
              key: formKey,
              child: AutofillGroup(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Center(child: SolducciLogo()),
                      const SizedBox(height: 32),
                      ...children,
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (onBack == null) return page;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) onBack!();
      },
      child: page,
    );
  }
}

class EmailField extends StatelessWidget {
  final TextEditingController controller;
  final String label;

  final FormFieldValidator<String> validator;

  const EmailField({
    super.key,
    required this.controller,
    this.label = 'Email',
    this.validator = validateEmail,
  });

  @override
  Widget build(BuildContext context) => TextFormField(
        controller: controller,
        decoration: InputDecoration(labelText: label),
        keyboardType: TextInputType.emailAddress,
        autofillHints: const [AutofillHints.email],
        autocorrect: false,
        textInputAction: TextInputAction.next,
        validator: validator,
      );
}

class PasswordField extends StatefulWidget {
  final TextEditingController controller;
  final String label;
  final String? helper;
  final bool isNew;
  final FormFieldValidator<String>? validator;

  const PasswordField({
    super.key,
    required this.controller,
    this.label = 'Password',
    this.helper,
    this.isNew = false,
    this.validator,
  });

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _visible = false;

  @override
  Widget build(BuildContext context) => TextFormField(
        controller: widget.controller,
        decoration: InputDecoration(
          labelText: widget.label,
          helperText: widget.helper,
          helperMaxLines: 2,
          errorMaxLines: 2,
          suffixIcon: IconButton(
            icon: Icon(_visible ? Icons.visibility : Icons.visibility_off),
            tooltip: _visible ? 'Nascondi password' : 'Mostra password',
            onPressed: () => setState(() => _visible = !_visible),
          ),
        ),
        obscureText: !_visible,
        enableSuggestions: false,
        autocorrect: false,
        autofillHints: [widget.isNew ? AutofillHints.newPassword : AutofillHints.password],
        validator: widget.validator ??
            (value) => (value ?? '').isEmpty ? 'Inserisci la password' : null,
      );
}

/// The two fields for choosing a password.
class NewPasswordFields extends StatelessWidget {
  final TextEditingController password;
  final TextEditingController confirmation;
  final String label;

  const NewPasswordFields({
    super.key,
    required this.password,
    required this.confirmation,
    this.label = 'Nuova password',
  });

  @override
  Widget build(BuildContext context) => Column(
        children: [
          PasswordField(
            controller: password,
            label: label,
            helper: passwordRulesText,
            isNew: true,
            validator: validateNewPassword,
          ),
          const SizedBox(height: 20),
          PasswordField(
            controller: confirmation,
            label: 'Ripeti la password',
            isNew: true,
            validator: (value) =>
                value == password.text ? null : 'Le password non corrispondono',
          ),
        ],
      );
}

class CodeField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final bool enabled;
  final FormFieldValidator<String>? validator;

  const CodeField({
    super.key,
    required this.controller,
    this.label = 'Codice',
    this.enabled = true,
    this.validator = validateCode,
  });

  @override
  Widget build(BuildContext context) => TextFormField(
        controller: controller,
        enabled: enabled,
        decoration: InputDecoration(labelText: label),
        keyboardType: TextInputType.number,
        // Drops the spaces that come with a pasted code
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(10),
        ],
        autofillHints: const [AutofillHints.oneTimeCode],
        validator: validator,
      );
}

class SubmitButton extends StatelessWidget {
  final String label;
  final bool isLoading;
  final VoidCallback onPressed;
  final Color? color;

  const SubmitButton({
    super.key,
    required this.label,
    required this.isLoading,
    required this.onPressed,
    this.color,
  });

  @override
  Widget build(BuildContext context) => FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: color,
          padding: const EdgeInsets.symmetric(vertical: 14),
        ),
        onPressed: isLoading ? null : onPressed,
        child: isLoading
            ? const SizedBox(
                height: 20,
                width: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Text(label),
      );
}

/// Asks for another code. Supabase accepts one request a minute per address.
class ResendCodeButton extends StatefulWidget {
  final Future<void> Function() onResend;

  /// Sends a code as soon as the page opens.
  final bool sendNow;

  const ResendCodeButton({super.key, required this.onResend, this.sendNow = false});

  @override
  State<ResendCodeButton> createState() => _ResendCodeButtonState();
}

class _ResendCodeButtonState extends State<ResendCodeButton> {
  static const _wait = 60;

  Timer? _timer;
  int _seconds = 0;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    if (widget.sendNow) {
      _sending = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _send());
    } else {
      _startWait();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _startWait() {
    _seconds = _wait;
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      setState(() => _seconds--);
      if (_seconds <= 0) timer.cancel();
    });
  }

  Future<void> _send() async {
    if (!mounted) return;
    setState(() => _sending = true);
    try {
      await widget.onResend();
      if (!mounted) return;
      showAuthMessage(context, 'Codice inviato: controlla la posta.');
      _startWait();
    } catch (e) {
      if (mounted) showAuthError(context, e);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) => TextButton(
        onPressed: _sending || _seconds > 0 ? null : _send,
        child: Text(
          _sending
              ? 'Invio in corso…'
              : _seconds > 0
                  ? 'Invia un nuovo codice tra $_seconds s'
                  : 'Invia un nuovo codice',
        ),
      );
}

void showAuthMessage(BuildContext context, String text) => _show(context, text, Colors.green[700]!);

void showAuthFailure(BuildContext context, String text) => _show(context, text, Colors.red[700]!);

void showAuthError(BuildContext context, Object error) =>
    showAuthFailure(context, authErrorMessage(error));

void _show(BuildContext context, String text, Color color) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(text, style: const TextStyle(color: Colors.white)),
      backgroundColor: color,
    ));
}
