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
import 'package:smart_pantry/features/recipes/recipes_page.dart';
import 'package:smart_pantry/features/recipes/recipe.dart';
import 'package:smart_pantry/features/shopping/shopping_page.dart';
import 'package:smart_pantry/features/shopping/shopping_repository.dart';
import 'package:smart_pantry/features/pantry/pantry_page.dart' show PantryPage;
import 'package:smart_pantry/models/shopping_item.dart';
import 'package:smart_pantry/providers/firebase_providers.dart';
import 'package:smart_pantry/providers/shopping_providers.dart';

import 'support/pantry_test_harness.dart';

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
  bool failAdds = false;

  @override
  Future<String> add(String uid, Map<String, dynamic> data) async {
    if (failAdds) throw const PantryException('Pantry is offline.');
    return super.add(uid, data);
  }

  @override
  Stream<List<PantryDocument>> watch(String uid) => failing.contains(uid)
      ? Stream.error(const PantryException('Pantry is offline.'))
      : super.watch(uid);
}

class _ShoppingRepository extends Fake implements ShoppingRepository {
  List<ShoppingItem> items = const [ShoppingItem('milk', 'Milk', 1.125, 'L')];
  bool failWrites = false;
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

  @override
  Future<void> setPurchased({
    required String uid,
    required String itemId,
    required bool isPurchased,
    void Function()? requireActiveSession,
  }) async {
    if (failWrites) throw StateError('offline');
    items = [
      for (final item in items)
        item.id == itemId ? item.copyWith(isPurchased: isPurchased) : item,
    ];
    _changes.add(null);
  }

  @override
  Future<void> addMissingIngredients({
    required String uid,
    required List<Ingredient> ingredients,
    void Function()? requireActiveSession,
  }) async {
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

  setUp(() {
    auth = _Auth();
    store = _Store();
    shopping = _ShoppingRepository();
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

  testWidgets('a load failure is shown and can be retried', (tester) async {
    store.failing.add('a');
    await save('a', 'Egg', 6, 'Pieces');
    await mount(tester);
    await signIn(tester, 'a');
    expect(find.text('Pantry is offline.'), findsOneWidget);
    expect(find.byType(DashboardPage), findsNothing);

    store.failing.clear();
    await tester.tap(find.text('Try again'));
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
    expect(find.byType(DashboardPage), findsNothing);
    await open(tester, 'Pantry');
    expect(find.text('Pantry is offline.'), findsOneWidget);
    expect(find.text('Egg'), findsNothing);
  });

  testWidgets('checking a shopping item adds it to the saved pantry', (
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

    // No redirect: the list stays on screen and the item is saved.
    expect(find.byType(ShoppingPage), findsOneWidget);
    expect(find.byType(EditFoodScreen), findsNothing);
    expect(tester.widget<CheckboxListTile>(_row('Milk')).value, isTrue);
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
    expect(find.textContaining('Added Milk to your pantry'), findsOneWidget);

    // Edit from the message corrects the guessed details.
    await tester.tap(find.widgetWithText(SnackBarAction, 'Edit'));
    await tester.pumpAndSettle();
    expect(find.byType(EditFoodScreen), findsOneWidget);
    await tester.pageBack();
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
    expect(store.documentsFor('a'), isEmpty);
    expect(
      find.textContaining(
        'Milk was checked off but could not be added to your pantry',
      ),
      findsOneWidget,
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

  testWidgets('missing recipe ingredients go to the saved shopping list', (
    tester,
  ) async {
    await mount(tester);
    await signIn(tester, 'a');
    Future<void> addMissing() async {
      await open(tester, 'Recipes');
      final page = tester.widget<RecipesPage>(find.byType(RecipesPage));
      page.onOpen(page.matches.first);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Add missing to shopping list'));
      await tester.tap(find.text('Add missing to shopping list'));
      await tester.pumpAndSettle();
    }

    shopping.failWrites = true;
    await addMissing();
    expect(
      find.textContaining('Could not add the ingredients'),
      findsOneWidget,
    );
    expect(find.byType(RecipesPage), findsOneWidget);

    shopping.failWrites = false;
    await addMissing();
    expect(shopping.missing, isNotEmpty);
    expect(find.byType(ShoppingPage), findsOneWidget);
  });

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
}
