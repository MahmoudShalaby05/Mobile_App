import 'package:cloud_firestore/cloud_firestore.dart' show Transaction;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/recipes/recipe.dart';
import '../features/shopping/shopping_purchase_event.dart';
import '../features/shopping/shopping_repository.dart';
import '../models/shopping_item.dart';
import 'firebase_providers.dart';

/// Identifies a specific authenticated Shopping List session.
class ShoppingSession {
  final String uid;

  ShoppingSession({required this.uid});
}

/// Provides the shared Shopping List repository.
final shoppingRepositoryProvider = Provider<ShoppingRepository>((ref) {
  final firestore = ref.watch(firestoreProvider);
  final auth = ref.watch(firebaseAuthProvider);

  return ShoppingRepository(firestore: firestore, auth: auth);
});

/// Represents the current authenticated Shopping List session.
///
/// A null value represents a signed-out user.
final shoppingSessionProvider = Provider<AsyncValue<ShoppingSession?>>((ref) {
  final authState = ref.watch(authStateProvider);

  return authState.when(
    skipLoadingOnRefresh: false,
    skipLoadingOnReload: false,
    skipError: false,
    data: (user) {
      if (user == null) {
        return const AsyncData<ShoppingSession?>(null);
      }

      return AsyncData<ShoppingSession?>(ShoppingSession(uid: user.uid));
    },
    loading: () => const AsyncLoading<ShoppingSession?>(),
    error: (error, stackTrace) {
      return AsyncError<ShoppingSession?>(error, stackTrace);
    },
  );
});

/// Indicates that an operation belongs to an inactive session.
class ShoppingSessionInactiveException implements Exception {
  const ShoppingSessionInactiveException();

  @override
  String toString() {
    return 'The Shopping List session is no longer active.';
  }
}

/// Checks whether the requested session is still active.
///
/// Session identity is used instead of only comparing user IDs.
bool _isShoppingSessionActive(
  AsyncValue<ShoppingSession?> currentSession,
  ShoppingSession requestedSession,
) {
  return currentSession.when(
    skipLoadingOnRefresh: false,
    skipLoadingOnReload: false,
    skipError: false,
    data: (activeSession) {
      return identical(activeSession, requestedSession);
    },
    loading: () => false,
    error: (_, _) => false,
  );
}

/// Disables automatic retry for the Shopping List stream.
///
/// The interface provides an explicit retry action.
Duration? _shoppingItemsRetry(int retryCount, Object error) {
  return null;
}

/// Watches the Shopping List for a specific authenticated session.
final shoppingItemsProvider = StreamProvider.autoDispose
    .family<ShoppingListSnapshot, ShoppingSession>((ref, session) {
      final currentSession = ref.watch(shoppingSessionProvider);

      if (!_isShoppingSessionActive(currentSession, session)) {
        throw const ShoppingSessionInactiveException();
      }

      final repository = ref.watch(shoppingRepositoryProvider);

      return repository.watchItems(session.uid);
    }, retry: _shoppingItemsRetry);

final _sessionPurchases = StreamProvider.autoDispose
    .family<List<ShoppingPurchaseEvent>, ShoppingSession>((ref, session) {
      final repository = ref.watch(shoppingRepositoryProvider);
      return repository.watchPendingPurchases(
        uid: session.uid,
        requireActiveSession: () {
          if (!ref.mounted ||
              !_isShoppingSessionActive(
                ref.read(shoppingSessionProvider),
                session,
              )) {
            throw const ShoppingSessionInactiveException();
          }
        },
      );
    }, retry: _shoppingItemsRetry);

/// Observe only the current session. Never carry the previous session's
/// AsyncValue through an auth refresh, even when the UID is unchanged.
final pendingShoppingPurchasesProvider =
    Provider.autoDispose<AsyncValue<List<ShoppingPurchaseEvent>?>>((ref) {
      final state = ref.watch(shoppingSessionProvider);
      return state.when(
        skipLoadingOnRefresh: false,
        skipLoadingOnReload: false,
        loading: () => const AsyncLoading(),
        error: (error, stack) => AsyncError(error, stack),
        data: (session) => session == null
            ? const AsyncData(null)
            : ref.watch(_sessionPurchases(session)),
      );
    });

/// Exposes the current authenticated user's Shopping List.
///
/// Loading and error states are preserved.
/// A null value represents a signed-out user.
/// Previous session data is never returned as current data.
final currentShoppingItemsProvider =
    Provider.autoDispose<AsyncValue<ShoppingListSnapshot?>>((ref) {
      final sessionState = ref.watch(shoppingSessionProvider);

      return sessionState.when(
        skipLoadingOnRefresh: false,
        skipLoadingOnReload: false,
        skipError: false,

        loading: () => const AsyncLoading<ShoppingListSnapshot?>(),

        error: (error, stackTrace) {
          return AsyncError<ShoppingListSnapshot?>(error, stackTrace);
        },

        data: (session) {
          if (session == null) {
            return const AsyncData<ShoppingListSnapshot?>(null);
          }

          final itemsState = ref.watch(shoppingItemsProvider(session));

          return itemsState.when(
            skipLoadingOnRefresh: false,
            skipLoadingOnReload: false,
            skipError: false,

            loading: () => const AsyncLoading<ShoppingListSnapshot?>(),

            error: (error, stackTrace) {
              return AsyncError<ShoppingListSnapshot?>(error, stackTrace);
            },

            data: (snapshot) {
              return AsyncData<ShoppingListSnapshot?>(snapshot);
            },
          );
        },
      );
    });

