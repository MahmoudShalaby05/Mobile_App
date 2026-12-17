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
import 'package:smart_pantry/models/shopping_item.dart';
import 'package:smart_pantry/providers/firebase_providers.dart';
import 'package:smart_pantry/providers/shopping_providers.dart';

import 'support/pantry_test_harness.dart';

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
  bool loseAcknowledgement = false;

  Future<T> _write<T>(Future<T> Function() save) async {
    writes++;
    await pendingWrite?.future;
    final stored = await save();
    if (loseAcknowledgement) {
      throw PantryException('Response lost.', cause: StateError('offline'));
    }
    return stored;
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

class _ShoppingRepository extends Fake implements ShoppingRepository {
  final events = StreamController<ShoppingListSnapshot>.broadcast();
  ShoppingListSnapshot? initial = _shoppingSnapshot([_milk]);
  int subscriptions = 0;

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
  }) async {
    tester.view.physicalSize = const Size(800, 1600);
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
          if (pantryItems != null)
            pantryItemsProvider.overrideWith(pantryItems),
        ],
        child: const SmartPantryApp(authenticationEnabled: true),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<ValueChanged<ShoppingItem>> purchaseCallback(
    WidgetTester tester,
  ) async {
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Shopping'),
      ),
    );
    await tester.pumpAndSettle();
    return tester
        .widget<ShoppingFirestorePage>(find.byType(ShoppingFirestorePage))
        .onPurchased!;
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
    expect(
      find.textContaining('Milk was checked off. Pantry is unavailable.'),
      findsOneWidget,
    );

    updates.add(const []);
    await tester.pumpAndSettle();
    expect(find.byType(ShoppingFirestorePage), findsOneWidget);
    expect(pantry.writes, 0);
    await tester.tap(find.widgetWithText(SnackBarAction, 'Retry'));
    await tester.pumpAndSettle();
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
    expect(pantry.writes, 1);
    pantry.pendingWrite!.complete();
    await tester.pumpAndSettle();
    expect(pantry.documentsFor('a'), hasLength(1));
  });

  testWidgets(
    'an ambiguous Pantry result prompts a check before adding again',
    (tester) async {
      pantry.loseAcknowledgement = true;
      await mount(tester);
      final afterCheckOff = await purchaseCallback(tester);
      afterCheckOff(_milk);
      await tester.pumpAndSettle();

      expect(pantry.documentsFor('a'), hasLength(1));
      expect(pantry.writes, 1);
      expect(
        find.textContaining('The Pantry save could not be confirmed'),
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
    pantry.loseAcknowledgement = true;
    await mount(tester);
    final afterCheckOff = await purchaseCallback(tester);
    afterCheckOff(_purchasedMilk);
    await tester.pumpAndSettle();

    final retry = tester.widget<SnackBarAction>(
      find.widgetWithText(SnackBarAction, 'Retry'),
    );
    expect(pantry.documentsFor('a').single.id, 'purchase_milk-event');
    // Simulate the gap between Firebase changing UID and the shell rebuilding.
    auth.user = _User('b');
    retry.onPressed();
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

    final edit = tester.widget<SnackBarAction>(
      find.widgetWithText(SnackBarAction, 'Edit'),
    );
    auth.user = _User('b');
    edit.onPressed();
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
    expect(pantry.writes, 1);

    await openHome(tester);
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
