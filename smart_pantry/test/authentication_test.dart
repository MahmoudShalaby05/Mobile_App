import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_pantry/app.dart';
import 'package:smart_pantry/features/authentication/auth_actions.dart';
import 'package:smart_pantry/features/authentication/login_page.dart';
import 'package:smart_pantry/features/authentication/password_reset_page.dart';
import 'package:smart_pantry/features/authentication/signup_page.dart';
import 'package:smart_pantry/providers/firebase_providers.dart';
import 'package:smart_pantry/theme/pantry_theme.dart';

const _resetConfirmation =
    'If an account exists for that email, you’ll receive a password reset link.';

class _ResetAuth extends Fake implements FirebaseAuth {
  final requests = <String>[];
  String? failureCode;

  @override
  Stream<User?> authStateChanges() => Stream.value(null);

  @override
  Future<void> sendPasswordResetEmail({
    required String email,
    ActionCodeSettings? actionCodeSettings,
  }) async {
    requests.add(email);
    if (failureCode case final code?) {
      throw FirebaseAuthException(code: code, message: 'Private details');
    }
  }
}

Future<String?> _unusedLogin({
  required String email,
  required String password,
}) async => throw StateError('Invalid input must not reach login');

Future<String?> _unusedSignup({
  required String fullName,
  required String email,
  required String password,
}) async => throw StateError('Invalid input must not reach signup');

Finder _field(String label) => find.byWidgetPredicate(
  (widget) => widget is TextField && widget.decoration?.labelText == label,
);

Future<void> _show(WidgetTester tester, Widget page) async {
  await tester.pumpWidget(MaterialApp(theme: pantryTheme(), home: page));
}

Widget _login({
  LoginSubmission onLogin = _unusedLogin,
  SignupSubmission onSignup = _unusedSignup,
  PasswordResetSubmission? onPasswordReset,
}) => LoginPage(
  onLogin: onLogin,
  onSignup: onSignup,
  onPasswordReset:
      onPasswordReset ??
      (_) async => throw StateError('Unexpected password reset'),
);

Widget _signup({SignupSubmission onSignup = _unusedSignup}) =>
    SignupPage(onSignup: onSignup, onBackToLogin: () {});

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _fillSignup(
  WidgetTester tester, {
  String name = 'Ada Example',
  String email = 'ada@example.com',
  String password = 'pantry1',
  String confirmation = 'pantry1',
}) async {
  await tester.enterText(_field('Full name'), name);
  await tester.enterText(_field('Email'), email);
  await tester.enterText(_field('Password'), password);
  await tester.enterText(_field('Confirm password'), confirmation);
}