/// Returns the number of unpurchased shopping items.
///
/// A successfully loaded empty list returns zero.
/// A signed-out user returns null.
/// Loading and error states are preserved.
final shoppingUnpurchasedCountProvider = Provider.autoDispose<AsyncValue<int?>>(
  (ref) {
    final shoppingState = ref.watch(currentShoppingItemsProvider);

    return shoppingState.when(
      skipLoadingOnRefresh: false,
      skipLoadingOnReload: false,
      skipError: false,

      loading: () => const AsyncLoading<int?>(),

      error: (error, stackTrace) {
        return AsyncError<int?>(error, stackTrace);
      },

      data: (snapshot) {
        if (snapshot == null) {
          return const AsyncData<int?>(null);
        }

        final count = snapshot.items.where((item) => !item.isPurchased).length;

        return AsyncData<int?>(count);
      },
    );
  },
);

/// Performs Shopping List mutations for an authenticated session.
class ShoppingMutationController {
  final ShoppingRepository _repository;
  final ShoppingSession _session;
  final bool Function() _isSessionActive;

  ShoppingMutationController({
    required this._repository,
    required this._session,
    required this._isSessionActive,
  });

  /// Rejects operations belonging to an inactive session.
  void _requireActiveSession() {
    if (!_isSessionActive()) {
      throw const ShoppingSessionInactiveException();
    }
  }

  /// Validates the session before and after a mutation.
  Future<void> _runMutation(Future<void> Function() operation) async {
    _requireActiveSession();

    try {
      await operation();
    } catch (_) {
      _requireActiveSession();
      rethrow;
    }

    _requireActiveSession();
  }

  /// Allocates a Firestore document ID for a new shopping item.
  String allocateItemId() {
    _requireActiveSession();

    return _repository.allocateItemId(_session.uid);
  }

  /// Adds a new shopping item.
  Future<void> addItem({
    required String itemId,
    required String name,
    required double quantity,
    required String unit,
  }) {
    return _runMutation(() {
      return _repository.addItem(
        uid: _session.uid,
        itemId: itemId,
        name: name,
        quantity: quantity,
        unit: unit,
        requireActiveSession: _requireActiveSession,
      );
    });
  }

  /// Updates editable fields using stale-edit protection.
  Future<void> updateItem({
    required String itemId,
    required String name,
    required double quantity,
    required String unit,
    required ShoppingItem originalItem,
  }) {
    return _runMutation(() {
      return _repository.updateItem(
        uid: _session.uid,
        itemId: itemId,
        name: name,
        quantity: quantity,
        unit: unit,
        originalItem: originalItem,
        requireActiveSession: _requireActiveSession,
      );
    });
  }

  /// Sets the explicit purchase state of a shopping item and returns its
  /// purchase ID afterwards (null once unchecked).
  Future<String?> setPurchased({
    required String itemId,
    required bool isPurchased,
  }) async {
    String? purchaseId;
    await _runMutation(() async {
      purchaseId = await _repository.setPurchased(
        uid: _session.uid,
        itemId: itemId,
        isPurchased: isPurchased,
        requireActiveSession: _requireActiveSession,
      );
    });
    return purchaseId;
  }

  Future<ShoppingPurchaseEvent?> getPurchase({
    required String purchaseId,
  }) async {
    _requireActiveSession();
    final event = await _repository.getPurchase(
      uid: _session.uid,
      purchaseId: purchaseId,
      requireActiveSession: _requireActiveSession,
    );
    _requireActiveSession();
    return event;
  }

  Future<void> recordPurchaseFailure({
    required String purchaseId,
    required ShoppingPurchaseFailure failure,
  }) => _runMutation(
    () => _repository.recordPurchaseFailure(
      uid: _session.uid,
      purchaseId: purchaseId,
      failure: failure,
      requireActiveSession: _requireActiveSession,
    ),
  );

  /// Call only inside Pantry's transaction after reading the batch.
  Future<ShoppingPurchaseEvent?> stagePurchaseCompletion({
    required Transaction transaction,
    required String purchaseId,
  }) async {
    _requireActiveSession();
    final event = await _repository.stagePurchaseCompletion(
      transaction: transaction,
      uid: _session.uid,
      purchaseId: purchaseId,
      requireActiveSession: _requireActiveSession,
    );
    _requireActiveSession();
    return event;
  }

  /// Adds missing recipe ingredients to the authenticated
  /// user's Shopping List.
  Future<void> addMissingIngredients({required List<Ingredient> ingredients}) {
    return _runMutation(() {
      return _repository.addMissingIngredients(
        uid: _session.uid,
        ingredients: ingredients,
        requireActiveSession: _requireActiveSession,
      );
    });
  }

  /// Deletes an existing shopping item.
  Future<void> deleteItem({required String itemId}) {
    return _runMutation(() {
      return _repository.deleteItem(
        uid: _session.uid,
        itemId: itemId,
        requireActiveSession: _requireActiveSession,
      );
    });
  }
}

/// Provides a mutation controller for a particular session.
///
/// Controller construction must not throw merely because authentication
/// changes while an old session is being torn down.
///
/// Every mutation still validates the active session before and after
/// asynchronous work. Disposed controllers cannot perform new mutations.
final shoppingMutationControllerProvider = Provider.autoDispose
    .family<ShoppingMutationController, ShoppingSession>((ref, session) {
      final repository = ref.watch(shoppingRepositoryProvider);

      var disposed = false;

      ref.onDispose(() {
        disposed = true;
      });

      return ShoppingMutationController(
        repository: repository,
        session: session,
        isSessionActive: () {
          if (disposed || !ref.mounted) {
            return false;
          }

          return _isShoppingSessionActive(
            ref.read(shoppingSessionProvider),
            session,
          );
        },
      );
    });
