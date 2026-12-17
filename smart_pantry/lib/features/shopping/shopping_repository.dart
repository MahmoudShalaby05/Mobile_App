import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../models/food_item.dart';
import '../../models/shopping_item.dart';
import '../recipes/recipe.dart';
import 'shopping_item_firestore.dart';

class ShoppingListSnapshot {
  final List<ShoppingItem> items;
  final bool isFromCache;
  final bool hasPendingWrites;

  ShoppingListSnapshot({
    required List<ShoppingItem> items,
    required this.isFromCache,
    required this.hasPendingWrites,
  }) : items = List.unmodifiable(items);
}

class ShoppingItemAlreadyExistsException implements Exception {
  final String itemId;

  const ShoppingItemAlreadyExistsException(this.itemId);

  @override
  String toString() {
    return 'A shopping item with ID "$itemId" already exists.';
  }
}

class ShoppingItemNotFoundException implements Exception {
  final String itemId;

  const ShoppingItemNotFoundException(this.itemId);

  @override
  String toString() {
    return 'Shopping item with ID "$itemId" was not found.';
  }
}

class DuplicateShoppingItemException implements Exception {
  final ShoppingItem duplicateItem;

  const DuplicateShoppingItemException(this.duplicateItem);

  @override
  String toString() {
    return '${duplicateItem.name} is already in the shopping list.';
  }
}

class MalformedShoppingItemException implements Exception {
  final String itemId;
  final FormatException cause;

  const MalformedShoppingItemException(this.itemId, this.cause);

  @override
  String toString() {
    return 'Invalid shopping item document "$itemId": '
        '${cause.message}';
  }
}

class StaleShoppingItemException implements Exception {
  final ShoppingItem currentItem;

  const StaleShoppingItemException(this.currentItem);

  @override
  String toString() {
    return 'Shopping item "${currentItem.name}" '
        'has changed since editing began.';
  }
}

class ShoppingRepository {
  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;

  final Map<String, Future<void>> _mutationTails = {};

  ShoppingRepository({required this._firestore, required this._auth});

  Future<void> _runMutation(
    String uid,
    Future<void> Function() operation, {
    void Function()? requireActiveSession,
  }) async {
    _requireAuthenticatedUser(uid, requireActiveSession: requireActiveSession);

    final previous = _mutationTails[uid] ?? Future<void>.value();

    final result = previous.then<void>((_) async {
      _requireAuthenticatedUser(
        uid,
        requireActiveSession: requireActiveSession,
      );

      await operation();

      _requireAuthenticatedUser(
        uid,
        requireActiveSession: requireActiveSession,
      );
    });

    final tail = result.then<void>(
      (_) {},
      onError: (Object error, StackTrace stackTrace) {},
    );

    _mutationTails[uid] = tail;

    try {
      await result;
    } finally {
      if (identical(_mutationTails[uid], tail)) {
        _mutationTails.remove(uid);
      }
    }
  }

  bool _isRepositoryValidationError(Object error) {
    return error is ShoppingItemAlreadyExistsException ||
        error is ShoppingItemNotFoundException ||
        error is DuplicateShoppingItemException ||
        error is MalformedShoppingItemException ||
        error is StaleShoppingItemException;
  }

  Future<void> _runTransaction(
    Future<void> Function(Transaction transaction) operation,
  ) async {
    Object? validationError;
    StackTrace? validationStackTrace;

    await _firestore.runTransaction<void>((transaction) async {
      // Firestore may retry the transaction callback.
      // Reset the captured error for every attempt.
      validationError = null;
      validationStackTrace = null;

      try {
        await operation(transaction);
      } catch (error, stackTrace) {
        if (!_isRepositoryValidationError(error)) {
          rethrow;
        }

        // Repository validation must happen before
        // scheduling any transaction writes.
        validationError = error;
        validationStackTrace = stackTrace;
      }
    });

    final error = validationError;
    final stackTrace = validationStackTrace;

    if (error != null && stackTrace != null) {
      Error.throwWithStackTrace(error, stackTrace);
    }
  }

