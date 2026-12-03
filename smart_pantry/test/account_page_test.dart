import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_pantry/app.dart';
import 'package:smart_pantry/features/pantry/providers/pantry_provider.dart';
import 'package:smart_pantry/providers/firebase_providers.dart';
import 'package:smart_pantry/providers/shopping_providers.dart';

class _Profile extends Fake implements User {
  _Profile(this.auth, this.uid, this.displayName, this.email);

  final _Auth auth;
  @override
  final String uid;
  @override
  final String? displayName;
  @override
  final String? email;

  @override
  Future<void> updateDisplayName(String? name) async {
    auth.savedNames.add(name);
    await auth.saveResult?.future;
    if (auth.currentUser?.uid != uid) return;
    auth.currentUser = _Profile(auth, uid, name, email);
    auth.profiles.add(auth.currentUser);
  }
}

class _Auth extends Fake implements FirebaseAuth {
  final sessions = StreamController<User?>.broadcast();
  final profiles = StreamController<User?>.broadcast();
  final savedNames = <String?>[];
  Completer<void>? saveResult;
  Completer<void>? logoutResult;
  int logoutAttempts = 0;

  @override
  User? currentUser;

  void signIn(String uid, String? name, String email) {
    currentUser = _Profile(this, uid, name, email);
    sessions.add(currentUser);
    profiles.add(currentUser);
  }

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

  @override
  Future<void> signOut() async {
    logoutAttempts++;
    await logoutResult?.future;
    currentUser = null;
    sessions.add(null);
    profiles.add(null);
  }
}

Future<_Auth> _account(
  WidgetTester tester, {
  String? name = 'Alex Green',
  String email = 'alex@example.test',
}) async {
  final auth = _Auth()..signIn('a', name, email);
  addTearDown(auth.sessions.close);
  addTearDown(auth.profiles.close);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        firebaseAuthProvider.overrideWithValue(auth),
        pantryItemsProvider.overrideWith((ref) => Stream.value(const [])),
        shoppingUnpurchasedCountProvider.overrideWithValue(const AsyncData(0)),
      ],
      child: const SmartPantryApp(authenticationEnabled: true),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byTooltip('Account'));
  await tester.pumpAndSettle();
  return auth;
}

