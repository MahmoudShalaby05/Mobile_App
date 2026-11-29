import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/shopping/shopping_repository.dart';
import '../models/shopping_item.dart';
import 'firebase_providers.dart';

class ShoppingSession {
  final String uid;

  ShoppingSession({required this.uid});
}

final shoppingRepositoryProvider = Provider<ShoppingRepository>((ref) {
  final firestore = ref.watch(firestoreProvider);
  final auth = ref.watch(firebaseAuthProvider);

  return ShoppingRepository(firestore: firestore, auth: auth);
});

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

class ShoppingSessionInactiveException implements Exception {
  const ShoppingSessionInactiveException();

  @override
  String toString() {
    return 'The Shopping List session is no longer active.';
  }
}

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

Duration? _shoppingItemsRetry(int retryCount, Object error) {
  return null;
}

final shoppingItemsProvider = StreamProvider.autoDispose
    .family<ShoppingListSnapshot, ShoppingSession>((ref, session) {
      final currentSession = ref.watch(shoppingSessionProvider);

      if (!_isShoppingSessionActive(currentSession, session)) {
        throw const ShoppingSessionInactiveException();
      }

      final repository = ref.watch(shoppingRepositoryProvider);

      return repository.watchItems(session.uid);
    }, retry: _shoppingItemsRetry);

class ShoppingMutationController {
  final ShoppingRepository _repository;
  final ShoppingSession _session;
  final bool Function() _isSessionActive;

  ShoppingMutationController({
    required this._repository,
    required this._session,
    required this._isSessionActive,
  });

  void _requireActiveSession() {
    if (!_isSessionActive()) {
      throw const ShoppingSessionInactiveException();
    }
  }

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

  String allocateItemId() {
    _requireActiveSession();

    return _repository.allocateItemId(_session.uid);
  }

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
      );
    });
  }

  /// Updates the editable fields of an existing shopping item.
  ///
  /// The original item is supplied for stale-edit protection.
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
      );
    });
  }

  /// Sets the explicit purchase state of a shopping item.
  Future<void> setPurchased({
    required String itemId,
    required bool isPurchased,
  }) {
    return _runMutation(() {
      return _repository.setPurchased(
        uid: _session.uid,
        itemId: itemId,
        isPurchased: isPurchased,
      );
    });
  }

  /// Deletes an existing shopping item.
  Future<void> deleteItem({required String itemId}) {
    return _runMutation(() {
      return _repository.deleteItem(uid: _session.uid, itemId: itemId);
    });
  }
}

/// Provides a mutation controller for a particular session.
///
/// All controllers reuse the shared ShoppingRepository,
/// preserving its per-user mutation queue.
final shoppingMutationControllerProvider = Provider.autoDispose
    .family<ShoppingMutationController, ShoppingSession>((ref, session) {
      final currentSession = ref.watch(shoppingSessionProvider);

      if (!_isShoppingSessionActive(currentSession, session)) {
        throw const ShoppingSessionInactiveException();
      }

      final repository = ref.watch(shoppingRepositoryProvider);

      return ShoppingMutationController(
        repository: repository,
        session: session,
        isSessionActive: () {
          if (!ref.mounted) {
            return false;
          }

          return _isShoppingSessionActive(
            ref.read(shoppingSessionProvider),
            session,
          );
        },
      );
    });
