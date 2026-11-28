import 'package:flutter/material.dart';

import '../../theme/pantry_theme.dart';
import '../../widgets/smart_pantry_mark.dart';

const _appVersion = String.fromEnvironment('FLUTTER_BUILD_NAME');
const _appBuild = String.fromEnvironment('FLUTTER_BUILD_NUMBER');

class AboutSmartPantryPage extends StatelessWidget {
  const AboutSmartPantryPage({super.key});

  @override
  Widget build(BuildContext context) {
    final versionLabel = _appVersion.isEmpty
        ? 'Version unavailable'
        : 'Version $_appVersion${_appBuild.isEmpty ? '' : ' (build $_appBuild)'}';
    return Scaffold(
      appBar: AppBar(title: const Text('About Smart Pantry')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            const Align(
              alignment: AlignmentDirectional.centerStart,
              child: SmartPantryMark(size: 64),
            ),
            const SizedBox(height: 12),
            Semantics(
              header: true,
              child: Text(
                'Smart Pantry',
                style: editorial.copyWith(fontSize: 30),
              ),
            ),
            const SizedBox(height: 8),
            const Text(SmartPantryMark.tagline),
            const SizedBox(height: 12),
            const Text(
              'Keep track of food, plan shopping, and find recipes for what you have.',
            ),
            const SizedBox(height: 16),
            Text(versionLabel),
            const SizedBox(height: 16),
            const Text('CSC422 Mobile Programming'),
            const Text('Misr International University'),
            const SizedBox(height: 16),
            OutlinedButton(
              onPressed: () => Navigator.of(context).push<void>(
                MaterialPageRoute<void>(
                  builder: (_) => const _PrivacyInformationPage(),
                ),
              ),
              child: const Text('Privacy information'),
            ),
            TextButton(
              onPressed: () => showLicensePage(
                context: context,
                applicationName: 'Smart Pantry',
                applicationVersion: _appVersion.isEmpty ? null : _appVersion,
                applicationIcon: const SmartPantryMark(size: 36),
              ),
              child: const Text('Open-source licenses'),
            ),
          ],
        ),
      ),
    );
  }
}

class _PrivacyInformationPage extends StatelessWidget {
  const _PrivacyInformationPage();

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Privacy information')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text('Development-stage privacy information'),
          for (final (heading, body) in const [
            (
              'Account information',
              'Firebase Authentication holds your account email and display name. It manages password sign-in, password changes, and reset links.',
            ),
            (
              'Profile picture',
              'When you save a picture, Smart Pantry stores a small JPEG thumbnail in your own Firestore profile. Use Account to replace or remove it.',
            ),
            (
              'Saved data and account switching',
              'Smart Pantry uses Firebase to persist profile data. Firestore rules restrict user records to their owner. Signing out or switching accounts clears the previous account’s screens and in-memory app state. Home identifies the current demo data.',
            ),
            (
              'Password and account options',
              'Use Account to change your password, or Forgot password on Login to request a reset link. Self-service email changes and permanent account deletion are currently unavailable.',
            ),
          ]) ...[
            const SizedBox(height: 18),
            Semantics(
              header: true,
              child: Text(heading, style: editorial.copyWith(fontSize: 22)),
            ),
            const SizedBox(height: 6),
            Text(body),
          ],
        ],
      ),
    ),
  );
}
