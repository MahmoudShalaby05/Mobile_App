import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_pantry/app.dart';
import 'package:smart_pantry/features/authentication/auth_actions.dart';
import 'package:smart_pantry/features/authentication/change_password_dialog.dart';
import 'package:smart_pantry/features/authentication/password_requirements.dart';
import 'package:smart_pantry/providers/firebase_providers.dart';
import 'package:smart_pantry/theme/pantry_theme.dart';

const _old = 'test-old-password';
const _replacement = 'test replacement mango 24';

class _Credential extends Fake implements UserCredential {
  _Credential(this.user);

  @override
  final User user;
}

class _User extends Fake implements User {
  _User(this.uid, this.email);

  @override
  final String uid;
  @override
  final String email;
  @override
  String get displayName => 'Demo Profile';

  Completer<void>? pendingReauthentication;
  FirebaseAuthException? reauthError;
  FirebaseAuthException? updateError;
  final calls = <String>[];
  String _password = _old;

  @override
  Future<UserCredential> reauthenticateWithCredential(
    AuthCredential credential,
  ) async {
    calls.add('reauthenticate');
    final emailCredential = credential as EmailAuthCredential;
    expect(emailCredential.email, email);
    if (reauthError case final error?) throw error;
    if (emailCredential.password != _password) {
      throw FirebaseAuthException(code: 'wrong-password', message: 'private');
    }
    await pendingReauthentication?.future;
    return _Credential(this);
  }

  @override
  Future<void> updatePassword(String newPassword) async {
    calls.add('update');
    if (updateError case final error?) throw error;
    _password = newPassword;
  }
}

class _Auth extends Fake implements FirebaseAuth {
  _Auth(this.currentUser);

  @override
  User? currentUser;
  final sessions = StreamController<User?>.broadcast();
  final profiles = StreamController<User?>.broadcast();
  int signOuts = 0;

  @override
  Stream<User?> authStateChanges() async* {
    yield currentUser;
    yield* sessions.stream;
  }

  @override
  Stream<User?> userChanges() async* {
    yield currentUser;
    yield* profiles.stream;
  }

  void replaceSession(User user) {
    currentUser = user;
    sessions.add(user);
    profiles.add(user);
  }

  @override
  Future<void> signOut() async {
    signOuts++;
    currentUser = null;
    sessions.add(null);
    profiles.add(null);
  }
}

_Auth _makeAuth(_User user) {
  final auth = _Auth(user);
  addTearDown(auth.sessions.close);
  addTearDown(auth.profiles.close);
  return auth;
}

Finder _field(String label) => find.byWidgetPredicate(
  (widget) => widget is TextField && widget.decoration?.labelText == label,
);

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _enter(WidgetTester tester, String label, String value) async {
  final field = _field(label);
  await tester.ensureVisible(field);
  await tester.enterText(field, value);
  await tester.pumpAndSettle();
}

Future<void> _mountAccount(WidgetTester tester, _Auth auth) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [firebaseAuthProvider.overrideWithValue(auth)],
      child: const SmartPantryApp(authenticationEnabled: true),
    ),
  );
  await tester.pumpAndSettle();
  await _tap(tester, find.byTooltip('Account'));
}

Future<void> _fillPassword(WidgetTester tester, {String current = _old}) async {
  await _enter(tester, 'Current password', current);
  await _enter(tester, 'New password', _replacement);
  await _enter(tester, 'Confirm new password', _replacement);
}

