import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_pantry/features/recipes/recipe.dart';
import 'package:smart_pantry/features/shopping/shopping_pending_identity.dart';
import 'package:smart_pantry/features/shopping/shopping_repository.dart';
import 'package:smart_pantry/models/shopping_item.dart';

import 'support/pantry_test_harness.dart';

typedef _Data = Map<String, dynamic>;

// Model optimistic transactions. Hold both first attempts before commit so
// both clients see the same starting state, even on a fast test machine.
class _Store extends Fake implements FirebaseFirestore {
  final docs = <String, _Data>{};
  int nextId = 0;
  int retries = 0;
  Completer<void>? barrier;
  int arrivals = 0;
  void Function()? beforeTransaction;

  @override
  CollectionReference<_Data> collection(String path) => _Collection(this, path);

  @override
  Future<T> runTransaction<T>(
    Future<T> Function(Transaction) action, {
    Duration timeout = const Duration(seconds: 30),
    int maxAttempts = 5,
  }) async {
    beforeTransaction?.call();
    for (var i = 0; i < maxAttempts; i++) {
      final tx = _Tx(Map.of(docs));
      final result = await action(tx);
      final gate = barrier;
      if (gate != null && !gate.isCompleted) {
        if (++arrivals == 2) gate.complete();
        await gate.future.timeout(const Duration(seconds: 3));
      }
      if (tx.reads.any((path) => !identical(docs[path], tx.snapshot[path]))) {
        retries++;
        continue;
      }
      for (final entry in tx.writes.entries) {
        if (entry.value == null) {
          docs.remove(entry.key);
        } else {
          docs[entry.key] = entry.value!;
        }
      }
      return result;
    }
    throw StateError('Too many attempts');
  }
}

// FlutterFire seals its SDK interfaces. These test-only doubles expose just
// the calls used by Shopping so the commit barrier can force a real retry path.
// ignore: subtype_of_sealed_class
class _Collection extends Fake implements CollectionReference<_Data> {
  _Collection(this.store, this.path);
  final _Store store;
  @override
  final String path;
  @override
  _Doc doc([String? id]) =>
      _Doc(store, '$path/${id ?? "auto${store.nextId++}"}');
  @override
  Future<QuerySnapshot<_Data>> get([GetOptions? options]) async => _Query([
    for (final entry in store.docs.entries)
      if (entry.key.startsWith('$path/')) _Snapshot(entry.key, entry.value),
  ]);
}

// ignore: subtype_of_sealed_class
class _Doc extends Fake implements DocumentReference<_Data> {
  _Doc(this.store, this.path);
  final _Store store;
  @override
  final String path;
  @override
  String get id => path.split('/').last;
  @override
  CollectionReference<_Data> collection(String name) =>
      _Collection(store, '$path/$name');
}

class _Metadata extends Fake implements SnapshotMetadata {
  @override
  bool get hasPendingWrites => false;
  @override
  bool get isFromCache => false;
}

class _Query extends Fake implements QuerySnapshot<_Data> {
  _Query(this.docs);
  @override
  final List<QueryDocumentSnapshot<_Data>> docs;
  @override
  SnapshotMetadata get metadata => _Metadata();
}

// ignore: subtype_of_sealed_class
class _Snapshot extends Fake implements QueryDocumentSnapshot<_Data> {
  _Snapshot(this.path, this.value);
  final String path;
  final _Data? value;
  @override
  String get id => path.split('/').last;
  @override
  bool get exists => value != null;
  @override
  _Data data() => value!;
}

// ignore: subtype_of_sealed_class
class _Missing extends Fake implements DocumentSnapshot<_Data> {
  @override
  bool get exists => false;
  @override
  _Data? data() => null;
}

class _Tx extends Fake implements Transaction {
  _Tx(this.snapshot);
  final Map<String, _Data> snapshot;
  final reads = <String>{};
  final writes = <String, _Data?>{};
  @override
  Future<DocumentSnapshot<T>> get<T extends Object?>(
    DocumentReference<T> ref,
  ) async {
    expect(writes, isEmpty, reason: 'All reads must precede writes');
    reads.add(ref.path);
    final data = snapshot[ref.path];
    final DocumentSnapshot<_Data> result = data == null
        ? _Missing()
        : _Snapshot(ref.path, data);
    return result as DocumentSnapshot<T>;
  }

