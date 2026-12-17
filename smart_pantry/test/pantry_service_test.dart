import 'package:flutter_test/flutter_test.dart';
import 'package:smart_pantry/features/pantry/services/pantry_service.dart';

import 'support/pantry_test_harness.dart';

void main() {
  late MemoryPantryDocumentStore store;
  late FakeFirebaseAuth auth;
  late PantryService service;

  setUp(() {
    store = MemoryPantryDocumentStore();
    auth = FakeFirebaseAuth(FakeAuthUser('user-a'));
    service = PantryService.fromStore(auth: auth, store: store);
  });

  test('adds, reads, updates and deletes the signed-in user pantry', () async {
    final saved = await service.addFoodItem(testFoodItem(name: 'Milk'));
    expect(saved.id, isNotEmpty);
    expect((await service.getFoodItems()).single.name, 'Milk');

    final updated = await service.updateFoodItem(
      saved.copyWith(quantity: 3, notes: '2%'),
    );
    expect(updated.quantity, 3);
    expect((await service.getFoodItems()).single.notes, '2%');

    await service.deleteFoodItem(saved.id);
    expect(await service.getFoodItems(), isEmpty);
  });

  test('watchFoodItems emits after writes', () async {
    final events = <int>[];
    final sub = service.watchFoodItems().listen(
      (items) => events.add(items.length),
    );
    await Future<void>.delayed(Duration.zero);
    await service.addFoodItem(testFoodItem(name: 'Rice'));
    await Future<void>.delayed(Duration.zero);
    expect(events, [0, 1]);
    await sub.cancel();
  });

  test('keeps pantry records isolated by UID', () async {
    await service.addFoodItem(testFoodItem(name: 'Milk'));
    final other = PantryService.fromStore(
      auth: FakeFirebaseAuth(FakeAuthUser('user-b')),
      store: store,
    );
    expect(await other.getFoodItems(), isEmpty);
    expect((await service.getFoodItems()).single.name, 'Milk');
  });

  test('rejects signed-out access', () async {
    auth.user = null;
    expect(
      service.getFoodItems(),
      throwsA(isA<PantryUnauthenticatedException>()),
    );
  });

  group('addPurchasedFoodItem', () {
    test('a retried transfer of one purchase adds a single batch', () async {
      final first = await service.addPurchasedFoodItem(
        testFoodItem(name: 'Milk'),
        purchaseId: 'shop-1_evt-a',
      );
      // Acknowledgement lost, transfer retried (same session, restart or
      // another device): same purchase ID.
      final retry = await service.addPurchasedFoodItem(
        testFoodItem(name: 'Milk'),
        purchaseId: 'shop-1_evt-a',
      );

      expect(first.id, 'purchase_shop-1_evt-a');
      expect(retry.id, first.id);
      expect(await service.getFoodItems(), hasLength(1));
    });

    test('a retry keeps edits made to the batch since', () async {
      final saved = await service.addPurchasedFoodItem(
        testFoodItem(name: 'Milk'),
        purchaseId: 'evt-a',
      );
      await service.updateFoodItem(saved.copyWith(quantity: 0.5));

      final retry = await service.addPurchasedFoodItem(
        testFoodItem(name: 'Milk'),
        purchaseId: 'evt-a',
      );

      expect(retry.quantity, 0.5);
      expect((await service.getFoodItems()).single.quantity, 0.5);
    });

    test('a new purchase of the same food adds another batch', () async {
      await service.addPurchasedFoodItem(
        testFoodItem(name: 'Milk'),
        purchaseId: 'evt-a',
      );
      await service.addPurchasedFoodItem(
        testFoodItem(name: 'Milk'),
        purchaseId: 'evt-b',
      );
      expect(await service.getFoodItems(), hasLength(2));
    });

    test('concurrent transfers of one purchase add a single batch', () async {
      await Future.wait([
        for (var i = 0; i < 3; i++)
          service.addPurchasedFoodItem(
            testFoodItem(name: 'Eggs'),
            purchaseId: 'evt-a',
          ),
      ]);
      expect(await service.getFoodItems(), hasLength(1));
    });

    test('rejects purchase IDs that are not valid document IDs', () async {
      for (final bad in ['', '  ', 'a/b', '.', '..']) {
        await expectLater(
          service.addPurchasedFoodItem(testFoodItem(), purchaseId: bad),
          throwsA(isA<PantryException>()),
        );
      }
      expect(await service.getFoodItems(), isEmpty);
    });

    test('requires a signed-in user', () async {
      auth.user = null;
      await expectLater(
        service.addPurchasedFoodItem(testFoodItem(), purchaseId: 'evt-a'),
        throwsA(isA<PantryUnauthenticatedException>()),
      );
    });
  });
}
