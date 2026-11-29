import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../models/food_item.dart';
import '../../../providers/firebase_providers.dart';
import '../pantry_query.dart';
import '../services/pantry_service.dart';

/// Firestore-backed pantry API scoped to the signed-in user.
final pantryServiceProvider = Provider<PantryService>((ref) {
  return PantryService(
    auth: ref.watch(firebaseAuthProvider),
    firestore: ref.watch(firestoreProvider),
  );
});

/// Real-time pantry stream for the active UID.
///
/// Signed-out sessions emit [PantryUnauthenticatedException]. Other members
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
    error: (error, stackTrace) => Stream.error(error, stackTrace),
  );
});

class PantrySearchQuery extends Notifier<String> {
  @override
  String build() => '';

  void setQuery(String value) => state = value;

  void clear() => state = '';
}

final pantrySearchQueryProvider =
    NotifierProvider<PantrySearchQuery, String>(PantrySearchQuery.new);

class SelectedPantryCategory extends Notifier<String?> {
  @override
  String? build() => null;

  void select(String? value) => state = value;

  void clear() => state = null;
}

final selectedCategoryProvider =
    NotifierProvider<SelectedPantryCategory, String?>(
      SelectedPantryCategory.new,
    );

class SelectedStorageLocation extends Notifier<String?> {
  @override
  String? build() => null;

  void select(String? value) => state = value;

  void clear() => state = null;
}

final selectedStorageLocationProvider =
    NotifierProvider<SelectedStorageLocation, String?>(
      SelectedStorageLocation.new,
    );

class PantrySortSelection extends Notifier<PantrySort> {
  @override
  PantrySort build() => PantrySort.expirationDate;

  void select(PantrySort value) => state = value;
}

final pantrySortProvider = NotifierProvider<PantrySortSelection, PantrySort>(
  PantrySortSelection.new,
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
