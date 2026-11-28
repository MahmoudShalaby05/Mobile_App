import 'package:flutter/material.dart';

import '../../theme/pantry_theme.dart';
import 'auth_form.dart';
import 'password_requirements.dart';

class ChangePasswordDialog extends StatefulWidget {
  const ChangePasswordDialog({required this.onChange, super.key});

  final Future<String?> Function(String currentPassword, String newPassword)
  onChange;

  @override
  State<ChangePasswordDialog> createState() => _ChangePasswordDialogState();
}

class _ChangePasswordDialogState extends State<ChangePasswordDialog> {
  final _form = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _new = TextEditingController();
  final _confirmation = TextEditingController();
  final _newFocus = FocusNode();
  final _confirmationFocus = FocusNode();

  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _current.dispose();
    _new.dispose();
    _confirmation.dispose();
    _newFocus.dispose();
    _confirmationFocus.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving) return;
    final invalid = _form.currentState!.validateGranularly();
    if (invalid.isNotEmpty) {
      final first = invalid.first;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (first.mounted) Scrollable.ensureVisible(first.context);
      });
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _error = null;
    });
    String? error;
    try {
      error = await widget.onChange(_current.text, _new.text);
    } catch (_) {
      error = 'Could not change your password. Please try again.';
    }
    if (!mounted) return;
    if (error == null) {
      Navigator.pop(context, true);
      return;
    }
    setState(() {
      _saving = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) => PopScope<bool>(
    canPop: !_saving,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop || !mounted) return;
      _current.clear();
      _new.clear();
      _confirmation.clear();
    },
    child: AlertDialog(
      scrollable: true,
      title: const Text('Change password'),
      content: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          spacing: 12,
          children: [
            AuthPasswordField(
              label: 'Current password',
              controller: _current,
              nextFocus: _newFocus,
              validator: (value) => requirePassword(value) == null
                  ? null
                  : 'Enter your current password.',
              enabled: !_saving,
            ),
            AuthPasswordField(
              label: 'New password',
              controller: _new,
              focusNode: _newFocus,
              nextFocus: _confirmationFocus,
              validator: (value) {
                final error = validateNewPassword(value);
                if (error != null) return error;
                return value == _current.text
                    ? 'Choose a password different from your current one.'
                    : null;
              },
              enabled: !_saving,
            ),
            PasswordRequirements(controller: _new),
            AuthPasswordField(
              label: 'Confirm new password',
              controller: _confirmation,
              focusNode: _confirmationFocus,
              validator: (value) {
                if (value == null || value.isEmpty) {
                  return 'Confirm your new password.';
                }
                return value == _new.text ? null : 'Passwords do not match.';
              },
              enabled: !_saving,
              onSubmitted: _submit,
            ),
            if (_saving) const LinearProgressIndicator(),
            if (_error case final error?)
              Semantics(
                liveRegion: true,
                child: Text(error, style: const TextStyle(color: clay)),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving ? null : _submit,
          child: Text(_saving ? 'Saving…' : 'Save password'),
        ),
      ],
    ),
  );
}