  static bool _hasValidUtf16(String value) {
    final codeUnits = value.codeUnits;

    for (var index = 0; index < codeUnits.length; index++) {
      final codeUnit = codeUnits[index];

      final isHighSurrogate = codeUnit >= 0xD800 && codeUnit <= 0xDBFF;

      final isLowSurrogate = codeUnit >= 0xDC00 && codeUnit <= 0xDFFF;

      if (isHighSurrogate) {
        if (index + 1 >= codeUnits.length) {
          return false;
        }

        final nextCodeUnit = codeUnits[index + 1];

        if (nextCodeUnit < 0xDC00 || nextCodeUnit > 0xDFFF) {
          return false;
        }

        index++;
      } else if (isLowSurrogate) {
        return false;
      }
    }

    return true;
  }

  static void validateDocumentId(String documentId) {
    if (documentId.trim().isEmpty) {
      throw const FormatException('Shopping item document ID cannot be empty.');
    }

    if (documentId.contains('/')) {
      throw const FormatException(
        'Shopping item document ID cannot contain a slash.',
      );
    }

    if (documentId == '.' || documentId == '..') {
      throw const FormatException(
        'Shopping item document ID cannot be "." or "..".',
      );
    }

    if (documentId.length >= 4 &&
        documentId.startsWith('__') &&
        documentId.endsWith('__')) {
      throw const FormatException(
        'Shopping item document ID uses a reserved pattern.',
      );
    }

    if (!_hasValidUtf16(documentId)) {
      throw const FormatException(
        'Shopping item document ID must be valid UTF-8.',
      );
    }

    final utf8Length = utf8.encode(documentId).length;

    if (utf8Length > 1500) {
      throw const FormatException(
        'Shopping item document ID cannot exceed 1500 UTF-8 bytes.',
      );
    }
  }

  static bool hasSameEditableFields(
    ShoppingItem originalItem,
    ShoppingItem currentItem,
  ) {
    return originalItem.id == currentItem.id &&
        originalItem.name == currentItem.name &&
        originalItem.quantity == currentItem.quantity &&
        originalItem.unit == currentItem.unit;
  }

  static ShoppingItem? findDuplicateItem({
    required Iterable<ShoppingItem> items,
    required String name,
    required String unit,
    String? excludeId,
  }) {
    final normalizedName = normalizeName(name);
    final normalizedUnit = normalizeShoppingUnit(unit);

    for (final item in items) {
      if (item.isPurchased || item.id == excludeId) {
        continue;
      }

      if (normalizeName(item.name) == normalizedName &&
          normalizeShoppingUnit(item.unit) == normalizedUnit) {
        return item;
      }
    }

    return null;
  }

  void _requireAuthenticatedUser(
    String uid, {
    void Function()? requireActiveSession,
  }) {
    requireActiveSession?.call();

    final currentUser = _auth.currentUser;

    if (currentUser == null) {
      throw StateError('An authenticated user is required.');
    }

    if (currentUser.uid != uid) {
      throw StateError(
        'The requested user does not match the authenticated user.',
      );
    }
  }

  CollectionReference<Map<String, dynamic>> _shoppingCollection(String uid) {
    _requireAuthenticatedUser(uid);
    validateDocumentId(uid);

    return _firestore.collection('users').doc(uid).collection('shoppingItems');
  }

  DocumentReference<Map<String, dynamic>> _shoppingDocument(
    String uid,
    String itemId,
  ) {
    validateDocumentId(itemId);

    return _shoppingCollection(uid).doc(itemId);
  }

  ShoppingItem _decodeDocument(String documentId, Map<String, dynamic> data) {
    try {
      return ShoppingItemFirestore.fromFirestore(documentId, data);
    } on FormatException catch (error, stackTrace) {
      Error.throwWithStackTrace(
        MalformedShoppingItemException(documentId, error),
        stackTrace,
      );
    }
  }

  Future<List<ShoppingItem>> _getServerItems(String uid) async {
    final collection = _shoppingCollection(uid);

    final snapshot = await collection.get(
      const GetOptions(source: Source.server),
    );

    _requireAuthenticatedUser(uid);

    if (snapshot.metadata.isFromCache || snapshot.metadata.hasPendingWrites) {
      throw StateError('Shopping list data is not fully synchronized.');
    }

    return snapshot.docs.map((document) {
      return _decodeDocument(document.id, document.data());
    }).toList();
  }

  void _requireNoDuplicate({
    required Iterable<ShoppingItem> items,
    required String name,
    required String unit,
    String? excludeId,
  }) {
    final duplicate = findDuplicateItem(
      items: items,
      name: name,
      unit: unit,
      excludeId: excludeId,
    );

    if (duplicate != null) {
      throw DuplicateShoppingItemException(duplicate);
    }
  }

