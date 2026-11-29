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
    final sub = service.watchFoodItems().listen((items) => events.add(items.length));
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
}
