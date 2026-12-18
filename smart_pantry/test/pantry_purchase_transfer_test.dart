import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_pantry/features/pantry/pantry.dart';
import 'package:smart_pantry/features/shopping/shopping_repository.dart';
import 'package:smart_pantry/providers/shopping_providers.dart';

import 'support/fake_transaction_firestore.dart';
import 'support/pantry_test_harness.dart';

const _events = 'users/u/shoppingPurchaseEvents';
const _items = 'users/u/pantryItems';

/// A fresh set of objects over the same stored data, like an app restart.
class _Client {
  _Client(FakeTransactionFirestore db, {String uid = 'u'}) {
    final auth = FakeFirebaseAuth(FakeAuthUser(uid));
    purchases = ShoppingMutationController(
      repository: ShoppingRepository(firestore: db, auth: auth),
      session: ShoppingSession(uid: 'u'),
      isSessionActive: () => active,
    );
    service = PantryService(auth: auth, firestore: db);
    _transfer = PantryPurchaseTransfer(firestore: db, pantry: service);
  }

  var active = true;
  late final ShoppingMutationController purchases;
  late final PantryService service;
  late final PantryPurchaseTransfer _transfer;

  PantryPurchaseTransfer get pantry => _transfer;

  Future<PantryPurchaseResult> transfer(
    String id, {
    bool createIfMissing = true,
  }) => _transfer.transfer(
    purchases: purchases,
    purchaseId: id,
    createIfMissing: createIfMissing,
  );
}

