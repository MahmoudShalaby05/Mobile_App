import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_pantry/app.dart';
import 'package:smart_pantry/features/dashboard/dashboard_page.dart';
import 'package:smart_pantry/features/expiration/use_first_page.dart';
import 'package:smart_pantry/features/pantry/pantry.dart';
import 'package:smart_pantry/features/pantry/pantry_page.dart';
import 'package:smart_pantry/features/recipes/recipes.dart';
import 'package:smart_pantry/features/shopping/shopping_page.dart';
import 'package:smart_pantry/features/shopping/shopping_repository.dart';
import 'package:smart_pantry/features/pantry/pantry_page.dart' show PantryPage;
import 'package:smart_pantry/models/shopping_item.dart';
import 'package:smart_pantry/providers/firebase_providers.dart';
import 'package:smart_pantry/providers/shopping_providers.dart';

import 'support/pantry_test_harness.dart';
import 'support/shell_purchase_recovery_harness.dart';

class _User extends Fake implements User {
  _User(this.uid);

  @override
  final String uid;
  @override
  String? get displayName => null;
  @override
  String? get email => '$uid@example.test';
}

class _Auth extends Fake implements FirebaseAuth {
  final states = StreamController<User?>.broadcast();

  @override
  User? currentUser;

  @override
  Stream<User?> authStateChanges() => states.stream;
  @override
  Stream<User?> userChanges() => states.stream;
}

class _Store extends MemoryPantryDocumentStore {
  final failing = <String>{};
  final readOverrides = <String, List<PantryDocument>>{};
  bool failAdds = false;
  bool failReads = false;
  Completer<List<PantryDocument>>? pendingRead;

  /// Saves the next purchase but reports a failure, like an acknowledgement
  /// lost to a network interruption.
  bool loseNextAck = false;

  @override
  Future<String> add(String uid, Map<String, dynamic> data) async {
    if (failAdds) throw const PantryException('Pantry is offline.');
    return super.add(uid, data);
  }

  @override
  Future<PantryDocument> createIfAbsent(
    String uid,
    String id,
    Map<String, dynamic> data,
  ) async {
    if (failAdds) throw const PantryException('Pantry is offline.');
    final stored = await super.createIfAbsent(uid, id, data);
    if (loseNextAck) {
      loseNextAck = false;
      throw const PantryException('Pantry service is temporarily unavailable.');
    }
    return stored;
  }

  @override
  Future<List<PantryDocument>> list(String uid) async {
    if (failReads) throw const PantryException('Pantry is offline.');
    final read = pendingRead;
    if (read != null) return read.future;
    return readOverrides[uid] ?? super.list(uid);
  }

  @override
  Stream<List<PantryDocument>> watch(String uid) => failing.contains(uid)
      ? Stream.error(const PantryException('Pantry is offline.'))
      : super.watch(uid);
}

class _ShoppingRepository extends FakeShellPurchaseRepository {
  List<ShoppingItem> items = const [ShoppingItem('milk', 'Milk', 1.125, 'L')];
  bool failWrites = false;
  int handoffCount = 0;
  Completer<void>? pendingHandoff;
  List<Ingredient> missing = const [];
  final _changes = StreamController<void>.broadcast();

  ShoppingListSnapshot get _snapshot => ShoppingListSnapshot(
    items: items,
    isFromCache: false,
    hasPendingWrites: false,
  );

  @override
  Stream<ShoppingListSnapshot> watchItems(String uid) =>
      Stream.multi((listener) {
        listener.add(_snapshot);
        final changes = _changes.stream.listen((_) => listener.add(_snapshot));
        listener.onCancel = changes.cancel;
      });

  int _nextPurchase = 0;