  @override
  Transaction set<T>(DocumentReference<T> ref, T data, [SetOptions? options]) {
    writes[ref.path] = data as _Data;
    return this;
  }

  @override
  Transaction update(DocumentReference ref, Map<Object, Object?> data) {
    final updated = {...snapshot[ref.path]!};
    for (final entry in data.entries) {
      if (entry.value is FieldValue) {
        updated.remove(entry.key);
      } else {
        updated[entry.key as String] = entry.value;
      }
    }
    writes[ref.path] = updated;
    return this;
  }

  @override
  Transaction delete(DocumentReference ref) {
    writes[ref.path] = null;
    return this;
  }
}

void main() {
  late _Store store;
  late ShoppingRepository a, b;
  const items = 'users/u/shoppingItems';
  const keys = 'users/u/shoppingPendingKeys';
  String key(String name, [String unit = 'g']) =>
      '$keys/${ShoppingPendingIdentity(name, unit).documentKey}';
  setUp(() {
    store = _Store();
    ShoppingRepository client() => ShoppingRepository(
      firestore: store,
      auth: FakeFirebaseAuth(FakeAuthUser('u')),
    );
    a = client();
    b = client();
  });
  Future<void> add(
    ShoppingRepository repo,
    String id, [
    String name = 'Rice',
    String unit = 'g',
  ]) => repo.addItem(uid: 'u', itemId: id, name: name, quantity: 1, unit: unit);
  Future<void> recipe(ShoppingRepository repo, double quantity) =>
      repo.addMissingIngredients(
        uid: 'u',
        ingredients: [Ingredient(' RICE ', quantity, 'Grams')],
      );
  Future<void> edit(ShoppingRepository repo, String id, String from) =>
      repo.updateItem(
        uid: 'u',
        itemId: id,
        name: 'Rice',
        quantity: 1,
        unit: 'g',
        originalItem: ShoppingItem(id, from, 1, 'g'),
      );
  Future<String?> purchase(bool value) =>
      a.setPurchased(uid: 'u', itemId: 'a', isPurchased: value);
  Future<bool> attempt(Future<void> operation) async {
    try {
      await operation;
      return true;
    } on DuplicateShoppingItemException {
      return false;
    }
  }

  Future<void> race(
    Future<void> Function() left,
    Future<void> Function() right, {
    int successes = 1,
  }) async {
    store.barrier = Completer<void>();
    final results = await Future.wait([attempt(left()), attempt(right())]);
    expect(results.where((v) => v), hasLength(successes));
    expect(store.retries, greaterThan(0));
    final owner = store.docs[key('Rice')]!['itemId'];
    expect(store.docs['$items/$owner']!['isPurchased'], false);
  }

  test('identity keeps aliases, scale and field boundaries', () {
    expect(key('  RED   rice ', 'Grams'), key('red rice'));
    expect(key('Rice', 'kg'), isNot(key('Rice')));
    expect(key('a|b', 'c'), isNot(key('a', 'b|c')));
    expect(
      ShoppingPendingIdentity('rice', 'g').documentKey,
      matches(RegExp(r'^[0-9a-f]{64}$')),
    );
  });
  test('two independent manual adds contend on one key', () async {
    await race(() => add(a, 'a'), () => add(b, 'b', ' RICE ', 'Grams'));
    expect(store.docs, hasLength(2));
  });
  test('recipe retries merge the maximum into one item', () async {
    await race(() => recipe(a, 7), () => recipe(b, 4), successes: 2);
    await recipe(b, 2);
    expect(store.docs, hasLength(2));
    expect(
      store.docs['$items/${store.docs[key("Rice")]!["itemId"]}']!['quantity'],
      7,
    );
  });
  test('manual add and recipe serialize with maximum merge', () async {
    store.barrier = Completer<void>();
    await Future.wait([attempt(add(a, 'a')), attempt(recipe(b, 8))]);
    expect(store.retries, greaterThan(0));
    expect(store.docs, hasLength(2));
    expect(
      store.docs['$items/${store.docs[key("Rice")]!["itemId"]}']!['quantity'],
      8,
    );
  });
  test('edits move only the winning reservation', () async {
    await add(a, 'a', 'Tea');
    await add(b, 'b', 'Salt');
    await race(() => edit(a, 'a', 'Tea'), () => edit(b, 'b', 'Salt'));
    expect(store.docs, hasLength(4));
    for (final id in ['a', 'b']) {
      expect(
        store.docs[key(store.docs['$items/$id']!['name'] as String)]!['itemId'],
        id,
      );
    }
  });
  test('purchase retries preserve ID and uncheck competes with add', () async {
    await add(a, 'a');
    final id = await purchase(true);
    expect(id, isNotNull);
    expect(await purchase(true), id);
    expect(store.docs.containsKey(key('Rice')), false);
    await race(() => purchase(false), () => add(b, 'b'));
    if (store.docs.containsKey('$items/b')) {
      expect(store.docs['$items/a']!['purchaseId'], id);
    } else {
      expect(store.docs['$items/a']!.containsKey('purchaseId'), false);
    }
  });
  test(
    'legacy and dangling keys preserve original ID on recipe adoption',
    () async {
      await add(a, 'legacy');
      store.docs.remove(key('Rice'));
      await expectLater(
        add(b, 'new'),
        throwsA(isA<DuplicateShoppingItemException>()),
      );
      store.docs[key('Rice')] = {'itemId': 'missing'};
      await recipe(b, 5);
      expect(store.docs[key('Rice')]!['itemId'], 'legacy');
      expect(store.docs['$items/legacy']!['quantity'], 5);
      await a.deleteItem(uid: 'u', itemId: 'legacy');
      expect(store.docs, isEmpty);
    },
  );
  test('recipe rejects a changed candidate after legacy discovery', () async {
    await add(a, 'a');
    store.docs.remove(key('Rice'));
    store.beforeTransaction = () {
      store.docs['$items/a']!['isPurchased'] = true;
    };
    await expectLater(recipe(b, 5), throwsA(isA<StaleShoppingItemException>()));
    expect(store.docs, hasLength(1));
  });

  test('delete racing add leaves no orphan or duplicate', () async {
    await add(a, 'a');
    store.barrier = Completer<void>();
    final results = await Future.wait([
      attempt(a.deleteItem(uid: 'u', itemId: 'a')),
      attempt(add(b, 'b')),
    ]);
    expect(results.first, isTrue);
    expect(store.docs.containsKey('$items/a'), isFalse);
    if (results.last) {
      expect(store.docs[key('Rice')]!['itemId'], 'b');
      expect(store.docs.containsKey('$items/b'), isTrue);
    } else {
      expect(store.docs, isEmpty);
    }
  });

  test('legacy duplicates are never silently merged or deleted', () async {
    await add(a, 'a');
    store.docs['$items/b'] = {...store.docs['$items/a']!};
    await expectLater(
      recipe(b, 5),
      throwsA(isA<DuplicateShoppingItemException>()),
    );
    expect(store.docs['$items/a']!['quantity'], 1);
    expect(store.docs['$items/b']!['quantity'], 1);
  });

  test('purchased history never releases a newer reservation', () async {
    await add(a, 'a');
    final id = await purchase(true);
    await add(b, 'b');
    await expectLater(
      purchase(false),
      throwsA(isA<DuplicateShoppingItemException>()),
    );
    expect(await purchase(true), id);
    await a.deleteItem(uid: 'u', itemId: 'a');
    expect(store.docs[key('Rice')]!['itemId'], 'b');
    expect(store.docs, hasLength(2));
  });

  test('deleting malformed item never releases another owner', () async {
    await add(a, 'a');
    store.docs['$items/b'] = {
      ...store.docs['$items/a']!,
      'quantity': 'invalid',
    };
    await b.deleteItem(uid: 'u', itemId: 'b');
    expect(store.docs[key('Rice')]!['itemId'], 'a');
  });
}
