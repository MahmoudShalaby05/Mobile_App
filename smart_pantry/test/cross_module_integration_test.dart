import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_pantry/app.dart';
import 'package:smart_pantry/features/dashboard/dashboard_page.dart';
import 'package:smart_pantry/features/pantry/pantry.dart';
import 'package:smart_pantry/features/shopping/shopping_firestore_page.dart';
import 'package:smart_pantry/features/shopping/shopping_repository.dart';
import 'package:smart_pantry/features/shopping/shopping_stock.dart';
import 'package:smart_pantry/models/shopping_item.dart';
import 'package:smart_pantry/providers/firebase_providers.dart';
import 'package:smart_pantry/providers/shopping_providers.dart';

import 'support/pantry_test_harness.dart';
import 'support/shell_purchase_recovery_harness.dart';

class _User extends FakeAuthUser {
  _User(super.uid);

  @override
  String get displayName => 'Test shopper';
}

class _Auth extends FakeFirebaseAuth {
  _Auth() : super(_User('a'));

  final sessions = StreamController<User?>.broadcast();

  @override
  Stream<User?> authStateChanges() async* {
    yield user;
    yield* sessions.stream;
  }

  @override
  Stream<User?> userChanges() => sessions.stream;
}

class _PantryStore extends MemoryPantryDocumentStore {
  int writes = 0;
  Completer<void>? pendingWrite;
  bool failWrites = false;

  Future<T> _write<T>(Future<T> Function() save) async {
    writes++;
    await pendingWrite?.future;
    if (failWrites) throw const PantryException('Pantry is offline.');
    return save();
  }

  @override
  Future<String> add(String uid, Map<String, dynamic> data) =>
      _write(() => super.add(uid, data));

  @override
  Future<PantryDocument> createIfAbsent(
    String uid,
    String id,
    Map<String, dynamic> data,
  ) => _write(() => super.createIfAbsent(uid, id, data));
}

const _milk = ShoppingItem('milk', 'Milk', 2, 'L');
const _purchaseId = 'milk-event';
const _purchasedMilk = ShoppingItem(
  'milk',
  'Milk',
  2,
  'L',
  isPurchased: true,
  purchaseId: _purchaseId,
);

ShoppingListSnapshot _shoppingSnapshot(List<ShoppingItem> items) =>
    ShoppingListSnapshot(
      items: items,
      isFromCache: false,
      hasPendingWrites: false,
    );

class _ShoppingRepository extends FakeShellPurchaseRepository {
  final events = StreamController<ShoppingListSnapshot>.broadcast();
  ShoppingListSnapshot? initial = _shoppingSnapshot([_milk]);
  int subscriptions = 0;
  Completer<void>? pendingCheckOff;

  List<ShoppingItem> get items => initial!.items;

  void _publish(List<ShoppingItem> next) {
    final snapshot = _shoppingSnapshot(next);
    initial = snapshot;
    events.add(snapshot);
  }

  @override
  String allocateItemId(String uid) => 'new-item';

  @override
  Future<void> addItem({
    required String uid,
    required String itemId,
    required String name,
    required double quantity,
    required String unit,
    void Function()? requireActiveSession,
  }) async {
    requireActiveSession?.call();
    _publish([...items, ShoppingItem(itemId, name, quantity, unit)]);
  }

  @override
  Future<void> updateItem({
    required String uid,
    required String itemId,
    required String name,
    required double quantity,
    required String unit,
    required ShoppingItem originalItem,
    void Function()? requireActiveSession,
  }) async {
    requireActiveSession?.call();
    _publish([
      for (final item in items)
        item.id == itemId
            ? item.copyWith(name: name, quantity: quantity, unit: unit)
            : item,
    ]);
  }

  @override
  Future<void> deleteItem({
    required String uid,
    required String itemId,
    void Function()? requireActiveSession,
  }) async {
    requireActiveSession?.call();
    _publish(items.where((item) => item.id != itemId).toList());
  }