void main() {
  late FakeTransactionFirestore db;
  final bought = DateTime(2026, 12, 1, 9);

  setUp(() {
    db = FakeTransactionFirestore();
    db.docs['$_events/p1'] = {
      'schemaVersion': 1,
      'shoppingItemId': 's1',
      'name': 'Milk',
      'quantity': 2,
      'unit': 'L',
      'createdAt': Timestamp.fromDate(bought),
      'status': 'pending',
    };
  });

  Object? status() => db.docs['$_events/p1']!['status'];
  Iterable<String> batches() =>
      db.docs.keys.where((path) => path.startsWith('$_items/'));
  void store(String id, FoodItem item) => db.docs['$_items/$id'] = item.toMap();

  test('an interrupted save is recovered once after a restart', () async {
    db.beforeCommit = () =>
        throw FirebaseException(plugin: 'cloud_firestore', code: 'unavailable');
    await expectLater(
      _Client(db).transfer('p1'),
      throwsA(isA<PantryException>()),
    );
    expect(status(), 'pending');
    expect(batches(), isEmpty);

    db.beforeCommit = null;
    final result = await _Client(db).transfer('p1');
    expect(result.outcome, PantryPurchaseOutcome.added);
    expect(result.item!.id, 'purchase_p1');
    expect(result.item!.quantity, 2);
    expect(status(), 'completed');
    expect(db.docs['$_events/p1']!['pantryItemId'], 'purchase_p1');

    final again = await _Client(db).transfer('p1');
    expect(again.outcome, PantryPurchaseOutcome.alreadyCompleted);
    expect(batches(), ['$_items/purchase_p1']);
  });

  test('a lost acknowledgement does not add a second batch', () async {
    db.afterCommit = () => throw FirebaseException(
      plugin: 'cloud_firestore',
      code: 'deadline-exceeded',
    );
    await expectLater(
      _Client(db).transfer('p1'),
      throwsA(isA<PantryException>()),
    );
    db.afterCommit = null;
    final result = await _Client(db).transfer('p1');
    expect(result.outcome, PantryPurchaseOutcome.alreadyCompleted);
    expect(batches(), hasLength(1));
  });

  test('a recorded failure can still be retried', () async {
    db.docs['$_events/p1']!
      ..['status'] = 'retryableFailure'
      ..['lastErrorCode'] = 'timeout';
    final result = await _Client(db).transfer('p1');
    expect(result.outcome, PantryPurchaseOutcome.added);
    expect(db.docs['$_events/p1']!.containsKey('lastErrorCode'), isFalse);
  });

  test('two devices recovering together add one batch', () async {
    db.holdFirst(2);
    final results = await Future.wait([
      _Client(db).transfer('p1'),
      _Client(db).transfer('p1'),
    ]);
    expect(db.retries, greaterThan(0));
    expect(
      results.map((result) => result.outcome),
      unorderedEquals([
        PantryPurchaseOutcome.added,
        PantryPurchaseOutcome.alreadyCompleted,
      ]),
    );
    expect(batches(), hasLength(1));
  });

  test('racing the existing callback writer adds one batch', () async {
    db.holdFirst(2);
    final client = _Client(db);
    await Future.wait([
      client.transfer('p1'),
      client.service.addPurchasedFoodItem(testFoodItem(), purchaseId: 'p1'),
    ]);
    expect(db.retries, greaterThan(0));
    expect(batches(), hasLength(1));
    expect(status(), 'completed');
  });

  test('a batch saved by an older app is confirmed, keeping edits', () async {
    // Older app versions saved the batch and left the event open.
    final client = _Client(db);
    store('purchase_p1', testFoodItem(name: 'Oat milk'));

    final result = await client.transfer('p1', createIfMissing: false);
    expect(result.outcome, PantryPurchaseOutcome.confirmed);
    expect(result.item!.name, 'Oat milk');
    expect(db.docs['$_items/purchase_p1']!['name'], 'Oat milk');
    expect(status(), 'completed');
  });

  test('a missing batch is not recreated without permission', () async {
    final before = Map.of(db.docs);
    final result = await _Client(db).transfer('p1', createIfMissing: false);
    expect(result.outcome, PantryPurchaseOutcome.needsReview);
    expect(db.docs, before);
  });

  test('a batch deleted after completion is never brought back', () async {
    final client = _Client(db);
    await client.transfer('p1');
    await client.service.deleteFoodItem('purchase_p1');
    final result = await client.transfer('p1');
    expect(result.outcome, PantryPurchaseOutcome.alreadyCompleted);
    expect(batches(), isEmpty);
  });

  group("stage in the caller's transaction", () {
    const note = 'users/u/notes/n';

    Future<PantryPurchaseResult> stageWithNote(
      _Client client, {
      bool createIfMissing = true,
      bool fail = false,
    }) async {
      final purchase = await client.purchases.getPurchase(purchaseId: 'p1');
      return db.runTransaction((transaction) async {
        final result = await client.pantry.stage(
          transaction: transaction,
          purchases: client.purchases,
          purchase: purchase!,
          createIfMissing: createIfMissing,
        );
        transaction.set(
          db.collection('users').doc('u').collection('notes').doc('n'),
          {'text': 'same commit'},
        );
        if (fail) throw StateError('caller aborts');
        return result;
      });
    }

    test('commits together with the caller in one transaction', () async {
      var transactions = 0;
      db.beforeTransaction = () => transactions++;
      final result = await stageWithNote(_Client(db));
      expect(result.outcome, PantryPurchaseOutcome.added);
      expect(transactions, 1);
      expect(db.docs, contains(note));
      expect(batches(), ['$_items/purchase_p1']);
      expect(status(), 'completed');
    });

    test('is rolled back when the caller aborts', () async {
      final before = Map.of(db.docs);
      await expectLater(
        stageWithNote(_Client(db), fail: true),
        throwsStateError,
      );
      expect(db.docs, before);
    });

    test('a stale pending snapshot cannot bring back a batch', () async {
      final client = _Client(db);
      final stale = await client.purchases.getPurchase(purchaseId: 'p1');
      await client.transfer('p1');
      await client.service.deleteFoodItem('purchase_p1');
      final result = await db.runTransaction(
        (transaction) => client.pantry.stage(
          transaction: transaction,
          purchases: client.purchases,
          purchase: stale!,
          createIfMissing: true,
        ),
      );
      expect(result.outcome, PantryPurchaseOutcome.alreadyCompleted);
      expect(batches(), isEmpty);
    });
  });

  group('addPurchasedFoodItem, as the app calls it today', () {
    Future<FoodItem> add(_Client client, {String id = 'p1'}) =>
        client.service.addPurchasedFoodItem(testFoodItem(), purchaseId: id);

    test('completes the event with the batch', () async {
      expect((await add(_Client(db))).id, 'purchase_p1');
      expect(batches(), ['$_items/purchase_p1']);
      expect(status(), 'completed');
    });

    test('a retry after a lost acknowledgement returns the batch', () async {
      db.afterCommit = () => throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'deadline-exceeded',
      );
      await expectLater(add(_Client(db)), throwsA(isA<PantryException>()));
      db.afterCommit = null;
      expect((await add(_Client(db))).id, 'purchase_p1');
      expect(batches(), hasLength(1));
    });

    test('a replay after deletion does not bring the stock back', () async {
      await add(_Client(db));
      await _Client(db).service.deleteFoodItem('purchase_p1');
      await expectLater(
        add(_Client(db)),
        throwsA(
          isA<PantryException>()
              .having(
                (e) => e.message,
                'message',
                purchaseAlreadyTransferredMessage,
              )
              .having((e) => e.cause, 'cause', isNull),
        ),
      );
      expect(batches(), isEmpty);
    });

    test('a purchase without an event is not added', () async {
      await expectLater(
        add(_Client(db), id: 'unknown'),
        throwsA(isA<PantryException>()),
      );
      expect(batches(), isEmpty);
    });
  });

  test('details come from the latest batch and the purchase date', () async {
    store(
      'old',
      testFoodItem(
        name: ' milk',
        location: 'Freezer',
        dateAdded: DateTime(2026, 11, 20),
      ).copyWith(expirationDate: DateTime(2026, 11, 23)),
    );
    final item = (await _Client(db).transfer('p1')).item!;
    expect(item.category, 'Dairy');
    expect(item.storageLocation, 'Freezer');
    expect(item.unit, 'Liters');
    expect(item.dateAdded, bought);
    expect(item.expirationDate, DateTime(2026, 12, 4));
  });

  test('an earlier batch deleted meanwhile falls back to defaults', () async {
    store('old', testFoodItem(location: 'Freezer'));
    db.beforeTransaction = () => db.docs.remove('$_items/old');
    final item = (await _Client(db).transfer('p1')).item!;
    expect(item.category, defaultPurchaseCategory);
    expect(item.storageLocation, defaultPurchaseStorageLocation);
  });

  test('a purchase without an event is reported, not created', () async {
    await expectLater(
      _Client(db).transfer('unknown'),
      throwsA(isA<PantryException>()),
    );
    expect(batches(), isEmpty);
  });

  test('an unreadable event is reported, not created', () async {
    db.docs['$_events/p1']!['schemaVersion'] = 2;
    await expectLater(
      _Client(db).transfer('p1'),
      throwsA(isA<PantryException>()),
    );
    expect(batches(), isEmpty);
  });

  test('another account or an ended session writes nothing', () async {
    final before = Map.of(db.docs);
    await expectLater(
      _Client(db, uid: 'other').transfer('p1'),
      throwsStateError,
    );

    final client = _Client(db);
    db.beforeTransaction = () => client.active = false;
    await expectLater(
      client.transfer('p1'),
      throwsA(isA<ShoppingSessionInactiveException>()),
    );
    expect(db.docs, before);
  });
}