void main() {
  testWidgets('Signup separates requirements from live strength estimates', (
    tester,
  ) async {
    final auth = _makeAuth(_User('owner', 'owner@example.test'));
    auth.currentUser = null;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [firebaseAuthProvider.overrideWithValue(auth)],
        child: const SmartPantryApp(authenticationEnabled: true),
      ),
    );
    await tester.pumpAndSettle();
    await _tap(tester, find.text('Sign up'));
    expect(find.text('Required: at least 6 characters.'), findsOneWidget);
    expect(find.textContaining('Recommended: use 12'), findsOneWidget);
    for (final (value, strength) in [
      ('short', 'Weak'),
      ('secret', 'Fair'),
      ('aaaaaaaaaaaa', 'Weak'),
      (_replacement, 'Strong'),
    ]) {
      await _enter(tester, 'Password', value);
      expect(
        find.text('Password strength estimate: $strength'),
        findsOneWidget,
      );
    }
    expect(validateNewPassword('secret'), isNull);
    expect(validateNewPassword('short'), 'Use at least 6 characters.');
  });

  testWidgets('Password dialog validates and clears drafts on narrow screens', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.view.viewInsets = const FakeViewPadding(bottom: 220);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    var requests = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: pantryTheme(),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              child: const Text('Open'),
              onPressed: () => showDialog<bool>(
                context: context,
                builder: (_) => ChangePasswordDialog(
                  onChange: (_, _) async {
                    requests++;
                    return null;
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await _tap(tester, find.text('Open'));
    await _tap(tester, find.text('Save password'));
    expect(find.text('Enter your current password.'), findsOneWidget);
    expect(find.text('Confirm your new password.'), findsOneWidget);

    await _enter(tester, 'Current password', _old);
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pumpAndSettle();
    final next = find.descendant(
      of: _field('New password'),
      matching: find.byType(EditableText),
    );
    expect(tester.widget<EditableText>(next).focusNode.hasFocus, isTrue);
    await _enter(tester, 'New password', _old);
    await _enter(tester, 'Confirm new password', 'different');
    await _tap(tester, find.text('Save password'));
    expect(
      find.text('Choose a password different from your current one.'),
      findsOneWidget,
    );
    expect(find.text('Passwords do not match.'), findsOneWidget);
    expect(requests, 0);

    await _tap(tester, find.byTooltip('Show new password'));
    expect(
      tester.widget<TextField>(_field('New password')).obscureText,
      isFalse,
    );
    expect(
      tester.widget<TextField>(_field('Current password')).obscureText,
      isTrue,
    );
    expect(
      tester.widget<TextField>(_field('Confirm new password')).obscureText,
      isTrue,
    );
    await _tap(tester, find.text('Cancel'));
    await _tap(tester, find.text('Open'));
    for (final label in [
      'Current password',
      'New password',
      'Confirm new password',
    ]) {
      final field = tester.widget<TextField>(_field(label));
      expect(field.controller!.text, isEmpty);
      expect(field.autofillHints, isNull);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('Account reauthenticates once and preserves UID on success', (
    tester,
  ) async {
    final user = _User('owner', 'owner@example.test');
    final auth = _makeAuth(user);
    await _mountAccount(tester, auth);
    expect(find.text('Personal information'), findsOneWidget);
    expect(find.text('Security'), findsOneWidget);
    expect(find.text('Account actions'), findsOneWidget);
    expect(find.text('owner@example.test'), findsOneWidget);
    expect(find.text('Change email'), findsNothing);
    await _tap(tester, find.text('Change password'));
    await _fillPassword(tester);
    user.pendingReauthentication = Completer();
    final save = find.text('Save password');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pump();
    expect(user.calls, ['reauthenticate']);
    final busy = find.widgetWithText(FilledButton, 'Saving…');
    expect(tester.widget<FilledButton>(busy).onPressed, isNull);
    expect(
      tester
          .widget<TextButton>(find.widgetWithText(TextButton, 'Cancel'))
          .onPressed,
      isNull,
    );
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.byType(ChangePasswordDialog), findsOneWidget);
    user.pendingReauthentication!.complete();
    await tester.pumpAndSettle();
    expect(user.calls, ['reauthenticate', 'update']);
    expect(find.text('Password changed.'), findsOneWidget);
    expect(auth.currentUser?.uid, 'owner');
    expect(auth.currentUser?.email, 'owner@example.test');
    expect(auth.signOuts, 0);
  });

  testWidgets(
    'Wrong current password and failed updates leave the dialog open',
    (tester) async {
      final user = _User('owner', 'owner@example.test');
      final auth = _makeAuth(user);
      await _mountAccount(tester, auth);
      await _tap(tester, find.text('Change password'));
      await _fillPassword(tester, current: 'incorrect');
      await _tap(tester, find.text('Save password'));
      expect(find.text('Your current password is incorrect.'), findsOneWidget);
      expect(user.calls, ['reauthenticate']);
      expect(find.textContaining('private'), findsNothing);

      await _enter(tester, 'Current password', _old);
      user.updateError = FirebaseAuthException(code: 'network-request-failed');
      await _tap(tester, find.text('Save password'));
      expect(find.text('Check your connection and try again.'), findsOneWidget);
      expect(user.calls, ['reauthenticate', 'reauthenticate', 'update']);
      expect(find.text('Password changed.'), findsNothing);

      user.updateError = FirebaseAuthException(code: 'requires-recent-login');
      await _tap(tester, find.text('Save password'));
      expect(
        find.text('Log in again to change your password.'),
        findsOneWidget,
      );
      expect(auth.signOuts, 0);
    },
  );

  testWidgets('Expired session returns to Login through the existing gate', (
    tester,
  ) async {
    final user = _User('owner', 'owner@example.test')
      ..updateError = FirebaseAuthException(code: 'user-token-expired');
    final auth = _makeAuth(user);
    await _mountAccount(tester, auth);
    await _tap(tester, find.text('Change password'));
    await _fillPassword(tester);
    await _tap(tester, find.text('Save password'));
    expect(auth.signOuts, 1);
    expect(find.text('Welcome back'), findsOneWidget);
    expect(find.text('Password changed.'), findsNothing);
    expect(find.byType(ChangePasswordDialog), findsNothing);
  });

  test(
    'Replacing the UID during reauthentication prevents either update',
    () async {
      final owner = _User('owner', 'owner@example.test')
        ..pendingReauthentication = Completer();
      final other = _User('other', 'other@example.test');
      final auth = _makeAuth(owner);
      final pending = changePassword(
        auth,
        uid: owner.uid,
        currentPassword: _old,
        newPassword: _replacement,
      );
      auth.replaceSession(other);
      owner.pendingReauthentication!.complete();
      expect(
        await pending,
        'Your session changed. Log in again to change your password.',
      );
      expect(owner.calls, ['reauthenticate']);
      expect(other.calls, isEmpty);
      expect(auth.currentUser?.uid, 'other');
    },
  );

  test('Firebase weak-password and rate-limit errors are readable', () async {
    final user = _User('owner', 'owner@example.test');
    final auth = _makeAuth(user);
    Future<String?> attempt() => changePassword(
      auth,
      uid: user.uid,
      currentPassword: _old,
      newPassword: _replacement,
    );
    user.updateError = FirebaseAuthException(code: 'weak-password');
    expect(
      await attempt(),
      'Choose a new password that meets the password requirements.',
    );
    user.reauthError = FirebaseAuthException(code: 'too-many-requests');
    expect(await attempt(), 'Too many attempts. Wait a moment and try again.');
    expect(auth.signOuts, 0);
  });
}
