import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../../../models/food_item.dart';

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
    final payload = item
        .copyWith(dateAdded: item.dateAdded ?? DateTime.now())
        .toMap();
    if (item.id.trim().isEmpty) {
      final id = await _store.add(uid, payload);
      return FoodItem.fromMap(payload, id: id);
    }
    await _store.set(uid, item.id, payload);
    return FoodItem.fromMap(payload, id: item.id);
  }

  Future<List<FoodItem>> getFoodItems() async {
    final uid = _uid();
    final documents = await _store.list(uid);
    return [
      for (final document in documents) FoodItem.fromMap(document.data, id: document.id),
    ];
  }

  Future<FoodItem> updateFoodItem(FoodItem item) async {
    final uid = _uid();
    if (item.id.trim().isEmpty) {
      throw const PantryException('Cannot update a food item without an id.');
    }
    final payload = item.toMap();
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
    return _store.watch(uid).map((documents) {
      return [
        for (final document in documents)
          FoodItem.fromMap(document.data, id: document.id),
      ];
    });
  }
}