  // Mirrors ShoppingRepository.setPurchased: a new purchase ID per check-off,
  // the stored one when already purchased, none once unchecked.
  @override
  Future<String?> setPurchased({
    required String uid,
    required String itemId,
    required bool isPurchased,
    void Function()? requireActiveSession,
  }) async {
    if (failWrites) throw StateError('offline');
    final current = items.singleWhere((item) => item.id == itemId);
    if (current.isPurchased == isPurchased) return current.purchaseId;
    final updated = current.copyWith(
      isPurchased: isPurchased,
      purchaseId: isPurchased ? 'evt-${_nextPurchase++}' : null,
    );
    items = [for (final item in items) item.id == itemId ? updated : item];
    _changes.add(null);
    if (isPurchased) recordCheckOff(uid, updated);
    return updated.purchaseId;
  }

  @override
  Future<void> addMissingIngredients({
    required String uid,
    required List<Ingredient> ingredients,
    void Function()? requireActiveSession,
  }) async {
    handoffCount++;
    await pendingHandoff?.future;
    requireActiveSession?.call();
    if (failWrites) throw StateError('offline');
    missing = ingredients;
  }
}

Finder _row(String name) => find.widgetWithText(CheckboxListTile, name);

DateTime _inDays(int days) {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day + days);
}