Future<void> _tapText(WidgetTester tester, String text) async {
  final target = find.text(text);
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Finder get _dialog => find.byType(AlertDialog);
Finder get _nameField =>
    find.descendant(of: _dialog, matching: find.byType(TextFormField));

void main() {
  testWidgets('Account shows profile, initials, email and app information', (
    tester,
  ) async {
    await _account(tester, name: '  Élodie   Green  ');
    expect(find.text('Account'), findsOneWidget);
    expect(find.text('ÉG'), findsOneWidget);
    expect(find.text('Élodie   Green'), findsOneWidget);
    expect(find.text('alex@example.test'), findsOneWidget);
    expect(find.text('Personal information'), findsOneWidget);
    expect(find.text('About Smart Pantry'), findsOneWidget);
    expect(find.byType(BackButton), findsOneWidget);
  });

  testWidgets('Unavailable deletion is hidden at large text sizes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final auth = await _account(tester);

    await tester.ensureVisible(find.text('Log out'));
    await tester.pumpAndSettle();
    expect(find.text('Account actions'), findsOneWidget);
    expect(find.textContaining('deletion'), findsNothing);
    expect(find.text('Delete account'), findsNothing);
    expect(find.text('Log out'), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    expect(auth.logoutAttempts, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('About shows build metadata, privacy information and licenses', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _account(tester);
    await _tapText(tester, 'Application information');
    const version = String.fromEnvironment('FLUTTER_BUILD_NAME');
    const build = String.fromEnvironment('FLUTTER_BUILD_NUMBER');
    final versionLabel = version.isEmpty
        ? 'Version unavailable'
        : 'Version $version${build.isEmpty ? '' : ' (build $build)'}';
    await tester.scrollUntilVisible(find.text(versionLabel), 150);
    await tester.pumpAndSettle();
    expect(find.text(versionLabel), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Misr International University'),
      150,
    );
    expect(find.text('CSC422 Mobile Programming'), findsOneWidget);
    expect(find.text('Misr International University'), findsOneWidget);

    await tester.scrollUntilVisible(find.text('Privacy information'), 150);
    await _tapText(tester, 'Privacy information');
    expect(find.text('Development-stage privacy information'), findsOneWidget);
    await tester.scrollUntilVisible(find.textContaining('their owner'), 150);
    expect(find.textContaining('their owner'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Password and account options'),
      150,
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining(
        'permanent account deletion are currently unavailable',
      ),
      findsOneWidget,
    );
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.text('Open-source licenses'), 150);
    await _tapText(tester, 'Open-source licenses');
    expect(find.byType(LicensePage), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Missing display name shows a person icon and can be set', (
    tester,
  ) async {
    final auth = await _account(tester, name: '  ');
    expect(find.text('Signed in'), findsOneWidget);
    final avatar = tester.widget<CircleAvatar>(find.byType(CircleAvatar));
    expect((avatar.child as Icon).icon, Icons.person_outline);
    await _tapText(tester, 'Edit display name');
    await tester.enterText(_nameField, '  ');
    await _tapText(tester, 'Save');
    expect(find.text('Enter a display name.'), findsOneWidget);
    expect(auth.savedNames, isEmpty);
    await tester.enterText(_nameField, 'New Name');
    await _tapText(tester, 'Save');
    expect(find.text('New Name'), findsOneWidget);
    expect(find.text('NN'), findsOneWidget);
  });

  testWidgets(
    'Edit opens with the current name and cancel discards the draft',
    (tester) async {
      final auth = await _account(tester);
      await _tapText(tester, 'Edit display name');
      EditableText input() => tester.widget(
        find.descendant(of: _nameField, matching: find.byType(EditableText)),
      );
      expect(input().controller.text, 'Alex Green');
      await tester.enterText(_nameField, 'Unstored Draft');
      await _tapText(tester, 'Cancel');
      expect(find.text('Alex Green'), findsOneWidget);
      expect(find.text('Unstored Draft'), findsNothing);
      expect(auth.savedNames, isEmpty);
    },
  );

  testWidgets(
    'One save updates Account and Home without changing the session',
    (tester) async {
      final auth = await _account(tester);
      auth.saveResult = Completer<void>();
      await _tapText(tester, 'Edit display name');
      await tester.enterText(_nameField, '  Morgan Rivera  ');
      await tester.tap(find.text('Save'));
      await tester.pump();
      expect(find.text('Saving…'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      final save = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Saving…'),
      );
      final cancel = tester.widget<TextButton>(
        find.widgetWithText(TextButton, 'Cancel'),
      );
      expect(save.onPressed, isNull);
      expect(cancel.onPressed, isNull);
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(_dialog, findsOneWidget);
      expect(auth.savedNames, ['Morgan Rivera']);
      auth.saveResult!.complete();
      await tester.pumpAndSettle();

      expect(find.text('Morgan Rivera'), findsOneWidget);
      expect(find.text('MR'), findsOneWidget);
      expect(find.text('Display name updated.'), findsOneWidget);
      expect(auth.currentUser?.uid, 'a');
      expect(auth.currentUser?.email, 'alex@example.test');
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('Welcome back, Morgan!'), findsOneWidget);
      await tester.tap(find.byTooltip('Account'));
      await tester.pumpAndSettle();
      expect(find.text('Morgan Rivera'), findsOneWidget);
    },
  );

  testWidgets('A failed save explains the problem and allows retry', (
    tester,
  ) async {
    final auth = await _account(tester);
    auth.saveResult = Completer<void>();
    await _tapText(tester, 'Edit display name');
    await tester.enterText(_nameField, 'Morgan Rivera');
    await tester.tap(find.text('Save'));
    await tester.pump();
    auth.saveResult!.completeError(
      FirebaseAuthException(code: 'network-request-failed', message: 'Private'),
    );
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Could not update your display name. Check your connection and try again.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('Private'), findsNothing);
    expect(auth.currentUser?.displayName, 'Alex Green');
    auth.saveResult = null;
    await _tapText(tester, 'Save');
    expect(find.text('Morgan Rivera'), findsOneWidget);
    expect(auth.savedNames, ['Morgan Rivera', 'Morgan Rivera']);
  });

  testWidgets('An edit in progress cannot leak into a replacement account', (
    tester,
  ) async {
    final auth = await _account(tester);
    auth.saveResult = Completer<void>();
    await _tapText(tester, 'Edit display name');
    await tester.enterText(_nameField, 'Previous User Edit');
    await tester.tap(find.text('Save'));
    await tester.pump();
    auth.signIn('b', 'Taylor Blue', 'taylor@example.test');
    await tester.pumpAndSettle();
    auth.saveResult!.complete();
    await tester.pumpAndSettle();
    expect(_dialog, findsNothing);
    expect(find.text('Welcome back, Taylor!'), findsOneWidget);
    expect(find.text('Display name updated.'), findsNothing);
    await tester.tap(find.byTooltip('Account'));
    await tester.pumpAndSettle();
    expect(find.text('Taylor Blue'), findsOneWidget);
    expect(find.text('taylor@example.test'), findsOneWidget);
    expect(find.text('alex@example.test'), findsNothing);
  });

  testWidgets('Logout can be canceled and failed logout keeps Account open', (
    tester,
  ) async {
    final auth = await _account(tester);
    await _tapText(tester, 'Log out');
    expect(find.text('Log out?'), findsOneWidget);
    await _tapText(tester, 'Cancel');
    expect(auth.logoutAttempts, 0);
    expect(find.text('Alex Green'), findsOneWidget);

    auth.logoutResult = Completer<void>();
    await _tapText(tester, 'Log out');
    await tester.tap(
      find.descendant(of: _dialog, matching: find.text('Log out')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Logging out…'), findsOneWidget);
    auth.logoutResult!.completeError(
      FirebaseAuthException(code: 'network-request-failed'),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('Could not log out. Check your connection and try again.'),
      findsOneWidget,
    );
    expect(find.text('Alex Green'), findsOneWidget);
    expect(auth.logoutAttempts, 1);
  });

  testWidgets('Long account details and dialogs fit at double text size', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    const name = 'AlexandriaCassandraElizabethMontgomery Winterbottom';
    const email = 'anextraordinarilylongemailaddress@longaccountdomain.example';
    await _account(tester, name: name, email: email);
    expect(find.text(name), findsOneWidget);
    expect(find.text(email), findsOneWidget);
    await _tapText(tester, 'Edit display name');
    await tester.showKeyboard(_nameField);
    await tester.pumpAndSettle();
    await _tapText(tester, 'Cancel');
    await _tapText(tester, 'Log out');
    await _tapText(tester, 'Cancel');
    expect(tester.takeException(), isNull);
  });
}
