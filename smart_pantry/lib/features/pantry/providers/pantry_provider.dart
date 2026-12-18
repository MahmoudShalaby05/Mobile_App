import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../models/food_item.dart';
import '../../../providers/firebase_providers.dart';
import '../pantry_query.dart';
import '../services/pantry_purchase_transfer.dart';
import '../services/pantry_service.dart';

/// Firestore-backed pantry API scoped to the signed-in user.
final pantryServiceProvider = Provider<PantryService>((ref) {
  return PantryService(
    auth: ref.watch(firebaseAuthProvider),
    firestore: ref.watch(firestoreProvider),
  );
});

/// Moves recorded Shopping purchases into the pantry, safe to retry after an
/// app restart. See [PantryPurchaseTransfer].
final pantryPurchaseTransferProvider = Provider<PantryPurchaseTransfer>((ref) {
  return PantryPurchaseTransfer(
    firestore: ref.watch(firestoreProvider),
    pantry: ref.watch(pantryServiceProvider),
  );
});

/// UID of the signed-in user, or null while signed out, loading, or when
/// Firebase is unavailable. Pantry view state rebuilds when it changes so one
/// account's search and filters never carry over to the next.
final _pantryUserIdProvider = Provider<String?>((ref) {
  return ref.watch(authStateProvider.select((session) => session.value?.uid));
});

/// Real-time pantry stream for the active UID.
///
/// Signed-out sessions emit [PantryUnauthenticatedException]. When Firebase is
/// not configured (guest mode on web/desktop) the error is a [PantryException]
/// with [pantryUnavailableMessage]; nothing is saved remotely. Other members
/// should watch this provider and read [FoodItem] fields they need:
/// - Member 3: [FoodItem.id], [FoodItem.name], [FoodItem.expirationDate]
/// - Member 4: [FoodItem.id], [FoodItem.name], [FoodItem.quantity], [FoodItem.unit]
/// - Member 5: [FoodItem.name], [FoodItem.quantity], [FoodItem.unit]
final pantryItemsProvider = StreamProvider<List<FoodItem>>((ref) {
  final session = ref.watch(authStateProvider);
  return session.when(
    data: (user) {
      if (user == null) {
        return Stream.error(const PantryUnauthenticatedException());
      }
      return ref.watch(pantryServiceProvider).watchFoodItems();
    },
    loading: () => const Stream.empty(),
    error: (error, stackTrace) => Stream.error(
      error is PantryException
          ? error
          : PantryException(pantryErrorMessage(error), cause: error),
      stackTrace,
    ),
  );
});

class PantrySearchQuery extends Notifier<String> {
  @override
  String build() {
    ref.watch(_pantryUserIdProvider);
    return '';
  }

  void setQuery(String value) => state = value;

  void clear() => state = '';
}

final pantrySearchQueryProvider =
    NotifierProvider<PantrySearchQuery, String>(PantrySearchQuery.new);

class SelectedPantryCategory extends Notifier<String?> {
  @override
  String? build() {
    ref.watch(_pantryUserIdProvider);
    return null;
  }

  void select(String? value) => state = value;

  void clear() => state = null;
}

final selectedCategoryProvider =
    NotifierProvider<SelectedPantryCategory, String?>(
      SelectedPantryCategory.new,
    );

class SelectedStorageLocation extends Notifier<String?> {
  @override
  String? build() {
    ref.watch(_pantryUserIdProvider);
    return null;
  }

  void select(String? value) => state = value;

  void clear() => state = null;
}

final selectedStorageLocationProvider =
    NotifierProvider<SelectedStorageLocation, String?>(
      SelectedStorageLocation.new,
    );

class PantrySortSelection extends Notifier<PantrySort> {
  @override
  PantrySort build() {
    ref.watch(_pantryUserIdProvider);
    return PantrySort.expirationDate;
  }

  void select(PantrySort value) => state = value;
}

final pantrySortProvider = NotifierProvider<PantrySortSelection, PantrySort>(
  PantrySortSelection.new,
);

/// IDs of pantry items whose delete request is still running.
class PantryPendingDeletes extends Notifier<Set<String>> {
  @override
  Set<String> build() {
    ref.watch(_pantryUserIdProvider);
    return const <String>{};
  }

  /// Deletes [item] from the signed-in user's pantry.
  ///
  /// Returns false without contacting Firestore when a delete for the same
  /// item is already running. Errors are rethrown as reported by
  /// [PantryService.deleteFoodItem].
  Future<bool> delete(FoodItem item) async {
    if (state.contains(item.id)) return false;
    state = {...state, item.id};
    try {
      await ref.read(pantryServiceProvider).deleteFoodItem(item.id);
      return true;
    } finally {
      if (ref.mounted) state = {...state}..remove(item.id);
    }
  }
}

final pantryPendingDeletesProvider =
    NotifierProvider<PantryPendingDeletes, Set<String>>(
      PantryPendingDeletes.new,
    );

/// Search, filters, and sort applied to the live pantry list.
final filteredPantryItemsProvider = Provider<AsyncValue<List<FoodItem>>>((ref) {
  final query = ref.watch(pantrySearchQueryProvider);
  final category = ref.watch(selectedCategoryProvider);
  final location = ref.watch(selectedStorageLocationProvider);
  final sort = ref.watch(pantrySortProvider);
  return ref.watch(pantryItemsProvider).whenData(
    (items) => applyPantryView(
      items: items,
      query: query,
      category: category,
      storageLocation: location,
      sort: sort,
    ),
  );
});