  @override
  Future<String?> setPurchased({
    required String uid,
    required String itemId,
    required bool isPurchased,
    void Function()? requireActiveSession,
  }) async {
    requireActiveSession?.call();
    await pendingCheckOff?.future;
    requireActiveSession?.call();
    final purchaseId = isPurchased ? _purchaseId : null;
    _publish([
      for (final item in items)
        item.id == itemId
            ? item.copyWith(isPurchased: isPurchased, purchaseId: purchaseId)
            : item,
    ]);
    if (isPurchased) {
      recordCheckOff(uid, items.singleWhere((item) => item.id == itemId));
    }
    return purchaseId;
  }

  @override
  Stream<ShoppingListSnapshot> watchItems(String uid) async* {
    subscriptions++;
    if (initial case final snapshot?) yield snapshot;
    yield* events.stream;
  }
}

void main() {
  late _Auth auth;
  late _PantryStore pantry;
  late _ShoppingRepository shopping;

  setUp(() {
    auth = _Auth();
    pantry = _PantryStore();
    shopping = _ShoppingRepository();
    addTearDown(auth.sessions.close);
    addTearDown(shopping.events.close);
  });

  Future<void> mount(
    WidgetTester tester, {
    Stream<List<FoodItem>> Function(Ref)? pantryItems,
    bool settle = true,
    Size size = const Size(800, 1600),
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
            PantryService.fromStore(auth: auth, store: pantry),
          ),
          shoppingRepositoryProvider.overrideWithValue(shopping),
          pantryPurchaseTransferProvider.overrideWithValue(
            FakeShellPurchaseTransfer(
              service: PantryService.fromStore(auth: auth, store: pantry),
              store: pantry,
              shopping: shopping,
            ),
          ),
          if (pantryItems != null)
            pantryItemsProvider.overrideWith(pantryItems),
        ],
        child: const SmartPantryApp(authenticationEnabled: true),
      ),
    );
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump();
      await tester.pump();
    }
  }

  Future<void> openShopping(WidgetTester tester) async {
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Shopping'),
      ),
    );
    await tester.pumpAndSettle();
  }

  ShoppingFirestorePage shoppingPage(WidgetTester tester) =>
      tester.widget<ShoppingFirestorePage>(find.byType(ShoppingFirestorePage));

  Future<ValueChanged<ShoppingItem>> purchaseCallback(
    WidgetTester tester,
  ) async {
    await openShopping(tester);
    shopping.recordCheckOff(auth.currentUser!.uid, _purchasedMilk);
    return shoppingPage(tester).onPurchased!;
  }

  DashboardPage home(WidgetTester tester) =>
      tester.widget<DashboardPage>(find.byType(DashboardPage));

  Future<void> openHome(WidgetTester tester) async {
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Home'),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('Home keeps Pantry and recipe actions during Shopping retry', (
    tester,
  ) async {
    await pantry.set('a', 'stock', testFoodItem().toMap());
    await mount(tester);
    expect(home(tester).shoppingCount, 1);

    shopping.initial = null;
    shopping.events.addError(StateError('Shopping offline'));
    await tester.pumpAndSettle();
    expect(find.text('Could not load your shopping count.'), findsOneWidget);
    expect(home(tester).shoppingCount, isNull);
    expect(home(tester).pantryCount, 1);
    expect(find.text('Add food'), findsOneWidget);
    expect(find.text('View featured recipe'), findsOneWidget);

    await tester.tap(find.text('Retry'));
    await tester.pump();
    expect(find.text('Loading your shopping count…'), findsOneWidget);
    expect(home(tester).shoppingCount, isNull);
    expect(shopping.subscriptions, 2);
    expect(home(tester).pantryCount, 1);

    shopping.events.add(_shoppingSnapshot([_milk.copyWith(isPurchased: true)]));
    await tester.pumpAndSettle();
    expect(home(tester).shoppingCount, 0);
    expect(find.text('Loading your shopping count…'), findsNothing);
    expect(find.text('Could not load your shopping count.'), findsNothing);
  });

  testWidgets('Shopping opens while Pantry loads and keeps its Home count', (
    tester,
  ) async {
    final stock = StreamController<List<FoodItem>>();
    addTearDown(stock.close);
    await mount(
      tester,
      pantryItems: (_) => stock.stream,
      settle: false,
      size: const Size(390, 844),
    );
    expect(home(tester).shoppingCount, 1);
    await openShopping(tester);
    expect(shoppingPage(tester).stock, isA<ShoppingStockLoading>());
    expect(find.text('Checking pantry stock…'), findsOneWidget);
    expect(find.widgetWithText(CheckboxListTile, 'Milk'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Add Item'))
          .onPressed,
      isNotNull,
    );
  });

  testWidgets('Shopping add, edit and delete work through a Pantry outage', (
    tester,
  ) async {
    await mount(
      tester,
      pantryItems: (_) =>
          Stream.error(const PantryException('Pantry is offline.')),
    );
    expect(home(tester).shoppingCount, 1);
    await openShopping(tester);
    expect(shoppingPage(tester).stock, isA<ShoppingStockUnavailable>());
    expect(
      find.textContaining('You can still manage your shopping list'),
      findsOneWidget,
    );

    await tester.tap(find.text('Add Item'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(0), 'Eggs');
    await tester.enterText(find.byType(TextFormField).at(1), '3');
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await tester.pumpAndSettle();
    final eggs = find.byKey(const ValueKey('new-item'));
    expect(find.widgetWithText(CheckboxListTile, 'Eggs'), findsOneWidget);

    await tester.tap(
      find.descendant(of: eggs, matching: find.byTooltip('Edit Item')),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(1), '5');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(
      shopping.items.singleWhere((item) => item.name == 'Eggs').quantity,
      5,
    );

    await tester.tap(
      find.descendant(of: eggs, matching: find.byTooltip('Delete Item')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(CheckboxListTile, 'Eggs'), findsNothing);
    expect(shopping.items, [_milk]);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(home(tester).shoppingCount, 1);
  });

  testWidgets(
    'known empty and recovered stock keep the selected Shopping tab',
    (tester) async {
      final stock = StreamController<List<FoodItem>>.broadcast();
      addTearDown(stock.close);
      await mount(
        tester,
        pantryItems: (_) async* {
          yield const [];
          yield* stock.stream;
        },
      );
      expect(home(tester).shoppingCount, 1);
      await openShopping(tester);
      expect(
        (shoppingPage(tester).stock as ShoppingStockKnown).pantry,
        isEmpty,
      );
      expect(find.textContaining('Pantry stock is unavailable'), findsNothing);

      stock.addError(const PantryException('Pantry is offline.'));
      await tester.pumpAndSettle();
      expect(shoppingPage(tester).stock, isA<ShoppingStockUnavailable>());
      await openHome(tester);
      expect(home(tester).shoppingCount, 1);
      await openShopping(tester);

      final subscriptions = shopping.subscriptions;
      stock.add([
        testFoodItem(
          name: 'Milk',
          quantity: 5,
          unit: 'L',
        ).copyWith(expirationDate: DateTime.now().add(const Duration(days: 2))),
      ]);
      await tester.pumpAndSettle();
      expect(shoppingPage(tester).stock, isA<ShoppingStockKnown>());
      expect(find.text('2 L · 5 L in pantry'), findsOneWidget);
      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        3,
      );
      expect(
        tester
            .widget<CheckboxListTile>(
              find.widgetWithText(CheckboxListTile, 'Milk'),
            )
            .value,
        isFalse,
      );
      expect(shopping.subscriptions, subscriptions);
      await openHome(tester);
      expect(home(tester).shoppingCount, 1);
    },
  );

  testWidgets(
    'a check-off started during an outage stays unresolved without consent',
    (tester) async {
      final stock = StreamController<List<FoodItem>>.broadcast();
      addTearDown(stock.close);
      await mount(
        tester,
        pantryItems: (_) async* {
          yield const [];
          yield* stock.stream;
        },
      );
      stock.addError(const PantryException('Pantry is offline.'));
      await tester.pumpAndSettle();
      await openShopping(tester);
      expect(shoppingPage(tester).stock, isA<ShoppingStockUnavailable>());

      final checkOff = Completer<void>();
      shopping.pendingCheckOff = checkOff;
      final milk = find.widgetWithText(CheckboxListTile, 'Milk');
      await tester.tap(milk);
      await tester.pump();
      stock.add([]);
      await tester.pump();
      expect(shoppingPage(tester).stock, isA<ShoppingStockKnown>());
      checkOff.complete();
      await tester.pumpAndSettle();

      expect(tester.widget<CheckboxListTile>(milk).value, isTrue);
      expect(pantry.writes, 0);
      expect(find.textContaining('Purchase checked off.'), findsOneWidget);
      expect(
        find.textContaining('Check Purchase recovery for its Pantry status.'),
        findsOneWidget,
      );
      expect(find.textContaining('Added Milk to your pantry'), findsNothing);
      expect(find.widgetWithText(SnackBarAction, 'Retry'), findsNothing);

      await openHome(tester);
      expect(home(tester).shoppingCount, 0);
    },
  );

  testWidgets('switching accounts retires mounted Shopping and its callback', (
    tester,
  ) async {
    await mount(
      tester,
      pantryItems: (_) =>
          Stream.error(const PantryException('Pantry is offline.')),
    );
    final callback = await purchaseCallback(tester);
    auth.user = _User('b');
    auth.sessions.add(auth.user);
    await tester.pumpAndSettle();

    callback(_purchasedMilk);
    await tester.pumpAndSettle();
    expect(find.byType(ShoppingFirestorePage), findsNothing);
    expect(find.byType(DashboardPage), findsOneWidget);
    expect(find.textContaining('Milk was checked off'), findsNothing);
    expect(pantry.documentsFor('b'), isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('purchase completion uses the newest Pantry batch', (
    tester,
  ) async {
    await mount(tester);
    final afterCheckOff = await purchaseCallback(tester);
    await pantry.set(
      'a',
      'new-batch',
      testFoodItem(category: 'Dairy', location: 'Freezer').toMap(),
    );
    await tester.pumpAndSettle();

    afterCheckOff(_purchasedMilk);
    await tester.pumpAndSettle();
    await recoverCheckedOffPurchase(tester);
    final added = pantry
        .documentsFor('a')
        .singleWhere((document) => document.id != 'new-batch');
    expect(added.id, PantryService.purchaseDocumentId(_purchaseId));
    expect(added.data['category'], 'Dairy');
    expect(added.data['location'], 'Freezer');
  });

  testWidgets('purchase completion skips the Pantry write during an outage', (
    tester,
  ) async {
    final updates = StreamController<List<FoodItem>>.broadcast();
    addTearDown(updates.close);
    await mount(
      tester,
      pantryItems: (_) async* {
        yield const [];
        yield* updates.stream;
      },
    );
    final afterCheckOff = await purchaseCallback(tester);
    updates.addError(const PantryException('Pantry is offline.'));
    await tester.pumpAndSettle();

    afterCheckOff(_purchasedMilk);
    await tester.pumpAndSettle();
    expect(pantry.writes, 0);
    expect(find.textContaining('Purchase checked off.'), findsOneWidget);

    updates.add(const []);
    await tester.pumpAndSettle();
    expect(find.byType(ShoppingFirestorePage), findsOneWidget);
    expect(pantry.writes, 0);
    await recoverCheckedOffPurchase(tester);
    expect(pantry.documentsFor('a').single.id, 'purchase_milk-event');
  });

  testWidgets('a duplicate callback cannot overlap a pending Pantry save', (
    tester,
  ) async {
    await mount(tester);
    final afterCheckOff = await purchaseCallback(tester);
    pantry.pendingWrite = Completer<void>();

    afterCheckOff(_purchasedMilk);
    afterCheckOff(_purchasedMilk);
    await tester.pumpAndSettle();
    expect(pantry.writes, 0);
    await openPurchaseRecovery(tester);
    await openPurchaseReview(tester);
    await confirmPurchaseReview(tester);
    afterCheckOff(_purchasedMilk);
    expect(pantry.writes, 1);
    pantry.pendingWrite!.complete();
    await tester.pumpAndSettle();
    expect(pantry.documentsFor('a'), hasLength(1));
  });

  testWidgets(
    'a check-off without a durable purchase ID does not write Pantry',
    (tester) async {
      await mount(tester);
      final afterCheckOff = await purchaseCallback(tester);
      afterCheckOff(_milk);
      await tester.pumpAndSettle();

      expect(pantry.documentsFor('a'), isEmpty);
      expect(pantry.writes, 0);
      expect(
        find.textContaining('Check Pantry before adding it manually'),
        findsOneWidget,
      );
      expect(find.textContaining('Added Milk to your pantry'), findsNothing);
      expect(find.widgetWithText(SnackBarAction, 'Retry'), findsNothing);
    },
  );

  testWidgets('an old Shopping callback cannot write to the next account', (
    tester,
  ) async {
    await mount(tester);
    final afterCheckOff = await purchaseCallback(tester);
    // Firebase can change the current account before Navigator rebuilds.
    auth.user = _User('b');
    afterCheckOff(_purchasedMilk);

    expect(pantry.writes, 0);
    expect(pantry.documentsFor('a'), isEmpty);
    expect(pantry.documentsFor('b'), isEmpty);
  });

  testWidgets('an old Retry action cannot save under a new Firebase UID', (
    tester,
  ) async {
    pantry.failWrites = true;
    await mount(tester);
    final afterCheckOff = await purchaseCallback(tester);
    afterCheckOff(_purchasedMilk);
    await tester.pumpAndSettle();
    await openPurchaseRecovery(tester);
    await openPurchaseReview(tester);
    await confirmPurchaseReview(tester);

    final retry = tester.widget<TextButton>(
      find.widgetWithText(TextButton, 'Retry'),
    );
    expect(pantry.documentsFor('a'), isEmpty);
    // Simulate the gap between Firebase changing UID and the shell rebuilding.
    auth.user = _User('b');
    retry.onPressed!();
    await tester.pumpAndSettle();

    expect(pantry.writes, 1);
    expect(pantry.documentsFor('b'), isEmpty);
  });

  testWidgets('an old Edit action cannot open in a new Firebase account', (
    tester,
  ) async {
    await mount(tester);
    final afterCheckOff = await purchaseCallback(tester);
    afterCheckOff(_purchasedMilk);
    await tester.pumpAndSettle();

    await openPurchaseRecovery(tester);
    await openPurchaseReview(tester);
    await confirmPurchaseReview(tester);
    final edit = tester.widget<TextButton>(
      find.widgetWithText(TextButton, 'Edit Pantry batch'),
    );
    auth.user = _User('b');
    edit.onPressed!();
    await tester.pumpAndSettle();

    expect(find.byType(EditFoodScreen), findsNothing);
    expect(pantry.documentsFor('b'), isEmpty);
  });

  testWidgets('a pending save only affects its original account after switch', (
    tester,
  ) async {
    await mount(tester);
    final afterCheckOff = await purchaseCallback(tester);
    pantry.pendingWrite = Completer<void>();
    afterCheckOff(_purchasedMilk);
    await tester.pumpAndSettle();
    await openPurchaseRecovery(tester);
    await openPurchaseReview(tester);
    await confirmPurchaseReview(tester);
    expect(pantry.writes, 1);

    auth.user = _User('b');
    auth.sessions.add(auth.user);
    await tester.pumpAndSettle();
    pantry.pendingWrite!.complete();
    await tester.pumpAndSettle();

    expect(pantry.documentsFor('a'), hasLength(1));
    expect(pantry.documentsFor('b'), isEmpty);
    expect(find.textContaining('Added Milk to your pantry'), findsNothing);
    expect(home(tester).pantryCount, 0);
  });
}
