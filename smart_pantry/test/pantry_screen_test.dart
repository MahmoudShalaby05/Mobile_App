import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_pantry/features/pantry/pantry.dart';
import 'package:smart_pantry/providers/firebase_providers.dart';
import 'package:smart_pantry/theme/pantry_theme.dart';

import 'support/pantry_test_harness.dart';

class _Auth extends Fake implements FirebaseAuth {
  _Auth(this._states, this.currentUser);

  final Stream<User?> _states;

  @override
  final User? currentUser;

  @override
  Stream<User?> authStateChanges() => _states;
}

Widget _app() {
  return MaterialApp(
    theme: pantryTheme(),
    home: const Scaffold(body: SingleChildScrollView(child: PantryScreen())),
  );
}

void main() {
  final milk = testFoodItem(id: '1', name: 'Milk', days: 5);
  final tomato = testFoodItem(
    id: '2',
    name: 'Tomato',
    category: 'Fruits',
    location: 'Freezer',
    days: 1,
  );

  testWidgets('shows a loading state', (tester) async {
    final pending = StreamController<List<FoodItem>>();
    addTearDown(pending.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          pantryItemsProvider.overrideWith((ref) => pending.stream),
        ],
        child: _app(),
      ),
    );
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });

  testWidgets('shows an error state', (tester) async {
    final pending = StreamController<List<FoodItem>>.broadcast();
    addTearDown(pending.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          pantryItemsProvider.overrideWith((ref) => pending.stream),
        ],
        child: _app(),
      ),
    );
    await tester.pump();
    pending.addError(const PantryException('Could not load pantry.'));
    await tester.pumpAndSettle();
    expect(find.text('Could not load pantry.'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
  });

  testWidgets('shows an empty pantry', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          pantryItemsProvider.overrideWith((ref) => Stream.value(const [])),
        ],
        child: _app(),
      ),
    );
    await tester.pump();
    expect(find.text('Your pantry is empty.'), findsOneWidget);
  });

  testWidgets('shows no-match copy for search', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          pantryItemsProvider.overrideWith((ref) => Stream.value([milk])),
        ],
        child: _app(),
      ),
    );
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pump();
    expect(find.text('No matching items.'), findsOneWidget);
  });

  testWidgets('filters, sorts and lists live items', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          pantryItemsProvider.overrideWith(
            (ref) => Stream.value([milk, tomato]),
          ),
        ],
        child: _app(),
      ),
    );
    await tester.pump();
    expect(find.text('Milk'), findsOneWidget);
    expect(find.text('Tomato'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilterChip, 'Fruits'));
    await tester.pump();
    expect(find.text('Tomato'), findsOneWidget);
    expect(find.text('Milk'), findsNothing);

    await tester.tap(find.widgetWithText(TextButton, 'Clear').first);
    await tester.pump();
    expect(find.text('Milk'), findsOneWidget);
  });

  testWidgets('asks before deleting an item', (tester) async {
    final store = MemoryPantryDocumentStore();
    final user = FakeAuthUser('user-a');
    final auth = FakeFirebaseAuth(user);
    final service = PantryService.fromStore(auth: auth, store: store);
    final saved = await service.addFoodItem(milk);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          firebaseAuthProvider.overrideWithValue(_Auth(Stream.value(user), user)),
          pantryServiceProvider.overrideWithValue(service),
          pantryItemsProvider.overrideWith((ref) => Stream.value([saved])),
        ],
        child: _app(),
      ),
    );
    await tester.pump();
    await tester.tap(find.byTooltip('Delete Milk'));
    await tester.pumpAndSettle();
    expect(find.text('Delete Milk?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(await service.getFoodItems(), isEmpty);
  });
}