  Stream<ShoppingListSnapshot> watchItems(String uid) async* {
    final collection = _shoppingCollection(uid);

    await for (final snapshot in collection.snapshots(
      includeMetadataChanges: true,
    )) {
      _requireAuthenticatedUser(uid);

      final items = snapshot.docs.map((document) {
        return _decodeDocument(document.id, document.data());
      }).toList();

      yield ShoppingListSnapshot(
        items: items,
        isFromCache: snapshot.metadata.isFromCache,
        hasPendingWrites: snapshot.metadata.hasPendingWrites,
      );
    }
  }

  String allocateItemId(String uid) {
    return _shoppingCollection(uid).doc().id;
  }

  Future<void> addItem({
    required String uid,
    required String itemId,
    required String name,
    required double quantity,
    required String unit,
    void Function()? requireActiveSession,
  }) {
    void requireActiveUser() {
      _requireAuthenticatedUser(
        uid,
        requireActiveSession: requireActiveSession,
      );
    }

    return _runMutation(uid, () async {
      final document = _shoppingDocument(uid, itemId);

      final item = ShoppingItem(
        itemId,
        name,
        quantity,
        unit,
        isPurchased: false,
      );

      final data = ShoppingItemFirestore.toFirestore(item);

      final items = await _getServerItems(uid);

      requireActiveUser();

      if (items.any((item) => item.id == itemId)) {
        throw ShoppingItemAlreadyExistsException(itemId);
      }

      _requireNoDuplicate(items: items, name: name, unit: unit);

      await _runTransaction((transaction) async {
        requireActiveUser();

        final existingDocument = await transaction.get(document);

        requireActiveUser();

        if (existingDocument.exists) {
          throw ShoppingItemAlreadyExistsException(itemId);
        }

        transaction.set(document, data);
      });
    }, requireActiveSession: requireActiveSession);
  }

  Future<void> updateItem({
    required String uid,
    required String itemId,
    required String name,
    required double quantity,
    required String unit,
    required ShoppingItem originalItem,
    void Function()? requireActiveSession,
  }) {
    void requireActiveUser() {
      _requireAuthenticatedUser(
        uid,
        requireActiveSession: requireActiveSession,
      );
    }

    return _runMutation(uid, () async {
      final document = _shoppingDocument(uid, itemId);

      if (originalItem.id != itemId) {
        throw ArgumentError(
          'The original shopping item ID must match '
          'the requested item ID.',
        );
      }

      final updatedItem = ShoppingItem(itemId, name, quantity, unit);

      final data = ShoppingItemFirestore.toFirestore(updatedItem);

      data.remove('isPurchased');

      final items = await _getServerItems(uid);

      requireActiveUser();

      await _runTransaction((transaction) async {
        requireActiveUser();

        final existingDocument = await transaction.get(document);

        requireActiveUser();

        if (!existingDocument.exists) {
          throw ShoppingItemNotFoundException(itemId);
        }

        final existingItem = _decodeDocument(
          existingDocument.id,
          existingDocument.data()!,
        );

        if (!hasSameEditableFields(originalItem, existingItem)) {
          throw StaleShoppingItemException(existingItem);
        }

        if (!existingItem.isPurchased) {
          _requireNoDuplicate(
            items: items,
            name: name,
            unit: unit,
            excludeId: itemId,
          );
        }

        transaction.update(document, data);
      });
    }, requireActiveSession: requireActiveSession);
  }

