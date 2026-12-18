import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_pantry/features/pantry/services/pantry_service.dart';
import 'package:smart_pantry/models/food_item.dart';

class FakeAuthUser extends Fake implements User {
  FakeAuthUser(this.uid);

  @override
  final String uid;
}

class FakeFirebaseAuth extends Fake implements FirebaseAuth {
  FakeFirebaseAuth(this.user);

  User? user;

  @override
  User? get currentUser => user;
}

class MemoryPantryDocumentStore implements PantryDocumentStore {
  final Map<String, Map<String, Map<String, dynamic>>> _db = {};
  final Map<String, StreamController<List<PantryDocument>>> _controllers = {};
  var _nextId = 0;

  List<PantryDocument> documentsFor(String uid) {
    final items = _db[uid] ?? {};
    return [
      for (final entry in items.entries)
        PantryDocument(
          id: entry.key,
          data: Map<String, dynamic>.from(entry.value),
        ),
    ];
  }

  void _emit(String uid) {
    _controllers[uid]?.add(documentsFor(uid));
  }

  @override
  Future<String> add(String uid, Map<String, dynamic> data) async {
    final id = 'item-${_nextId++}';
    _db.putIfAbsent(uid, () => {});
    _db[uid]![id] = Map<String, dynamic>.from(data);
    _emit(uid);
    return id;
  }

  @override
  Future<void> set(String uid, String id, Map<String, dynamic> data) async {
    _db.putIfAbsent(uid, () => {});
    _db[uid]![id] = Map<String, dynamic>.from(data);
    _emit(uid);
  }

  final _completedPurchases = <(String, String)>{};

  @override
  Future<PantryDocument> createPurchaseBatch(
    String uid,
    String purchaseId,
    Map<String, dynamic> data,
  ) async {
    final id = PantryService.purchaseDocumentId(purchaseId);
    if (_completedPurchases.contains((uid, purchaseId)) &&
        _db[uid]?[id] == null) {
      throw const PantryException(purchaseAlreadyTransferredMessage);
    }
    final stored = await createIfAbsent(uid, id, data);
    _completedPurchases.add((uid, purchaseId));
    return stored;
  }

  /// The write behind [createPurchaseBatch]. Override to delay or fail it.
  Future<PantryDocument> createIfAbsent(
    String uid,
    String id,
    Map<String, dynamic> data,
  ) async {
    final items = _db.putIfAbsent(uid, () => {});
    final existing = items[id];
    if (existing != null) {
      return PantryDocument(id: id, data: Map<String, dynamic>.from(existing));
    }
    items[id] = Map<String, dynamic>.from(data);
    _emit(uid);
    return PantryDocument(id: id, data: Map<String, dynamic>.from(data));
  }

  @override
  Future<void> delete(String uid, String id) async {
    _db[uid]?.remove(id);
    _emit(uid);
  }

  @override
  Future<List<PantryDocument>> list(String uid) async => documentsFor(uid);

  @override
  Stream<List<PantryDocument>> watch(String uid) {
    final controller = _controllers.putIfAbsent(
      uid,
      () => StreamController<List<PantryDocument>>.broadcast(),
    );
    return Stream<List<PantryDocument>>.multi((listener) {
      listener.add(documentsFor(uid));
      final subscription = controller.stream.listen(
        listener.add,
        onError: listener.addError,
      );
      listener
        ..onPause = subscription.pause
        ..onResume = subscription.resume
        ..onCancel = subscription.cancel;
    });
  }
}

FoodItem testFoodItem({
  String id = '',
  String name = 'Milk',
  double quantity = 1,
  String unit = 'Liters',
  String category = 'Dairy',
  String location = 'Refrigerator',
  int days = 2,
  String? notes,
  DateTime? dateAdded,
}) {
  final now = DateTime(2026, 11, 29);
  return FoodItem(
    id: id,
    name: name,
    quantity: quantity,
    unit: unit,
    category: category,
    location: location,
    expirationDate: DateTime(now.year, now.month, now.day + days),
    dateAdded: dateAdded ?? now,
    notes: notes,
  );
}
