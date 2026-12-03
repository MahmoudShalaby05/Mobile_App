import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_pantry/app.dart';
import 'package:smart_pantry/features/authentication/auth_actions.dart';
import 'package:smart_pantry/features/pantry/pantry.dart';
import 'package:smart_pantry/providers/firebase_providers.dart';
import 'package:smart_pantry/providers/shopping_providers.dart';

import 'support/pantry_test_harness.dart';

class _User extends Fake implements User {
  _User(this.uid, this.displayName, this.email);

  @override
  final String uid;
  @override
  final String displayName;
  @override
  final String email;
}

class _Auth extends Fake implements FirebaseAuth {
  final states = StreamController<User?>.broadcast();

  @override
  User? currentUser;

  @override
  Stream<User?> authStateChanges() => states.stream;

  @override
  Stream<User?> userChanges() => states.stream;

  @override
  Future<void> signOut() async {
    currentUser = null;
    states.add(null);
  }
}

Future<_Auth> _mountApp(WidgetTester tester) async {
  final auth = _Auth();
  addTearDown(auth.states.close);
  final store = MemoryPantryDocumentStore();
  await store.set('a', 'tomato', testFoodItem(name: 'Tomato').toMap());
  await store.set('b', 'milk', testFoodItem(name: 'Milk').toMap());
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        firebaseAuthProvider.overrideWithValue(auth),
        shoppingUnpurchasedCountProvider.overrideWithValue(const AsyncData(0)),
        pantryServiceProvider.overrideWithValue(
          PantryService.fromStore(auth: auth, store: store),
        ),
      ],
      child: const SmartPantryApp(authenticationEnabled: true),
    ),
  );
  return auth;
}

Future<void> _emit(WidgetTester tester, _Auth auth, User? user) async {
  auth.currentUser = user;
  auth.states.add(user);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Loading and auth stream errors never show protected pages', (
    tester,
  ) async {
    final auth = await _mountApp(tester);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);

    auth.states.addError(StateError('private failure details'));
    await tester.pumpAndSettle();
    expect(find.text('Could not load your account session.'), findsOneWidget);
    expect(find.textContaining('private'), findsNothing);
    expect(find.byType(NavigationBar), findsNothing);
    await tester.tap(find.text('Try again'));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await _emit(tester, auth, null);
    expect(find.text('Welcome back'), findsOneWidget);
  });

  testWidgets('Logout discards account details and the Android Back stack', (
    tester,
  ) async {
    final auth = await _mountApp(tester);
    await _emit(tester, auth, _User('a', 'Account A', 'a@example.test'));
    final pantryTab = find.descendant(
      of: find.byType(NavigationBar),
      matching: find.text('Pantry'),
    );
    await tester.tap(pantryTab);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Edit Tomato'), findsOneWidget);
    await tester.tap(find.byTooltip('Account'));
    await tester.pumpAndSettle();
    expect(find.text('Account A'), findsOneWidget);
    expect(find.text('a@example.test'), findsOneWidget);

    final logout = find.text('Log out');
    await tester.ensureVisible(logout);
    await tester.pumpAndSettle();
    await tester.tap(logout);
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Log out'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Welcome back'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Welcome back'), findsOneWidget);
    expect(find.text('a@example.test'), findsNothing);
    expect(find.byType(NavigationBar), findsNothing);

    await _emit(tester, auth, _User('a', 'Account A', 'a@example.test'));
    await tester.tap(pantryTab);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Edit Tomato'), findsOneWidget);
  });

  testWidgets('A UID change drops the previous route and mutable shell state', (
    tester,
  ) async {
    final auth = await _mountApp(tester);
    await _emit(tester, auth, _User('a', 'Account A', 'a@example.test'));
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Pantry'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byTooltip('Edit Tomato'), findsOneWidget);
    expect(find.byTooltip('Edit Milk'), findsNothing);

    await tester.tap(find.byTooltip('Account'));
    await tester.pumpAndSettle();
    await _emit(tester, auth, _User('b', 'Account B', 'b@example.test'));
    expect(find.text('a@example.test'), findsNothing);
    expect(find.text('Cook from your pantry'), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Pantry'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byTooltip('Edit Milk'), findsOneWidget);
    expect(find.byTooltip('Edit Tomato'), findsNothing);
  });

  test('Credential failures avoid account enumeration and raw errors', () {
    String message(String code) => authErrorMessage(
      FirebaseAuthException(code: code, message: 'private SDK message'),
    );
    expect(message('invalid-credential'), message('user-not-found'));
    expect(message('wrong-password'), message('user-disabled'));
    expect(message('network-request-failed'), contains('connection'));
    expect(message('too-many-requests'), contains('Too many'));
    expect(message('some-unknown-code'), isNot(contains('private')));
  });
  testWidgets(
    'Session connection failure explains retry without calling logout',
    (tester) async {
      final auth = await _mountApp(tester);
      final user = _User('a', 'Account A', 'a@example.test');
      await _emit(tester, auth, user);
      auth.states.addError(
        FirebaseAuthException(code: 'network-request-failed'),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(auth.currentUser, same(user));
      expect(find.text('Check your connection and try again.'), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);
      await tester.tap(find.text('Try again'));
      await tester.pump();
      await _emit(tester, auth, user);
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.text('Welcome back, Account!'), findsOneWidget);
    },
  );
}
