/// Member 2 public API for Smart Pantry inventory.
///
/// Firestore path: `users/{uid}/pantryItems/{foodItemId}`
///
/// Providers
/// - [pantryServiceProvider] → [PantryService]
/// - [pantryPurchaseTransferProvider] → [PantryPurchaseTransfer]
/// - [pantryItemsProvider] → `AsyncValue<List<FoodItem>>` (real-time)
/// - [filteredPantryItemsProvider] → `AsyncValue<List<FoodItem>>`
/// - [pantrySearchQueryProvider] → `String`
/// - [selectedCategoryProvider] → `String?`
/// - [selectedStorageLocationProvider] → `String?`
/// - [pantrySortProvider] → [PantrySort]
/// - [pantryPendingDeletesProvider] → `Set<String>` of item IDs being deleted
/// - [pantryErrorMessage] → user-facing text for any pantry error
///
/// Usage after a signed-in session:
/// ```dart
/// final pantry = ref.watch(pantryItemsProvider);
/// pantry.when(
///   loading: () => const CircularProgressIndicator(),
///   error: (error, _) => Text('$error'),
///   data: (items) => Text('${items.length} items'),
/// );
/// ```
///
/// Member 3 (expiration): `item.id`, `item.name`, `item.expirationDate`.
/// Member 4 (shopping): `item.id`, `item.name`, `item.quantity`, `item.unit`.
/// Member 5 (recipes): `item.name`, `item.quantity`, `item.unit`.
library;

export '../../models/food_item.dart';
export 'pantry_dev_app.dart';
export 'pantry_options.dart';
export 'pantry_query.dart';
export 'purchase_to_pantry.dart';
export 'providers/pantry_provider.dart';
export 'screens/add_food_screen.dart';
export 'screens/edit_food_screen.dart';
export 'screens/pantry_screen.dart';
export 'services/pantry_purchase_transfer.dart';
export 'services/pantry_service.dart';
export 'widgets/category_filter.dart';
export 'widgets/empty_pantry_state.dart';
export 'widgets/food_item_card.dart';
export 'widgets/food_search_bar.dart';
export 'widgets/storage_location_filter.dart';
