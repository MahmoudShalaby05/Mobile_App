import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/firebase_providers.dart';
import '../../theme/pantry_theme.dart';

class AccountPage extends ConsumerStatefulWidget {
  const AccountPage({this.user, super.key});

  final User? user;

  @override
  ConsumerState<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends ConsumerState<AccountPage> {
  Stream<User?>? _profileChanges;
  bool _signingOut = false;
  String? _logoutError;

  @override
  void initState() {
    super.initState();
    if (widget.user != null) {
      _profileChanges = ref.read(firebaseAuthProvider).userChanges();
    }
  }

  Future<void> _editName(User profile) async {
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _EditNameDialog(
        initialName: profile.displayName ?? '',
        save: (name) async {
          final currentUser = ref.read(firebaseAuthProvider).currentUser;
          if (currentUser == null || currentUser.uid != profile.uid) {
            throw FirebaseAuthException(code: 'session-changed');
          }
          await currentUser.updateDisplayName(name);
        },
      ),
    );
    if (!mounted || saved != true) return;
    if (ref.read(firebaseAuthProvider).currentUser?.uid != profile.uid) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Display name updated.')));
  }

  Future<void> _confirmLogout(User profile) async {
    if (_signingOut) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Log out?'),
        content: const Text(
          'You’ll need to sign in again to access your account.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Log out'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true || _signingOut) return;

    final auth = ref.read(firebaseAuthProvider);
    if (auth.currentUser?.uid != profile.uid) return;
    setState(() {
      _signingOut = true;
      _logoutError = null;
    });
    try {
      await auth.signOut();
      // The session router removes the signed-in navigator and this screen.
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _signingOut = false;
        _logoutError = _accountError(error, 'Could not log out.');
      });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_signingOut,
    child: Scaffold(
      appBar: AppBar(
        leading: const BackButton(),
        title: const Text('Account', style: editorial),
      ),
      body: SafeArea(
        top: false,
        child: StreamBuilder<User?>(
          stream: _profileChanges,
          initialData: widget.user,
          builder: (context, snapshot) {
            final profile = snapshot.data;
            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 28),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 18,
                    children: [
                      if (widget.user == null) ...[
                        const _ProfileHeader(name: 'Guest', initials: null),
                        _about,
                      ] else if (profile != null &&
                          profile.uid == widget.user?.uid)
                        ..._signedInContent(profile)
                      else
                        _about,
                      if (widget.user == null)
                        const Text(
                          'You’re browsing a local demo. Changes last until the app closes.',
                          style: TextStyle(color: leaf),
                        ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    ),
  );

  static const _about = _AccountPanel(
    title: 'About Smart Pantry',
    children: [
      Text(
        'Smart Pantry helps you keep track of food, plan shopping, and find recipes for what you have.',
      ),
    ],
  );

  List<Widget> _signedInContent(User profile) {
    final name = profile.displayName?.trim() ?? '';
    final words = name.split(RegExp(r'\s+'));
    final initials = name.isEmpty
        ? null
        : (words.first.characters.first +
                  (words.length > 1 ? words.last.characters.first : ''))
              .toUpperCase();

    return [
      _ProfileHeader(
        name: name.isEmpty ? 'Signed in' : name,
        initials: initials,
      ),
      _AccountPanel(
        title: 'Profile information',
        children: [
          const Text(
            'Email address',
            style: TextStyle(color: leaf, fontWeight: FontWeight.w600),
          ),
          Text(profile.email ?? 'Email unavailable'),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: _signingOut ? null : () => _editName(profile),
              icon: const Icon(Icons.edit_outlined),
              label: const Text('Edit display name'),
            ),
          ),
        ],
      ),
      _about,
      if (_logoutError case final error?) _AccountErrorMessage(error),
      OutlinedButton(
        style: OutlinedButton.styleFrom(
          foregroundColor: clay,
          side: const BorderSide(color: clay),
          minimumSize: const Size(48, 48),
        ),
        onPressed: _signingOut ? null : () => _confirmLogout(profile),
        child: Text(_signingOut ? 'Logging out…' : 'Log out'),
      ),
    ];
  }
}

class _ProfileHeader extends StatelessWidget {
  const _ProfileHeader({required this.name, required this.initials});

  final String name;
  final String? initials;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: lime,
      borderRadius: BorderRadius.circular(16),
    ),
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        spacing: 12,
        children: [
          ExcludeSemantics(
            child: CircleAvatar(
              radius: 32,
              backgroundColor: pine,
              foregroundColor: paper,
              child: initials == null
                  ? const Icon(Icons.person_outline, size: 30)
                  : SizedBox.square(
                      dimension: 38,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          initials!,
                          style: editorial.copyWith(color: paper, fontSize: 24),
                        ),
                      ),
                    ),
            ),
          ),
          Semantics(
            header: true,
            child: Text(
              name,
              style: editorial.copyWith(fontSize: 27),
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    ),
  );
}

class _AccountPanel extends StatelessWidget {
  const _AccountPanel({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: line),
    ),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Semantics(
            header: true,
            child: Text(title, style: editorial.copyWith(fontSize: 22)),
          ),
          ...children,
        ],
      ),
    ),
  );
}

class _EditNameDialog extends StatefulWidget {
  const _EditNameDialog({required this.initialName, required this.save});

  final String initialName;
  final Future<void> Function(String name) save;

  @override
  State<_EditNameDialog> createState() => _EditNameDialogState();
}

class _EditNameDialogState extends State<_EditNameDialog> {
  final _field = GlobalKey<FormFieldState<String>>();
  bool _saving = false;
  String? _error;

  Future<void> _save() async {
    if (_saving || !_field.currentState!.validate()) return;
    final name = _field.currentState!.value!.trim();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.save(name);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = _accountError(error, 'Could not update your display name.');
      });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: AlertDialog(
      scrollable: true,
      title: const Text('Edit display name'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          TextFormField(
            key: _field,
            initialValue: widget.initialName,
            enabled: !_saving,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.done,
            decoration: const InputDecoration(labelText: 'Display name'),
            validator: (value) => value == null || value.trim().isEmpty
                ? 'Enter a display name.'
                : null,
            onFieldSubmitted: (_) => _save(),
          ),
          if (_saving) const LinearProgressIndicator(),
          if (_error case final error?) _AccountErrorMessage(error),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(_saving ? 'Saving…' : 'Save'),
        ),
      ],
    ),
  );
}

class _AccountErrorMessage extends StatelessWidget {
  const _AccountErrorMessage(this.message);

  final String message;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Text(message, style: const TextStyle(color: clay)),
  );
}

String _accountError(Object error, String summary) {
  final code = error is FirebaseAuthException ? error.code : null;
  final detail = switch (code) {
    'network-request-failed' => 'Check your connection and try again.',
    'too-many-requests' => 'Wait a moment and try again.',
    'session-changed' ||
    'user-token-expired' ||
    'requires-recent-login' => 'Sign in again and try again.',
    _ => 'Please try again.',
  };
  return '$summary $detail';
}
