import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_pantry/app.dart';
import 'package:smart_pantry/demo_data.dart';
import 'package:smart_pantry/features/dashboard/dashboard_page.dart';
import 'package:smart_pantry/features/pantry/providers/pantry_provider.dart';
import 'package:smart_pantry/providers/firebase_providers.dart';
import 'package:smart_pantry/providers/shopping_providers.dart';

class _Profile extends Fake implements User {
  _Profile(this.uid, this.displayName);

  @override
  final String uid;

  @override
  final String? displayName;
}

class _Auth extends Fake implements FirebaseAuth {
  final sessions = StreamController<User?>.broadcast();
  final profiles = StreamController<User?>.broadcast();

  @override
  Stream<User?> authStateChanges() => sessions.stream;

  @override
  Stream<User?> userChanges() => profiles.stream;

  @override
  User? currentUser;

  void switchSession(User? user) {
    currentUser = user;
    sessions.add(user);
  }
}

void _layout(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Widget _dashboard(ValueChanged<int> open, {double scale = 1}) => MaterialApp(
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
    child: child!,
  ),
  home: Scaffold(
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: DashboardPage(
        pantryCount: 17,
        urgent: demoPantry().take(2).toList(),
        shoppingCount: 9,
        recommendations: const [],
        openRecipe: (_) {},
        open: open,
      ),
    ),
  ),
);

void main() {
  testWidgets('Greeting follows only the current authenticated profile', (
    tester,
  ) async {
    final auth = _Auth();
    addTearDown(auth.sessions.close);
    addTearDown(auth.profiles.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          firebaseAuthProvider.overrideWithValue(auth),
          pendingShoppingPurchasesProvider.overrideWithValue(
            const AsyncData([]),
          ),
          pantryItemsProvider.overrideWith((ref) => Stream.value(const [])),
          shoppingUnpurchasedCountProvider.overrideWithValue(
            const AsyncData(0),
          ),
        ],
        child: const SmartPantryApp(authenticationEnabled: true),
      ),
    );

    auth.switchSession(_Profile('a', '  Alex   Rivera  '));
    await tester.pumpAndSettle();
    expect(find.text('Welcome back, Alex!'), findsOneWidget);

    auth.profiles.add(_Profile('a', 'Morgan Rivera'));
    await tester.pumpAndSettle();
    expect(find.text('Welcome back, Morgan!'), findsOneWidget);

    auth.switchSession(_Profile('b', '  '));
    await tester.pumpAndSettle();
    auth.profiles.add(_Profile('a', 'Morgan Rivera'));
    await tester.pumpAndSettle();
    expect(find.text('Welcome to Smart Pantry!'), findsOneWidget);
    expect(find.text('Welcome back, Morgan!'), findsNothing);

    auth.profiles.add(_Profile('b', 'Taylor Lee'));
    await tester.pumpAndSettle();
    expect(find.text('Welcome back, Taylor!'), findsOneWidget);

    auth.switchSession(null);
    await tester.pumpAndSettle();
    expect(find.text('Welcome back'), findsOneWidget);
    expect(find.text('Welcome back, Taylor!'), findsNothing);
  });

  testWidgets('Dashboard cards show supplied counts and retain their actions', (
    tester,
  ) async {
    _layout(tester, const Size(360, 780));
    final semantics = tester.ensureSemantics();
    final destinations = <int>[];
    await tester.pumpWidget(_dashboard(destinations.add));
    await tester.pumpAndSettle();

    expect(find.text('Welcome to Smart Pantry!'), findsOneWidget);
    expect(find.text('Demo data for this session'), findsOneWidget);
    final cards = [
      for (final label in ['17 in pantry', '2 expiring soon', '9 to buy'])
        find.bySemanticsLabel(label),
    ];
    for (final card in cards) {
      expect(card, findsOneWidget);
    }
    final bounds = cards.map(tester.getRect).toList();
    expect(bounds[0].size, bounds[1].size);
    expect(bounds[0].size, bounds[2].size);
    expect(bounds[0].top, bounds[2].top);
    expect(bounds[0].left, lessThan(bounds[1].left));
    expect(bounds[1].left, lessThan(bounds[2].left));
    for (final card in cards) {
      await tester.tap(card);
    }
    expect(destinations, [1, 2, 3]);
    semantics.dispose();
  });

  testWidgets('Narrow dashboard stacks and fits cards at double text size', (
    tester,
  ) async {
    _layout(tester, const Size(320, 780));
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(_dashboard((_) {}, scale: 2));
    await tester.pumpAndSettle();

    final bounds = [
      for (final label in ['17 in pantry', '2 expiring soon', '9 to buy'])
        tester.getRect(find.bySemanticsLabel(label)),
    ];
    expect(bounds[0].width, bounds[2].width);
    expect(bounds[0].bottom, lessThan(bounds[1].top));
    expect(bounds[1].bottom, lessThan(bounds[2].top));
    for (final label in ['In pantry', 'Expiring soon', 'To buy']) {
      expect(find.text(label), findsOneWidget);
    }
    semantics.dispose();
  });
}