void main() {
  late _Auth auth;
  late _Store store;
  late _ShoppingRepository shopping;
  late Map<String, MemoryMealPlanRepository> planners;

  setUp(() {
    auth = _Auth();
    store = _Store();
    shopping = _ShoppingRepository();
    planners = {
      'a': MemoryMealPlanRepository(),
      'b': MemoryMealPlanRepository(),
    };
    for (final planner in planners.values) {
      addTearDown(planner.dispose);
    }
  });

  Future<void> mount(WidgetTester tester) async {
    addTearDown(auth.states.close);
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        // Keep error states settled instead of retrying on a timer.
        retry: (_, _) => null,
        overrides: [
          firebaseAuthProvider.overrideWithValue(auth),
          shoppingRepositoryProvider.overrideWithValue(shopping),
          pantryPurchaseTransferProvider.overrideWithValue(
            FakeShellPurchaseTransfer(
              service: PantryService.fromStore(auth: auth, store: store),
              store: store,
              shopping: shopping,
            ),
          ),
          for (final entry in planners.entries)
            mealPlanRepositoryProvider(entry.key)
                .overrideWithValue(entry.value),
          pantryServiceProvider.overrideWithValue(
            PantryService.fromStore(auth: auth, store: store),
          ),
        ],
        child: const SmartPantryApp(authenticationEnabled: true),
      ),
    );
  }

  Future<void> signIn(WidgetTester tester, String uid) async {
    auth.currentUser = _User(uid);
    auth.states.add(auth.currentUser);
    await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester, String tab) async {
    await tester.tap(
      find.descendant(of: find.byType(NavigationBar), matching: find.text(tab)),
    );
    await tester.pumpAndSettle();
  }

  Future<void> openRecipe(WidgetTester tester, String title) async {
    final page = tester.widget<RecipesPage>(find.byType(RecipesPage));
    page.onOpen(
      page.matches.singleWhere((match) => match.recipe.title == title),
    );
    await tester.pumpAndSettle();
  }

  Future<void> addMissing(WidgetTester tester) async {
    final action = find.text('Add missing to shopping list');
    await tester.ensureVisible(action);
    await tester.pumpAndSettle();
    await tester.tap(action);
    await tester.pumpAndSettle();
  }

  Future<void> openPlanner(WidgetTester tester) async {
    await open(tester, 'Recipes');
    await tester.tap(find.text('Weekly meal planner'));
    await tester.pumpAndSettle();
  }

  Future<void> save(String uid, String name, double quantity, String unit) =>
      store.set(
        uid,
        name,
        testFoodItem(name: name, quantity: quantity, unit: unit)
            .copyWith(
              expirationDate: DateTime.now().add(const Duration(days: 1)),
            )
            .toMap(),
      );

  Future<void> seedRiceBowlPantry() async {
    await save('a', 'Rice', 150, 'Grams');
    await save('a', 'Chickpeas', 200, 'Grams');
    await save('a', 'Lemon', 1, 'Pieces');
  }

  testWidgets('every tab uses the signed-in pantry, including form units', (
    tester,
  ) async {
    await save('a', 'Egg', 6, 'Pieces');
    await save('a', 'Spinach', 1, 'Kilograms');
    await save('a', 'Cheese', 200, 'Grams');
    await save('a', 'Milk', 1, 'Liters');
    await mount(tester);
    await signIn(tester, 'a');

    final home = tester.widget<DashboardPage>(find.byType(DashboardPage));
    expect(home.pantryCount, 4);
    expect(home.urgent, hasLength(4));

    await open(tester, 'Use first');
    expect(
      tester.widget<UseFirstPage>(find.byType(UseFirstPage)).items,
      hasLength(4),
    );

    await open(tester, 'Shopping');
    expect(
      tester.widget<ShoppingPage>(find.byType(ShoppingPage)).pantry,
      hasLength(4),
    );

    await open(tester, 'Recipes');
    expect(find.text('24 recipes'), findsOneWidget);
    expect(find.text('Ask Pantry Assistant'), findsOneWidget);
    final match = tester
        .widget<RecipesPage>(find.byType(RecipesPage))
        .matches
        .firstWhere((match) => match.recipe.title == 'Cheesy spinach scramble');
    expect(match.shortfalls, isEmpty);

    await open(tester, 'Pantry');
    expect(find.byType(PantryScreen), findsOneWidget);
    expect(find.byType(PantryPage), findsNothing);
    await tester.tap(find.byTooltip('Delete Egg'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    await open(tester, 'Home');
    expect(
      tester.widget<DashboardPage>(find.byType(DashboardPage)).pantryCount,
      3,
    );
  });

  testWidgets('Home shows Pantry failure and retries without hiding Shopping', (
    tester,
  ) async {
    store.failing.add('a');
    await save('a', 'Egg', 6, 'Pieces');
    await mount(tester);
    await signIn(tester, 'a');
    expect(find.text('Pantry is offline.'), findsOneWidget);
    final home = tester.widget<DashboardPage>(find.byType(DashboardPage));
    expect(home.pantryCount, isNull);
    expect(home.shoppingCount, 1);
    expect(find.text('Your pantry is empty.'), findsNothing);

    store.failing.clear();
    await tester.tap(
      find.descendant(
        of: find.widgetWithText(DashboardSectionStatus, 'Pantry is offline.'),
        matching: find.text('Retry'),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester.widget<DashboardPage>(find.byType(DashboardPage)).pantryCount,
      1,
    );
  });

  testWidgets('a failed load never shows the previous account pantry', (
    tester,
  ) async {
    await save('a', 'Egg', 6, 'Pieces');
    store.failing.add('b');
    await mount(tester);
    await signIn(tester, 'a');
    await open(tester, 'Pantry');
    expect(find.text('Egg'), findsOneWidget);

    await signIn(tester, 'b');
    expect(find.text('Pantry is offline.'), findsOneWidget);
    final home = tester.widget<DashboardPage>(find.byType(DashboardPage));
    expect(home.pantryCount, isNull);
    expect(home.urgent, isEmpty);
    expect(home.recommendations, isEmpty);
    await open(tester, 'Pantry');
    expect(find.text('Pantry is offline.'), findsOneWidget);
    expect(find.text('Egg'), findsNothing);
  });

  testWidgets('checking and confirming a shopping item saves it to Pantry', (
    tester,
  ) async {
    await mount(tester);
    await signIn(tester, 'a');
    expect(
      tester.widget<DashboardPage>(find.byType(DashboardPage)).shoppingCount,
      1,
    );
    await open(tester, 'Shopping');
    await tester.tap(_row('Milk'));
    await tester.pumpAndSettle();

    // No redirect or automatic import: the list stays on screen.
    expect(find.byType(ShoppingPage), findsOneWidget);
    expect(find.byType(EditFoodScreen), findsNothing);
    expect(tester.widget<CheckboxListTile>(_row('Milk')).value, isTrue);
    expect(store.documentsFor('a'), isEmpty);
    await openPurchaseRecovery(tester);
    await openPurchaseReview(tester);
    await confirmPurchaseReview(tester);
    final saved = FoodItem.fromMap(
      store.documentsFor('a').single.data,
      id: 'milk',
    );
    expect(saved.name, 'Milk');
    expect(saved.quantity, 1.125);
    expect(saved.unit, 'Liters');
    expect(saved.category, defaultPurchaseCategory);
    expect(saved.storageLocation, defaultPurchaseStorageLocation);
    expect(saved.expirationDate, _inDays(7));
    expect(find.text('Added to Pantry.'), findsOneWidget);

    // Edit from the confirmed result corrects the guessed details.
    await tester.tap(find.text('Edit Pantry batch'));
    await tester.pumpAndSettle();
    expect(find.byType(EditFoodScreen), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    await open(tester, 'Pantry');
    expect(find.byTooltip('Edit Milk'), findsOneWidget);

    // Unchecking only changes the shopping list.
    await open(tester, 'Shopping');
    await tester.tap(_row('Milk'));
    await tester.pumpAndSettle();
    expect(tester.widget<CheckboxListTile>(_row('Milk')).value, isFalse);
    expect(store.documentsFor('a'), hasLength(1));
  });

  testWidgets('a repeat purchase reuses the earlier batch details', (
    tester,
  ) async {
    await store.set(
      'a',
      'old-milk',
      testFoodItem(
        name: 'milk ',
        category: 'Dairy',
        location: 'Freezer',
      ).copyWith(dateAdded: _inDays(-10), expirationDate: _inDays(-5)).toMap(),
    );
    await mount(tester);
    await signIn(tester, 'a');
    await open(tester, 'Shopping');
    await tester.tap(_row('Milk'));
    await tester.pumpAndSettle();

    await recoverCheckedOffPurchase(tester);
    final added = store
        .documentsFor('a')
        .where((doc) => doc.id != 'old-milk')
        .map((doc) => FoodItem.fromMap(doc.data, id: doc.id))
        .single;
    expect(added.category, 'Dairy');
    expect(added.storageLocation, 'Freezer');
    expect(added.expirationDate, _inDays(5));
  });

  testWidgets('a failed pantry save is reported and keeps the check', (
    tester,
  ) async {
    store.failAdds = true;
    await mount(tester);
    await signIn(tester, 'a');
    await open(tester, 'Shopping');
    await tester.tap(_row('Milk'));
    await tester.pumpAndSettle();
    expect(tester.widget<CheckboxListTile>(_row('Milk')).value, isTrue);
    await openPurchaseRecovery(tester);
    await openPurchaseReview(tester);
    await confirmPurchaseReview(tester);
    expect(store.documentsFor('a'), isEmpty);
    expect(find.text('Pantry is offline.'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
  });

  testWidgets('a lost pantry acknowledgement retries without a duplicate', (
    tester,
  ) async {
    store.loseNextAck = true;
    await mount(tester);
    await signIn(tester, 'a');
    await open(tester, 'Shopping');
    await tester.tap(_row('Milk'));
    await tester.pumpAndSettle();

    await openPurchaseRecovery(tester);
    await openPurchaseReview(tester);
    await confirmPurchaseReview(tester);
    // The server recheck finds the committed event after its acknowledgement was lost.
    expect(store.documentsFor('a').single.id, 'purchase_evt-0');
    expect(find.text('Pantry transfer confirmed.'), findsOneWidget);
    expect(find.text('Retry'), findsNothing);
    expect(store.documentsFor('a'), hasLength(1));

    // Retrying again, e.g. from a stale message, still adds nothing.
    final service = PantryService.fromStore(auth: auth, store: store);
    await service.addPurchasedFoodItem(
      testFoodItem(name: 'Milk'),
      purchaseId: 'evt-0',
    );
    expect(store.documentsFor('a'), hasLength(1));
  });

  testWidgets('retry adds a purchase whose pantry save failed', (tester) async {
    store.failAdds = true;
    await mount(tester);
    await signIn(tester, 'a');
    await open(tester, 'Shopping');
    await tester.tap(_row('Milk'));
    await tester.pumpAndSettle();
    expect(store.documentsFor('a'), isEmpty);

    await openPurchaseRecovery(tester);
    await openPurchaseReview(tester);
    await confirmPurchaseReview(tester);
    expect(store.documentsFor('a'), isEmpty);
    store.failAdds = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(store.documentsFor('a').single.id, 'purchase_evt-0');
  });

  testWidgets('buying the same item again adds a second batch', (tester) async {
    await mount(tester);
    await signIn(tester, 'a');
    await open(tester, 'Shopping');
    for (var tap = 0; tap < 3; tap++) {
      await tester.tap(_row('Milk')); // check, uncheck, check
      await tester.pumpAndSettle();
      if (tap.isEven) await recoverCheckedOffPurchase(tester);
    }
    expect(
      store.documentsFor('a').map((doc) => doc.id),
      unorderedEquals(['purchase_evt-0', 'purchase_evt-1']),
    );
  });

  testWidgets('failing to check off adds nothing', (tester) async {
    await mount(tester);
    await signIn(tester, 'a');
    await open(tester, 'Shopping');
    shopping.failWrites = true;
    await tester.tap(_row('Milk'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Could not update the shopping item'),
      findsOneWidget,
    );
    expect(tester.widget<CheckboxListTile>(_row('Milk')).value, isFalse);
    expect(store.documentsFor('a'), isEmpty);
  });

  testWidgets('recipe shopping failures keep details open and retry succeeds', (
    tester,
  ) async {
    await mount(tester);
    await signIn(tester, 'a');
    await open(tester, 'Recipes');
    await openRecipe(tester, 'Spinach & chickpea rice bowl');
    expect(find.text('1 piece'), findsWidgets);
    expect(find.text('1 pieces'), findsNothing);

    shopping.failWrites = true;
    await addMissing(tester);
    expect(
      find.textContaining('Could not add the ingredients'),
      findsOneWidget,
    );
    expect(find.text('Add missing to shopping list'), findsOneWidget);
    expect(find.byType(ShoppingPage), findsNothing);

    shopping.failWrites = false;
    await addMissing(tester);
    expect(shopping.missing.map((ingredient) => ingredient.name), [
      'Rice',
      'Spinach',
      'Chickpeas',
      'Lemon',
    ]);
    expect(shopping.missing.last.unit, 'pieces');
    expect(find.byType(ShoppingPage), findsOneWidget);
  });

  testWidgets('dashboard recipe details use the same retryable handoff', (
    tester,
  ) async {
    await mount(tester);
    await signIn(tester, 'a');
    final dashboard = tester.widget<DashboardPage>(find.byType(DashboardPage));
    dashboard.openRecipe(dashboard.recommendations.first);
    await tester.pumpAndSettle();

    shopping.failWrites = true;
    await addMissing(tester);
    expect(
      find.textContaining('Could not add the ingredients'),
      findsOneWidget,
    );
    expect(find.text('Add missing to shopping list'), findsOneWidget);
    shopping.failWrites = false;
    await addMissing(tester);
    expect(find.byType(ShoppingPage), findsOneWidget);
  });

  testWidgets('open recipe reflects replenishment and subsequent stock loss', (
    tester,
  ) async {
    await seedRiceBowlPantry();
    await mount(tester);
    await signIn(tester, 'a');
    await open(tester, 'Recipes');
    await openRecipe(tester, 'Spinach & chickpea rice bowl');
    expect(find.text('Still needed'), findsOneWidget);

    await save('a', 'Spinach', 80, 'Grams');
    await tester.pumpAndSettle();
    expect(find.text('Ready to cook'), findsOneWidget);
    expect(find.text('Still needed'), findsNothing);
    expect(find.text('Add missing to shopping list'), findsNothing);
    expect(shopping.handoffCount, 0);

    final spinach = store
        .documentsFor('a')
        .singleWhere((document) => document.id == 'Spinach');
    await store.set('a', 'Spinach', {
      ...spinach.data,
      'expirationDate': _inDays(-1),
    });
    await tester.pumpAndSettle();
    expect(find.text('Ready to cook'), findsNothing);
    expect(find.text('Still needed'), findsOneWidget);
    expect(find.text('80 g'), findsNWidgets(2));
  });

  testWidgets('open dashboard recipe sends only the remaining quantity', (
    tester,
  ) async {
    await seedRiceBowlPantry();
    await mount(tester);
    await signIn(tester, 'a');
    final dashboard = tester.widget<DashboardPage>(find.byType(DashboardPage));
    dashboard.openRecipe(
      dashboard.recommendations.singleWhere(
        (match) => match.recipe.title == 'Spinach & chickpea rice bowl',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('80 g'), findsNWidgets(2));

    await save('a', 'Spinach', 0.03, 'Kilograms');
    await tester.pumpAndSettle();
    expect(find.text('80 g'), findsOneWidget);
    expect(find.text('50 g'), findsOneWidget);
    await addMissing(tester);
    expect(shopping.handoffCount, 1);
    expect(shopping.missing.single.name, 'Spinach');
    expect(shopping.missing.single.quantity, closeTo(50, 0.000001));
    expect(shopping.missing.single.unit, 'g');
  });

  testWidgets('submission checks newer stock even before the stream updates', (
    tester,
  ) async {
    await seedRiceBowlPantry();
    await mount(tester);
    await signIn(tester, 'a');
    await open(tester, 'Recipes');
    await openRecipe(tester, 'Spinach & chickpea rice bowl');

    store.readOverrides['a'] = [
      ...store.documentsFor('a'),
      PantryDocument(
        id: 'spinach-from-other-client',
        data: testFoodItem(
          name: 'Spinach',
          quantity: 80,
          unit: 'Grams',
        ).copyWith(expirationDate: _inDays(1)).toMap(),
      ),
    ];
    await addMissing(tester);
    expect(shopping.handoffCount, 0);
    expect(find.byType(ShoppingPage), findsNothing);
    expect(
      find.text('You already have all the ingredients for this recipe.'),
      findsOneWidget,
    );
  });

  testWidgets('recipe submission blocks a failed Pantry check and can retry', (
    tester,
  ) async {
    await seedRiceBowlPantry();
    await mount(tester);
    await signIn(tester, 'a');
    await open(tester, 'Recipes');
    await openRecipe(tester, 'Spinach & chickpea rice bowl');

    store.failReads = true;
    await addMissing(tester);
    expect(shopping.handoffCount, 0);
    expect(
      find.text('Could not check your pantry. Please try again.'),
      findsOneWidget,
    );
    expect(find.text('Add missing to shopping list'), findsOneWidget);

    store.failReads = false;
    await addMissing(tester);
    expect(shopping.handoffCount, 1);
    expect(shopping.missing.single.quantity, 80);
    expect(find.byType(ShoppingPage), findsOneWidget);
  });

  testWidgets(
    'a Pantry check that finishes after switching accounts cannot add items',
    (tester) async {
      await seedRiceBowlPantry();
      await mount(tester);
      await signIn(tester, 'a');
      await open(tester, 'Recipes');
      await openRecipe(tester, 'Spinach & chickpea rice bowl');
      final pending = Completer<List<PantryDocument>>();
      store.pendingRead = pending;
      await addMissing(tester);
      expect(find.text('Adding ingredients…'), findsOneWidget);

      await signIn(tester, 'b');
      pending.complete(store.documentsFor('a'));
      await tester.pumpAndSettle();
      expect(find.byType(DashboardPage), findsOneWidget);
      expect(find.byType(ShoppingPage), findsNothing);
      expect(shopping.handoffCount, 0);
    },
  );

  testWidgets('an old recipe request cannot navigate the next account', (
    tester,
  ) async {
    await mount(tester);
    await signIn(tester, 'a');
    await open(tester, 'Recipes');
    await openRecipe(tester, 'Spinach & chickpea rice bowl');
    final pending = Completer<void>();
    shopping.pendingHandoff = pending;
    await addMissing(tester);
    expect(find.text('Adding ingredients…'), findsOneWidget);

    await signIn(tester, 'b');
    pending.complete();
    await tester.pumpAndSettle();
    expect(find.byType(DashboardPage), findsOneWidget);
    expect(find.byType(ShoppingPage), findsNothing);
    expect(shopping.missing, isEmpty);
  });

  testWidgets(
    'the planner loads only the active account and restores it on return',
    (tester) async {
      await mount(tester);
      await signIn(tester, 'a');
      await openPlanner(tester);
      await tester.tap(find.text('Add a meal').first);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Cheesy spinach scramble');
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(ListTile, 'Cheesy spinach scramble'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Cheesy spinach scramble'), findsOneWidget);

      await signIn(tester, 'b');
      await openPlanner(tester);
      expect(find.text('Add a meal'), findsNWidgets(7));
      expect(find.text('Cheesy spinach scramble'), findsNothing);
      await signIn(tester, 'a');
      await openPlanner(tester);
      expect(find.text('Cheesy spinach scramble'), findsOneWidget);
    },
  );

  testWidgets(
    'recipes and assistant use ingredients added by a shopping purchase',
    (tester) async {
      await save('a', 'Egg', 6, 'Pieces');
      await save('a', 'Spinach', 100, 'Grams');
      await save('a', 'Cheese', 100, 'Grams');
      await mount(tester);
      await signIn(tester, 'a');
      await open(tester, 'Recipes');
      final ready = find.widgetWithText(FilterChip, 'Ready to cook');
      await tester.tap(ready);
      await tester.pumpAndSettle();
      expect(find.text('Cheesy spinach scramble'), findsNothing);

      await open(tester, 'Shopping');
      await tester.tap(_row('Milk'));
      await tester.pumpAndSettle();
      await recoverCheckedOffPurchase(tester);
      await open(tester, 'Recipes');
      await tester.tap(ready);
      await tester.pumpAndSettle();
      expect(find.text('Cheesy spinach scramble'), findsOneWidget);

      await tester.tap(find.text('Ask Pantry Assistant'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('What can I make with spinach?'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('You have all the listed ingredients'),
        findsOneWidget,
      );
    },
  );

  testWidgets('guests add checked items to the demo pantry', (tester) async {
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const ProviderScope(child: SmartPantryApp()));
    await open(tester, 'Shopping');
    await tester.tap(_row('Lemon'));
    await tester.pumpAndSettle();
    expect(find.byType(ShoppingPage), findsOneWidget);
    expect(tester.widget<CheckboxListTile>(_row('Lemon')).value, isTrue);
    expect(find.text('Added Lemon to your pantry.'), findsOneWidget);
    await open(tester, 'Pantry');
    expect(find.byTooltip('Mark Lemon as used'), findsOneWidget);
  });

  testWidgets('guest mode keeps the demo pantry', (tester) async {
    await tester.pumpWidget(const SmartPantryApp());
    await open(tester, 'Pantry');
    expect(find.byType(PantryPage), findsOneWidget);
    expect(find.byType(PantryScreen), findsNothing);
    expect(find.byTooltip('Mark Tomato as used'), findsOneWidget);
  });

  testWidgets(
    'guest plans survive tab changes and stay out of a signed-in shell',
    (tester) async {
      tester.view.physicalSize = const Size(800, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const SmartPantryApp());
      await openPlanner(tester);
      await tester.tap(find.text('Add a meal').first);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Cheesy spinach scramble');
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(ListTile, 'Cheesy spinach scramble'),
      );
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      await open(tester, 'Home');
      await openPlanner(tester);
      expect(find.text('Cheesy spinach scramble'), findsOneWidget);

      await mount(tester);
      await signIn(tester, 'a');
      await openPlanner(tester);
      expect(find.text('Add a meal'), findsNWidgets(7));
      expect(find.text('Cheesy spinach scramble'), findsNothing);
    },
  );
}
