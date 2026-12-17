import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_pantry/app.dart';
import 'package:smart_pantry/features/dashboard/dashboard_page.dart';
import 'package:smart_pantry/features/pantry/pantry.dart';
import 'package:smart_pantry/features/recipes/recipes.dart';
import 'package:smart_pantry/providers/firebase_providers.dart';
import 'package:smart_pantry/providers/shopping_providers.dart';

import 'support/pantry_test_harness.dart';

class _HomeUser extends FakeAuthUser {
  _HomeUser(super.uid);

  @override
  String get displayName => 'Test shopper';
}

class _HomeAuth extends FakeFirebaseAuth {
  _HomeAuth() : super(_HomeUser('a'));

  final changes = StreamController<User?>.broadcast();

  @override
  Stream<User?> authStateChanges() async* {
    yield user;
    yield* changes.stream;
  }

  @override
  Stream<User?> userChanges() => changes.stream;

  void switchTo(String uid) {
    user = _HomeUser(uid);
    changes.add(user);
  }
}

Finder get _home => find.byType(DashboardPage);
Finder get _addFood => find.widgetWithText(FilledButton, 'Add food');

DashboardPage _dashboard(WidgetTester tester) => tester.widget(_home);

ProviderContainer _providers(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(_home), listen: false);

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  late _HomeAuth auth;
  late MemoryPantryDocumentStore store;

  setUp(() {
    auth = _HomeAuth();
    store = MemoryPantryDocumentStore();
    addTearDown(auth.changes.close);
  });

  Future<void> mount(
    WidgetTester tester, {
    Size size = const Size(800, 1600),
    AsyncValue<List<RecipeMatch>> Function(Ref)? recommendations,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          firebaseAuthProvider.overrideWithValue(auth),
          pantryServiceProvider.overrideWithValue(
            PantryService.fromStore(auth: auth, store: store),
          ),
          shoppingUnpurchasedCountProvider.overrideWithValue(
            const AsyncData(2),
          ),
          if (recommendations != null)
            recipeMatchesProvider.overrideWith(recommendations),
        ],
        child: const SmartPantryApp(authenticationEnabled: true),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('Add Food fits narrow Home at double text size', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await mount(tester, size: const Size(320, 700));
    expect(find.text('Welcome back, Test!'), findsOneWidget);
    expect(tester.getSize(_addFood).height, greaterThanOrEqualTo(48));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Home opens Add Food directly and Back returns to Home', (
    tester,
  ) async {
    await mount(tester);
    await _tap(tester, _addFood);
    expect(find.byType(AddFoodScreen), findsOneWidget);
    expect(find.byType(PantryScreen), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(_home, findsOneWidget);
    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      0,
    );
    expect(store.documentsFor('a'), isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('saving from Home returns there and refreshes the live count', (
    tester,
  ) async {
    await mount(tester);
    expect(_dashboard(tester).pantryCount, 0);
    await _tap(tester, _addFood);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Food name'),
      'Yogurt',
    );
    await tester.enterText(find.widgetWithText(TextFormField, 'Quantity'), '2');
    await _tap(tester, find.text('Choose date'));
    await _tap(tester, find.text('OK'));
    await _tap(tester, find.text('Save item'));

    expect(find.byType(AddFoodScreen), findsNothing);
    expect(_dashboard(tester).pantryCount, 1);
    expect(_dashboard(tester).shoppingCount, 2);
    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      0,
    );
    expect(store.documentsFor('a').single.data['name'], 'Yogurt');
  });

  testWidgets('guest Home keeps starter recommendations and omits Add Food', (
    tester,
  ) async {
    await tester.pumpWidget(const SmartPantryApp());
    await tester.pumpAndSettle();
    expect(find.text('Demo data for this session'), findsOneWidget);
    expect(_addFood, findsNothing);
    expect(
      _dashboard(tester).recommendations.map((match) => match.recipe),
      unorderedEquals(starterRecipes),
    );
  });

  testWidgets('Home previews the top three full-catalog results in order', (
    tester,
  ) async {
    await mount(tester);
    final matches = _providers(tester).read(recipeMatchesProvider).requireValue;
    expect(matches, hasLength(24));
    expect(_dashboard(tester).recommendations, matches.take(3).toList());
    final featured = matches.first.recipe;
    expect(starterRecipes, isNot(contains(featured)));

    await _tap(tester, find.text('View featured recipe'));
    expect(find.widgetWithText(AppBar, 'Recipe'), findsOneWidget);
    expect(find.text(featured.title), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(_home, findsOneWidget);
  });

  testWidgets(
    'recommendation refresh hides stale results and retry can empty',
    (tester) async {
      final stale = RecipeMatch(starterRecipes.first, const [], 0);
      var response = Future.value([stale]);
      final results = FutureProvider<List<RecipeMatch>>((ref) => response);
      var retrySucceeds = false;
      await mount(
        tester,
        recommendations: (ref) =>
            retrySucceeds ? const AsyncData([]) : ref.watch(results),
      );
      expect(find.text('View featured recipe'), findsOneWidget);

      final refreshing = Completer<List<RecipeMatch>>();
      response = refreshing.future;
      _providers(tester).invalidate(results);
      await tester.pump();
      expect(find.text('Loading recipe recommendations…'), findsOneWidget);
      expect(find.text('View featured recipe'), findsNothing);
      expect(_dashboard(tester).recommendations, isEmpty);
      expect(_dashboard(tester).shoppingCount, 2);

      refreshing.completeError(StateError('offline'));
      await tester.pumpAndSettle();
      expect(
        find.text('Could not load recipe recommendations.'),
        findsOneWidget,
      );
      expect(find.text('View featured recipe'), findsNothing);
      expect(find.textContaining('No recipe matches yet'), findsNothing);

      retrySucceeds = true;
      await _tap(tester, find.text('Retry'));
      expect(find.textContaining('No recipe matches yet'), findsOneWidget);
      expect(find.text('View featured recipe'), findsNothing);
    },
  );

  testWidgets('account switch retires the Add Food route and old preview', (
    tester,
  ) async {
    final previous = RecipeMatch(starterRecipes.first, const [], 0);
    await mount(
      tester,
      recommendations: (ref) => ref.watch(authStateProvider).value?.uid == 'a'
          ? AsyncData([previous])
          : const AsyncData([]),
    );
    expect(_dashboard(tester).recommendations, [previous]);
    await _tap(tester, _addFood);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Food name'),
      'Unsaved draft',
    );

    auth.switchTo('b');
    await tester.pumpAndSettle();
    expect(find.byType(AddFoodScreen), findsNothing);
    expect(find.text('Unsaved draft'), findsNothing);
    expect(_dashboard(tester).recommendations, isEmpty);
    expect(_dashboard(tester).pantryCount, 0);
    expect(store.documentsFor('a'), isEmpty);
    expect(store.documentsFor('b'), isEmpty);
  });
}