void main() {
  testWidgets('Login renders branding, credentials and signup navigation', (
    tester,
  ) async {
    await _show(tester, _login());

    expect(find.text('Smart Pantry'), findsOneWidget);
    expect(find.text('Welcome back'), findsOneWidget);
    expect(_field('Email'), findsOneWidget);
    expect(_field('Password'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Log in'), findsOneWidget);
    expect(find.widgetWithText(TextButton, 'Sign up'), findsOneWidget);
  });

  testWidgets('Signup renders registration fields and login navigation', (
    tester,
  ) async {
    await _show(tester, _signup());

    expect(find.text('Create your account'), findsOneWidget);
    expect(_field('Full name'), findsOneWidget);
    expect(_field('Email'), findsOneWidget);
    expect(_field('Password'), findsOneWidget);
    expect(_field('Confirm password'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Create account'), findsOneWidget);
    expect(find.widgetWithText(TextButton, 'Log in'), findsOneWidget);
  });

  testWidgets('Login requires an email and a password', (tester) async {
    await _show(tester, _login());
    await _tap(tester, find.widgetWithText(FilledButton, 'Log in'));

    expect(find.text('Enter your email address.'), findsOneWidget);
    expect(find.text('Enter your password.'), findsOneWidget);
    expect(find.text('Something went wrong. Please try again.'), findsNothing);
  });

  testWidgets('Signup requires all four fields', (tester) async {
    await _show(tester, _signup());
    await _tap(tester, find.widgetWithText(FilledButton, 'Create account'));

    expect(find.text('Enter your full name.'), findsOneWidget);
    expect(find.text('Enter your email address.'), findsOneWidget);
    expect(find.text('Enter your password.'), findsOneWidget);
    expect(find.text('Confirm your password.'), findsOneWidget);
    expect(find.text('Something went wrong. Please try again.'), findsNothing);
  });

  testWidgets('Login rejects a malformed email', (tester) async {
    await _show(tester, _login());
    await tester.enterText(_field('Email'), 'ada@');
    await tester.enterText(_field('Password'), 'pantry1');
    await _tap(tester, find.widgetWithText(FilledButton, 'Log in'));

    expect(find.text('Enter a valid email address.'), findsOneWidget);
    expect(find.text('Something went wrong. Please try again.'), findsNothing);
  });

  testWidgets('Signup rejects a malformed email and a short password', (
    tester,
  ) async {
    await _show(tester, _signup());
    await _fillSignup(
      tester,
      email: 'ada.example.com',
      password: 'short',
      confirmation: 'short',
    );
    await _tap(tester, find.widgetWithText(FilledButton, 'Create account'));

    expect(find.text('Enter a valid email address.'), findsOneWidget);
    expect(find.text('Use at least 6 characters.'), findsOneWidget);
    expect(find.text('Something went wrong. Please try again.'), findsNothing);
  });

  testWidgets('Signup requires matching passwords', (tester) async {
    await _show(tester, _signup());
    await _fillSignup(tester, confirmation: 'pantry2');
    await _tap(tester, find.widgetWithText(FilledButton, 'Create account'));

    expect(find.text('Passwords do not match.'), findsOneWidget);
    expect(find.text('Something went wrong. Please try again.'), findsNothing);
  });

  testWidgets('Password visibility controls act on their own fields', (
    tester,
  ) async {
    await _show(tester, _login());
    expect(tester.widget<TextField>(_field('Password')).obscureText, isTrue);
    await _tap(tester, find.byTooltip('Show password'));
    expect(tester.widget<TextField>(_field('Password')).obscureText, isFalse);
    await _tap(tester, find.byTooltip('Hide password'));
    expect(tester.widget<TextField>(_field('Password')).obscureText, isTrue);

    await _tap(tester, find.widgetWithText(TextButton, 'Sign up'));
    expect(
      tester.widget<TextField>(_field('Confirm password')).obscureText,
      isTrue,
    );
    await _tap(tester, find.byTooltip('Show password'));
    expect(tester.widget<TextField>(_field('Password')).obscureText, isFalse);
    expect(
      tester.widget<TextField>(_field('Confirm password')).obscureText,
      isTrue,
    );
    await _tap(tester, find.byTooltip('Show confirm password'));
    expect(
      tester.widget<TextField>(_field('Confirm password')).obscureText,
      isFalse,
    );
  });

  testWidgets('Signup returns to the same login form', (tester) async {
    await _show(tester, _login());
    await tester.enterText(_field('Email'), 'ada@example.com');
    await _tap(tester, find.widgetWithText(TextButton, 'Sign up'));
    expect(find.text('Create your account'), findsOneWidget);
    await _tap(tester, find.widgetWithText(TextButton, 'Log in'));

    expect(find.text('Welcome back'), findsOneWidget);
    expect(
      tester.widget<TextField>(_field('Email')).controller!.text,
      'ada@example.com',
    );
  });

  testWidgets('Keyboard submission calls login once and displays its error', (
    tester,
  ) async {
    final response = Completer<String?>();
    final submissions = <(String, String)>[];
    await _show(
      tester,
      _login(
        onLogin: ({required email, required password}) {
          submissions.add((email, password));
          return response.future;
        },
      ),
    );
    await tester.enterText(_field('Email'), ' ada@example.com ');
    await tester.enterText(_field('Password'), ' pantry1 ');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();

    expect(submissions, [('ada@example.com', ' pantry1 ')]);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );
    expect(
      tester
          .widget<TextButton>(find.widgetWithText(TextButton, 'Sign up'))
          .onPressed,
      isNull,
    );

    response.complete('Check your credentials and try again.');
    await tester.pumpAndSettle();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('Check your credentials and try again.'), findsOneWidget);
  });

  testWidgets('Valid six-character signup reaches the route callback', (
    tester,
  ) async {
    final submissions = <(String, String, String)>[];
    await _show(
      tester,
      _login(
        onSignup:
            ({required fullName, required email, required password}) async {
              submissions.add((fullName, email, password));
              return null;
            },
      ),
    );
    await _tap(tester, find.widgetWithText(TextButton, 'Sign up'));
    await _fillSignup(
      tester,
      name: ' Ada Example ',
      email: ' ada@example.com ',
      password: 'secret',
      confirmation: 'secret',
    );
    await _tap(tester, find.widgetWithText(FilledButton, 'Create account'));

    expect(submissions, [('Ada Example', 'ada@example.com', 'secret')]);
    expect(find.text('Create your account'), findsOneWidget);
  });

  testWidgets(
    'Recovery validates email, preserves Login, and cancels cleanly',
    (tester) async {
      final requests = <String>[];
      await _show(
        tester,
        _login(
          onPasswordReset: (email) async {
            requests.add(email);
            return null;
          },
        ),
      );
      await _tap(tester, find.text('Forgot password?'));
      await _tap(tester, find.text('Send reset link'));
      expect(find.text('Enter your email address.'), findsOneWidget);
      await tester.enterText(_field('Email'), 'malformed');
      await _tap(tester, find.text('Send reset link'));
      expect(find.text('Enter a valid email address.'), findsOneWidget);
      expect(requests, isEmpty);
      await _tap(tester, find.text('Cancel'));

      await tester.enterText(_field('Email'), ' ada@example.test ');
      await tester.enterText(_field('Password'), 'existing draft');
      await _tap(tester, find.text('Forgot password?'));
      expect(
        tester.widget<TextField>(_field('Email')).controller!.text,
        'ada@example.test',
      );
      await tester.enterText(_field('Email'), 'another@example.test');
      await _tap(tester, find.text('Cancel'));
      expect(
        tester.widget<TextField>(_field('Email')).controller!.text,
        ' ada@example.test ',
      );
      expect(
        tester.widget<TextField>(_field('Password')).controller!.text,
        'existing draft',
      );
      expect(requests, isEmpty);
    },
  );

  testWidgets(
    'Recovery submits once, blocks Back while pending, and confirms generically',
    (tester) async {
      final pending = Completer<String?>();
      final requests = <String>[];
      await _show(
        tester,
        _login(
          onPasswordReset: (email) {
            requests.add(email);
            return pending.future;
          },
        ),
      );
      await _tap(tester, find.text('Forgot password?'));
      await tester.enterText(_field('Email'), ' ada@example.test ');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(requests, ['ada@example.test']);
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
      expect(
        tester
            .widget<TextButton>(find.widgetWithText(TextButton, 'Cancel'))
            .onPressed,
        isNull,
      );
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(find.text('Sending reset link…'), findsOneWidget);
      expect(requests, ['ada@example.test']);

      pending.complete(null);
      await tester.pumpAndSettle();
      expect(find.text('Welcome back'), findsOneWidget);
      expect(find.text(_resetConfirmation), findsOneWidget);
      expect(find.textContaining('ada@example.test'), findsNothing);
    },
  );

  testWidgets(
    'Recovery uses the shared Firebase provider and hides unknown accounts',
    (tester) async {
      final auth = _ResetAuth();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [firebaseAuthProvider.overrideWithValue(auth)],
          child: const SmartPantryApp(authenticationEnabled: true),
        ),
      );
      await tester.pumpAndSettle();
      for (final code in ['user-not-found', 'user-disabled']) {
        auth.failureCode = code;
        await _tap(tester, find.text('Forgot password?'));
        await tester.enterText(_field('Email'), 'unknown@example.test');
        await _tap(tester, find.text('Send reset link'));
        expect(find.text(_resetConfirmation), findsOneWidget);
        expect(find.textContaining('Private details'), findsNothing);
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
      }
      expect(auth.requests, ['unknown@example.test', 'unknown@example.test']);
    },
  );

  testWidgets(
    'Recovery explains failures and permits retry with the same email',
    (tester) async {
      final auth = _ResetAuth()..failureCode = 'network-request-failed';
      await _show(
        tester,
        _login(onPasswordReset: (email) => requestPasswordReset(auth, email)),
      );
      await _tap(tester, find.text('Forgot password?'));
      await tester.enterText(_field('Email'), 'ada@example.test');
      await _tap(tester, find.text('Send reset link'));
      expect(find.text('Check your connection and try again.'), findsOneWidget);
      expect(find.textContaining('Private details'), findsNothing);
      expect(find.text(_resetConfirmation), findsNothing);

      auth.failureCode = 'too-many-requests';
      await _tap(tester, find.text('Send reset link'));
      expect(
        find.text('Too many reset requests. Wait a moment and try again.'),
        findsOneWidget,
      );
      expect(
        tester.widget<TextField>(_field('Email')).controller!.text,
        'ada@example.test',
      );

      auth.failureCode = null;
      await _tap(tester, find.text('Send reset link'));
      expect(find.text(_resetConfirmation), findsOneWidget);
      expect(auth.requests, List.filled(3, 'ada@example.test'));
    },
  );

  testWidgets('Narrow forms scroll with the keyboard and double text size', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final signups = <String>[];
    await _show(
      tester,
      _login(
        onSignup:
            ({required fullName, required email, required password}) async {
              signups.add(fullName);
              return null;
            },
      ),
    );
    await tester.showKeyboard(_field('Email'));
    tester.view.viewInsets = const FakeViewPadding(bottom: 240);
    await tester.pumpAndSettle();
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pumpAndSettle();
    final loginPassword = find.descendant(
      of: _field('Password'),
      matching: find.byType(EditableText),
    );
    expect(
      tester.widget<EditableText>(loginPassword).focusNode.hasFocus,
      isTrue,
    );

    await _tap(tester, find.text('Forgot password?'));
    await tester.showKeyboard(_field('Email'));
    await tester.pumpAndSettle();
    await _tap(tester, find.text('Cancel'));
    await _tap(tester, find.text('Sign up'));
    await tester.showKeyboard(_field('Full name'));
    await tester.pumpAndSettle();
    final entries = [
      ('Full name', 'Alexandria Cassandra Elizabeth Montgomery'),
      ('Email', 'averylongsignupaddress@example.test'),
      ('Password', 'secret1'),
      ('Confirm password', 'secret1'),
    ];
    for (final (index, (label, value)) in entries.indexed) {
      await tester.ensureVisible(_field(label));
      await tester.enterText(_field(label), value);
      await tester.pumpAndSettle();
      if (index + 1 < entries.length) {
        await tester.testTextInput.receiveAction(TextInputAction.next);
        await tester.pumpAndSettle();
        final next = find.descendant(
          of: _field(entries[index + 1].$1),
          matching: find.byType(EditableText),
        );
        expect(tester.widget<EditableText>(next).focusNode.hasFocus, isTrue);
      }
    }
    await _tap(tester, find.text('Create account'));
    expect(signups, ['Alexandria Cassandra Elizabeth Montgomery']);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'Signup keeps the draft after a connection failure and retries once',
    (tester) async {
      final requests = <String>[];
      final failure = Completer<String?>();
      await _show(
        tester,
        _signup(
          onSignup: ({required fullName, required email, required password}) {
            requests.add(email);
            return requests.length == 1 ? failure.future : Future.value(null);
          },
        ),
      );
      await _fillSignup(tester);
      final action = find.text('Create account');
      await tester.ensureVisible(action);
      await tester.tap(action);
      await tester.pump();
      final busy = find.widgetWithText(FilledButton, 'Creating account…');
      expect(tester.widget<FilledButton>(busy).onPressed, isNull);
      failure.complete('Check your connection and try again.');
      await tester.pumpAndSettle();
      expect(find.text('Check your connection and try again.'), findsOneWidget);
      expect(
        tester.widget<TextField>(_field('Email')).controller!.text,
        'ada@example.com',
      );
      await _tap(tester, action);
      expect(requests, ['ada@example.com', 'ada@example.com']);
    },
  );
}
