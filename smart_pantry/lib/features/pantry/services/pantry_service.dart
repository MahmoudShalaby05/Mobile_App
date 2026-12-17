import 'dart:developer' as developer;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderException;

import '../../../models/food_item.dart';

/// Shown when Firebase is not configured or initialized on this platform
/// (for example guest mode on web or desktop). No pantry data is saved.
const pantryUnavailableMessage =
    'Pantry sync is unavailable on this device. Sign in on a supported '
    'device to save pantry items.';

/// User-facing text for any error raised by pantry operations.
String pantryErrorMessage(Object error) {
  // Riverpod wraps errors thrown by a dependency (e.g. an uninitialized
  // Firebase app behind firebaseAuthProvider).
  while (error is ProviderException) {
    error = error.exception;
  }
  if (error is PantryException) return error.message;
  if (error is FirebaseException) {
    if (error.code == 'no-app') return pantryUnavailableMessage;
    return PantryException.fromFirebase(error).message;
  }
  return 'Something went wrong with your pantry. Try again.';
}

class PantryException implements Exception {
  const PantryException(this.message, {this.cause});

  final String message;
  final Object? cause;

  factory PantryException.fromFirebase(FirebaseException error) {
    final message = switch (error.code) {
      'permission-denied' => 'You can only access your own pantry.',
      'unauthenticated' => 'Sign in to manage pantry items.',
      'unavailable' => 'Pantry service is temporarily unavailable. Try again.',
      'not-found' => 'That food item was not found.',
      _ => error.message ?? 'Could not update pantry (${error.code}).',
    };
    return PantryException(message, cause: error);
  }

  @override
  String toString() => message;
}

class PantryUnauthenticatedException extends PantryException {
  const PantryUnauthenticatedException()
    : super('Sign in to manage pantry items.');
}

class PantryDocument {
  const PantryDocument({required this.id, required this.data});

  final String id;
  final Map<String, dynamic> data;
}

/// Persistence used by [PantryService]. Production uses Firestore.
abstract class PantryDocumentStore {
  Future<String> add(String uid, Map<String, dynamic> data);
  Future<void> set(String uid, String id, Map<String, dynamic> data);

  /// Writes [data] to document [id] only if it does not exist yet. Returns
  /// the data already stored there, or null when this call created it.
  Future<Map<String, dynamic>?> createIfAbsent(
    String uid,
    String id,
    Map<String, dynamic> data,
  );
  Future<void> delete(String uid, String id);
  Future<List<PantryDocument>> list(String uid);
  Stream<List<PantryDocument>> watch(String uid);
}

class FirestorePantryDocumentStore implements PantryDocumentStore {
  FirestorePantryDocumentStore(this._firestore);

  final FirebaseFirestore _firestore;

  CollectionReference<Map<String, dynamic>> _items(String uid) =>
      _firestore.collection('users').doc(uid).collection('pantryItems');

  @override
  Future<String> add(String uid, Map<String, dynamic> data) async {
    try {
      final doc = await _items(uid).add(data);
      return doc.id;
    } on FirebaseException catch (error) {
      throw PantryException.fromFirebase(error);
    } catch (error) {
      throw PantryException(
        'Firestore is not available. Connect Firebase before saving pantry items.',
        cause: error,
      );
    }
  }

  @override
  Future<void> set(String uid, String id, Map<String, dynamic> data) async {
    try {
      await _items(uid).doc(id).set(data);
    } on FirebaseException catch (error) {
      throw PantryException.fromFirebase(error);
    } catch (error) {
      throw PantryException(
        'Firestore is not available. Connect Firebase before saving pantry items.',
        cause: error,
      );
    }
  }

  @override
  Future<Map<String, dynamic>?> createIfAbsent(
    String uid,
    String id,
    Map<String, dynamic> data,
  ) async {
    final doc = _items(uid).doc(id);
    try {
      return await _firestore.runTransaction((transaction) async {
        final existing = await transaction.get(doc);
        if (existing.exists) return existing.data();
        transaction.set(doc, data);
        return null;
      });
    } on FirebaseException catch (error) {
      throw PantryException.fromFirebase(error);
    } catch (error) {
      throw PantryException(
        'Firestore is not available. Connect Firebase before saving pantry items.',
        cause: error,
      );
    }
  }

  @override
  Future<void> delete(String uid, String id) async {
    try {
      await _items(uid).doc(id).delete();
    } on FirebaseException catch (error) {
      throw PantryException.fromFirebase(error);
    } catch (error) {
      throw PantryException(
        'Firestore is not available. Connect Firebase before saving pantry items.',
        cause: error,
      );
    }
  }

  @override
  Future<List<PantryDocument>> list(String uid) async {
    try {
      final snapshot = await _items(uid).get();
      return [
        for (final doc in snapshot.docs)
          PantryDocument(id: doc.id, data: doc.data()),
      ];
    } on FirebaseException catch (error) {
      throw PantryException.fromFirebase(error);
    } catch (error) {
      throw PantryException(
        'Firestore is not available. Connect Firebase before loading pantry items.',
        cause: error,
      );
    }
  }

