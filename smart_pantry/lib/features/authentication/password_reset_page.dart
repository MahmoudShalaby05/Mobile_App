import 'package:flutter/material.dart';

import 'auth_form.dart';

typedef PasswordResetSubmission = Future<String?> Function(String email);

class PasswordResetPage extends StatefulWidget {
  const PasswordResetPage({
    required this.initialEmail,
    required this.onRequest,
    super.key,
  });

  final String initialEmail;
  final PasswordResetSubmission onRequest;

  @override
  State<PasswordResetPage> createState() => _PasswordResetPageState();
}

class _PasswordResetPageState extends State<PasswordResetPage> {
  late final _email = TextEditingController(text: widget.initialEmail);

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<String?> _requestReset() async {
    final error = await widget.onRequest(_email.text.trim());
    if (mounted && error == null) Navigator.of(context).pop(true);
    return error;
  }

  @override
  Widget build(BuildContext context) => AuthForm(
    heading: 'Reset your password',
    description: 'Enter the email address you use to log in.',
    actionLabel: 'Send reset link',
    pendingLabel: 'Sending reset link…',
    onSubmit: _requestReset,
    linkLabel: 'Cancel',
    onLinkPressed: () => Navigator.of(context).pop(),
    buildFields: (submit, submitting) => [
      AuthEmailField(
        controller: _email,
        enabled: !submitting,
        autofillHint: AutofillHints.email,
        onSubmitted: submit,
      ),
    ],
  );
}
