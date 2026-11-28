import 'package:flutter/material.dart';

import 'auth_form.dart';
import 'password_requirements.dart';

/// Submits registration details and returns a user-facing message on failure.
/// The caller owns any navigation or session changes after success.
typedef SignupSubmission = Future<String?> Function({
  required String fullName,
  required String email,
  required String password,
});

class SignupPage extends StatefulWidget {
  const SignupPage({
    required this.onSignup,
    required this.onBackToLogin,
    super.key,
  });

  final SignupSubmission onSignup;
  final VoidCallback onBackToLogin;

  @override
  State<SignupPage> createState() => _SignupPageState();
}

class _SignupPageState extends State<SignupPage> {
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirmation = TextEditingController();
  final _emailFocus = FocusNode();
  final _passwordFocus = FocusNode();
  final _confirmationFocus = FocusNode();

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    _confirmation.dispose();
    _emailFocus.dispose();
    _passwordFocus.dispose();
    _confirmationFocus.dispose();
    super.dispose();
  }

  String? _validateConfirmation(String? value) {
    if (value == null || value.isEmpty) return 'Confirm your password.';
    if (value != _password.text) return 'Passwords do not match.';
    return null;
  }

  @override
  Widget build(BuildContext context) => AuthForm(
    heading: 'Create your account',
    description: 'Keep track of what’s in your pantry.',
    actionLabel: 'Create account',
    pendingLabel: 'Creating account…',
    onSubmit: () => widget.onSignup(
      fullName: _name.text.trim(),
      email: _email.text.trim(),
      password: _password.text,
    ),
    prompt: 'Already have an account?',
    linkLabel: 'Log in',
    onLinkPressed: widget.onBackToLogin,
    buildFields: (submit, submitting) => [
      TextFormField(
        controller: _name,
        onEditingComplete: _emailFocus.requestFocus,
        enabled: !submitting,
        keyboardType: TextInputType.name,
        textCapitalization: TextCapitalization.words,
        textInputAction: TextInputAction.next,
        autofillHints: const [AutofillHints.name],
        validator: (value) => value == null || value.trim().isEmpty
            ? 'Enter your full name.'
            : null,
        decoration: const InputDecoration(
          labelText: 'Full name',
          errorMaxLines: 3,
        ),
      ),
      const SizedBox(height: 12),
      AuthEmailField(
        controller: _email,
        focusNode: _emailFocus,
        nextFocus: _passwordFocus,
        enabled: !submitting,
        autofillHint: AutofillHints.email,
      ),
      const SizedBox(height: 12),
      AuthPasswordField(
        label: 'Password',
        controller: _password,
        focusNode: _passwordFocus,
        nextFocus: _confirmationFocus,
        validator: validateNewPassword,
        enabled: !submitting,
        autofillHint: AutofillHints.newPassword,
      ),
      const SizedBox(height: 8),
      PasswordRequirements(controller: _password),
      const SizedBox(height: 12),
      AuthPasswordField(
        label: 'Confirm password',
        controller: _confirmation,
        focusNode: _confirmationFocus,
        validator: _validateConfirmation,
        enabled: !submitting,
        autofillHint: AutofillHints.newPassword,
        onSubmitted: submit,
      ),
    ],
  );
}