  @override
  Stream<List<PantryDocument>> watch(String uid) {
    try {
      return _items(uid)
          .snapshots()
          .map(
            (snapshot) => [
              for (final doc in snapshot.docs)
                PantryDocument(id: doc.id, data: doc.data()),
            ],
          )
          .handleError((Object error, StackTrace stackTrace) {
            Error.throwWithStackTrace(
              error is FirebaseException
                  ? PantryException.fromFirebase(error)
                  : PantryException(
                      'Firestore is not available. Connect Firebase before loading pantry items.',
                      cause: error,
                    ),
              stackTrace,
            );
          });
    } on FirebaseException catch (error) {
      return Stream.error(PantryException.fromFirebase(error));
    } catch (error) {
      return Stream.error(
        PantryException(
          'Firestore is not available. Connect Firebase before loading pantry items.',
          cause: error,
        ),
      );
    }
  }
}

/// User-scoped pantry access at `users/{uid}/pantryItems/{itemId}`.
///
/// The UID always comes from the signed-in Firebase Auth user. Callers cannot
/// read or write another user's pantry through this API.
class PantryService {
  PantryService({
    required FirebaseAuth auth,
    required FirebaseFirestore firestore,
  }) : this.fromStore(
         auth: auth,
         store: FirestorePantryDocumentStore(firestore),
       );

  PantryService.fromStore({
    required this._auth,
    required this._store,
  });

  final FirebaseAuth _auth;
  final PantryDocumentStore _store;

  String _uid() {
    final user = _auth.currentUser;
    if (user == null) {
      throw const PantryUnauthenticatedException();
    }
    return user.uid;
  }

  Future<FoodItem> addFoodItem(FoodItem item) async {
    final uid = _uid();
    final payload = _payload(
      item.copyWith(dateAdded: item.dateAdded ?? DateTime.now()),
    );
    if (item.id.trim().isEmpty) {
      final id = await _store.add(uid, payload);
      return FoodItem.fromMap(payload, id: id);
    }
    await _store.set(uid, item.id, payload);
    return FoodItem.fromMap(payload, id: item.id);
  }

  /// Saves a bought shopping item once per purchase, however often it is
  /// retried (lost acknowledgement, app restart, another device).
  ///
  /// [purchaseId] must be a stable ID for this one purchase event, supplied
  /// by Shopping. The item is stored at `purchase-<purchaseId>`. If that
  /// document already exists, nothing is written and the stored item is
  /// returned, so a retry never duplicates the batch or overwrites edits the
  /// user made since.
  Future<FoodItem> addPurchasedFoodItem(
    FoodItem item, {
    required String purchaseId,
  }) async {
    final uid = _uid();
    final id = purchaseDocumentId(purchaseId);
    final payload = _payload(
      item.copyWith(dateAdded: item.dateAdded ?? DateTime.now()),
    );
    final existing = await _store.createIfAbsent(uid, id, payload);
    if (existing == null) return FoodItem.fromMap(payload, id: id);
    final stored = _readItems([PantryDocument(id: id, data: existing)]);
    if (stored.isEmpty) {
      throw const PantryException(
        'This purchase is already in your pantry but could not be read.',
      );
    }
    return stored.single;
  }

  /// Pantry document ID for a purchase event.
  static String purchaseDocumentId(String purchaseId) {
    final trimmed = purchaseId.trim();
    if (trimmed.isEmpty || trimmed.contains('/') || trimmed.length > 500) {
      throw const PantryException('Invalid purchase ID.');
    }
    return 'purchase-$trimmed';
  }

  Future<List<FoodItem>> getFoodItems() async {
    final uid = _uid();
    return _readItems(await _store.list(uid));
  }

  Future<FoodItem> updateFoodItem(FoodItem item) async {
    final uid = _uid();
    if (item.id.trim().isEmpty) {
      throw const PantryException('Cannot update a food item without an id.');
    }
    final payload = _payload(item);
    await _store.set(uid, item.id, payload);
    return FoodItem.fromMap(payload, id: item.id);
  }

  Future<void> deleteFoodItem(String id) async {
    final uid = _uid();
    if (id.trim().isEmpty) {
      throw const PantryException('Cannot delete a food item without an id.');
    }
    await _store.delete(uid, id);
  }

  Stream<List<FoodItem>> watchFoodItems() {
    final uid = _uid();
    return _store.watch(uid).map(_readItems);
  }

  /// Validates [item] through the shared model and reports problems as
  /// [PantryException] so callers handle a single error type.
  static Map<String, dynamic> _payload(FoodItem item) {
    try {
      return item.toMap();
    } on FormatException catch (error) {
      throw PantryException(error.message, cause: error);
    }
  }

  /// Converts documents, keeping one unreadable record from hiding the rest
  /// of the pantry. Malformed optional fields (`dateAdded`, `notes`) are read
  /// as absent; documents missing required fields are skipped and logged.
  static List<FoodItem> _readItems(List<PantryDocument> documents) {
    final items = <FoodItem>[];
    for (final document in documents) {
      final data = Map<String, dynamic>.of(document.data);
      final dateAdded = data['dateAdded'];
      if (dateAdded != null &&
          dateAdded is! Timestamp &&
          dateAdded is! DateTime &&
          (dateAdded is! String || DateTime.tryParse(dateAdded) == null)) {
        data.remove('dateAdded');
      }
      if (data['notes'] is! String) data.remove('notes');
      try {
        items.add(FoodItem.fromMap(data, id: document.id));
      } on FormatException catch (error) {
        developer.log(
          'Skipped unreadable pantry item ${document.id}: ${error.message}',
          name: 'pantry',
        );
      }
    }
    return items;
  }
}
