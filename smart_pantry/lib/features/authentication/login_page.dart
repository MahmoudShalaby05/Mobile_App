import 'package:flutter/material.dart';

import 'auth_form.dart';
import 'password_reset_page.dart';
import 'signup_page.dart';

/// Submits credentials and returns a user-facing message if the attempt fails.
/// The caller owns any navigation or session changes after success.
typedef LoginSubmission = Future<String?> Function({
  required String email,
  required String password,
});

class LoginPage extends StatefulWidget {
  const LoginPage({
    required this.onLogin,
    required this.onSignup,
    required this.onPasswordReset,
    super.key,
  });

  final LoginSubmission onLogin;
  final SignupSubmission onSignup;
  final PasswordResetSubmission onPasswordReset;

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _email = TextEditingController();
  final _password = TextEditingController();

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  void _openSignup() {
    FocusScope.of(context).unfocus();
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (context) => SignupPage(
          onSignup: widget.onSignup,
          onBackToLogin: () => Navigator.of(context).pop(),
        ),
      ),
    );
  }

  Future<void> _openPasswordReset() async {
    FocusScope.of(context).unfocus();
    final requested = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => PasswordResetPage(
          initialEmail: _email.text.trim(),
          onRequest: widget.onPasswordReset,
        ),
      ),
    );
    if (!mounted || requested != true) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text(
            'If an account exists for that email, you’ll receive a password reset link.',
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) => AuthForm(
    heading: 'Welcome back',
    description: 'Log in to manage your pantry.',
    actionLabel: 'Log in',
    pendingLabel: 'Logging in…',
    onSubmit: () =>
        widget.onLogin(email: _email.text.trim(), password: _password.text),
    prompt: 'New to Smart Pantry?',
    linkLabel: 'Sign up',
    onLinkPressed: _openSignup,
    buildFields: (submit, submitting) => [
      AuthEmailField(
        controller: _email,
        enabled: !submitting,
        autofillHint: AutofillHints.username,
      ),
      const SizedBox(height: 12),
      AuthPasswordField(
        label: 'Password',
        controller: _password,
        validator: requirePassword,
        enabled: !submitting,
        autofillHint: AutofillHints.password,
        onSubmitted: submit,
      ),
      Align(
        alignment: AlignmentDirectional.centerEnd,
        child: TextButton(
          style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
          onPressed: submitting ? null : _openPasswordReset,
          child: const Text('Forgot password?'),
        ),
      ),
    ],
  );
}