  /// Sets the purchase state of a shopping item and returns the item's
  /// purchase ID afterwards (see [ShoppingItem.purchaseId]).
  ///
  /// Checking an item off records a new purchase ID in the same transaction,
  /// so Pantry can add that purchase at most once. If the item is already
  /// purchased (for example a retry after a lost acknowledgement), nothing is
  /// written and the purchase ID already stored is returned, so the retried
  /// transfer reuses it. Unchecking clears the purchase ID and returns null.
  Future<String?> setPurchased({
    required String uid,
    required String itemId,
    required bool isPurchased,
    void Function()? requireActiveSession,
  }) async {
    String? purchaseId;

    void requireActiveUser() {
      _requireAuthenticatedUser(
        uid,
        requireActiveSession: requireActiveSession,
      );
    }

    await _runMutation(uid, () async {
      final document = _shoppingDocument(uid, itemId);

      final items = isPurchased ? <ShoppingItem>[] : await _getServerItems(uid);

      // Allocated once per call, so a transaction retry reuses it.
      final newPurchaseId = isPurchased ? allocateItemId(uid) : null;
      String? committedPurchaseId;

      requireActiveUser();

      await _runTransaction((transaction) async {
        // Firestore may retry the callback: keep only the last attempt.
        committedPurchaseId = null;
        requireActiveUser();

        final existingDocument = await transaction.get(document);

        requireActiveUser();

        if (!existingDocument.exists) {
          throw ShoppingItemNotFoundException(itemId);
        }

        final existingItem = _decodeDocument(
          existingDocument.id,
          existingDocument.data()!,
        );

        if (existingItem.isPurchased == isPurchased) {
          committedPurchaseId = existingItem.purchaseId;
          return;
        }

        if (!isPurchased) {
          _requireNoDuplicate(
            items: items,
            name: existingItem.name,
            unit: existingItem.unit,
            excludeId: itemId,
          );
        }

        transaction.update(document, {
          'isPurchased': isPurchased,
          'purchaseId': isPurchased ? newPurchaseId : FieldValue.delete(),
        });
        committedPurchaseId = newPurchaseId;
      });

      purchaseId = committedPurchaseId;
    }, requireActiveSession: requireActiveSession);

    return purchaseId;
  }

  Future<void> addMissingIngredients({
    required String uid,
    required List<Ingredient> ingredients,
    void Function()? requireActiveSession,
  }) {
    final requestedIngredients = List<Ingredient>.unmodifiable(ingredients);

    void requireActiveUser() {
      _requireAuthenticatedUser(
        uid,
        requireActiveSession: requireActiveSession,
      );
    }

    return _runMutation(uid, () async {
      // Validate all ingredients before writing.
      for (final ingredient in requestedIngredients) {
        ShoppingItemFirestore.toFirestore(
          ShoppingItem(
            'validation',
            ingredient.name,
            ingredient.quantity,
            ingredient.unit,
          ),
        );
      }

      for (final ingredient in requestedIngredients) {
        requireActiveUser();

        final items = await _getServerItems(uid);

        requireActiveUser();

        final existingItem = findDuplicateItem(
          items: items,
          name: ingredient.name,
          unit: ingredient.unit,
        );

        if (existingItem == null) {
          final itemId = allocateItemId(uid);

          final document = _shoppingDocument(uid, itemId);

          final newItem = ShoppingItem(
            itemId,
            ingredient.name.trim(),
            ingredient.quantity,
            ingredient.unit,
          );

          final data = ShoppingItemFirestore.toFirestore(newItem);

          await _runTransaction((transaction) async {
            requireActiveUser();

            final existingDocument = await transaction.get(document);

            requireActiveUser();

            if (existingDocument.exists) {
              throw ShoppingItemAlreadyExistsException(itemId);
            }

            transaction.set(document, data);
          });

          continue;
        }

        final document = _shoppingDocument(uid, existingItem.id);

        await _runTransaction((transaction) async {
          requireActiveUser();

          final existingDocument = await transaction.get(document);

          requireActiveUser();

          if (!existingDocument.exists) {
            throw ShoppingItemNotFoundException(existingItem.id);
          }

          final currentItem = _decodeDocument(
            existingDocument.id,
            existingDocument.data()!,
          );

          if (currentItem.isPurchased ||
              normalizeName(currentItem.name) !=
                  normalizeName(ingredient.name) ||
              normalizeShoppingUnit(currentItem.unit) !=
                  normalizeShoppingUnit(ingredient.unit)) {
            throw StaleShoppingItemException(currentItem);
          }

          if (currentItem.quantity >= ingredient.quantity) {
            return;
          }

          transaction.update(document, {'quantity': ingredient.quantity});
        });
      }
    }, requireActiveSession: requireActiveSession);
  }

  Future<void> deleteItem({
    required String uid,
    required String itemId,
    void Function()? requireActiveSession,
  }) {
    void requireActiveUser() {
      _requireAuthenticatedUser(
        uid,
        requireActiveSession: requireActiveSession,
      );
    }

    return _runMutation(uid, () async {
      final document = _shoppingDocument(uid, itemId);

      await _runTransaction((transaction) async {
        requireActiveUser();

        final existingDocument = await transaction.get(document);

        requireActiveUser();

        if (!existingDocument.exists) {
          throw ShoppingItemNotFoundException(itemId);
        }

        transaction.delete(document);
      });
    }, requireActiveSession: requireActiveSession);
  }
}
