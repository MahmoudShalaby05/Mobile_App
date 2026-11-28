import 'package:flutter/material.dart';

import '../../theme/pantry_theme.dart';
import 'auth_form.dart';

/// The default minimum used by the Smart Pantry Firebase Auth project.
const _minimumPasswordLength = 6;
const _recommendedPasswordLength = 12;

String? validateNewPassword(String? value) {
  final requiredError = requirePassword(value);
  if (requiredError != null) return requiredError;
  if (value!.length < _minimumPasswordLength) {
    return 'Use at least $_minimumPasswordLength characters.';
  }
  return null;
}

class PasswordRequirements extends StatelessWidget {
  const PasswordRequirements({required this.controller, super.key});

  final TextEditingController controller;

  @override
  Widget build(
    BuildContext context,
  ) => ValueListenableBuilder<TextEditingValue>(
    valueListenable: controller,
    builder: (context, value, _) {
      final password = value.text;
      final distinctCharacters = password.runes.toSet().length;
      final strength = switch (password.length) {
        < _minimumPasswordLength => 'Weak',
        >= _recommendedPasswordLength when distinctCharacters >= 6 => 'Strong',
        _ when distinctCharacters >= 4 => 'Fair',
        _ => 'Weak',
      };
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 4,
        children: [
          const Text('Required: at least $_minimumPasswordLength characters.'),
          const Text(
            'Recommended: use $_recommendedPasswordLength or more characters and avoid common words.',
          ),
          if (password.isNotEmpty)
            Text(
              'Password strength estimate: $strength',
              style: const TextStyle(color: leaf, fontWeight: FontWeight.w600),
            ),
        ],
      );
    },
  );
}
