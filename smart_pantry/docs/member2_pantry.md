# Member 2 — Smart Pantry inventory

Branch: `Pantry_feature`

`lib/app.dart` mounts `PantryScreen` on the Pantry tab for signed-in users and passes their saved pantry to Home, Use First, Shopping, and Recipes. `lib/main.dart`, authentication, dashboard, Firebase providers, and security rules are unchanged.

## Providers and return types

| Provider | Type |
| --- | --- |
| `pantryServiceProvider` | `Provider<PantryService>` |
| `pantryItemsProvider` | `StreamProvider<List<FoodItem>>` |
| `filteredPantryItemsProvider` | `Provider<AsyncValue<List<FoodItem>>>` |
| `pantrySearchQueryProvider` | `NotifierProvider<PantrySearchQuery, String>` |
| `selectedCategoryProvider` | `NotifierProvider<SelectedPantryCategory, String?>` |
| `selectedStorageLocationProvider` | `NotifierProvider<SelectedStorageLocation, String?>` |
| `pantrySortProvider` | `NotifierProvider<PantrySortSelection, PantrySort>` |
| `pantryPendingDeletesProvider` | `NotifierProvider<PantryPendingDeletes, Set<String>>` |

Search, category, storage, sort, and pending-delete state reset whenever the signed-in UID changes, so one account's filters never carry over to the next.

`pantryErrorMessage(Object error)` turns any pantry, Firebase, or Riverpod-wrapped error into user-facing text. `pantryUnavailableMessage` is shown when Firebase is not initialized (guest mode on web and desktop).

UID comes from `authStateProvider` / `FirebaseAuth.currentUser`. Items live at `users/{uid}/pantryItems/{itemId}`.

## Public constructors

```dart
PantryService({
  required FirebaseAuth auth,
  required FirebaseFirestore firestore,
});

FoodItem({
  required String id,
  required String name,
  required double quantity,
  required String unit,
  required String category,
  required String location, // storageLocation is an alias of location
  required DateTime expirationDate,
  DateTime? dateAdded,
  String? notes,
});
```

`PantryService` methods: `addFoodItem`, `getFoodItems`, `updateFoodItem`, `deleteFoodItem`, `watchFoodItems`. They always use the signed-in UID.

## Integration example

```dart
import 'package:smart_pantry/features/pantry/pantry.dart';

final pantry = ref.watch(pantryItemsProvider);
// Member 3
// Riverpod 3: `value` is null while loading or on a first error.
for (final item in pantry.value ?? const <FoodItem>[]) {
  item.id;
  item.name;
  item.expirationDate;
}
```

## App shell

- Signed-in users (Android) see their Firestore pantry on every tab. Loading and errors are shown as such, never as an empty pantry.
- Guests (web and desktop) keep the in-memory demo `PantryPage`.
- The shell converts form units (Grams, Milliliters, Liters, Pieces) to the short units used by recipes before matching.
- Signed-in users use the saved shopping list (`ShoppingFirestorePage`). The Home count and "Add missing to shopping list" use it too. Guests keep the demo list.
- Checking a shopping item adds it to the pantry immediately, with no extra screen. `pantryItemForPurchase` (in `purchase_to_pantry.dart`) fills in what a shopping item lacks: if the pantry already has the same food, it copies the latest batch's category, storage, and shelf life; otherwise it uses Other, Refrigerator, and 7 days. A message confirms the add and offers **Edit** to correct those details. Each check adds a new batch. Unchecking never removes pantry items. If the pantry save fails, the item stays checked and the message says it was not added.

## Guest mode and error behavior

- Guest mode (web, desktop, Firebase not initialized): `pantryItemsProvider` emits a `PantryException` with `pantryUnavailableMessage`. `PantryScreen` shows that message and disables **Add food**. Nothing is saved, and no screen reports a save that did not happen.
- Signed out: `PantryUnauthenticatedException` ("Sign in to manage pantry items.").
- A document with missing required fields is skipped and logged instead of hiding the whole pantry. Malformed optional `dateAdded` or `notes` values are read as absent. The shared `FoodItem` model is unchanged; this handling lives in `PantryService`.
- Add and Edit report failures in a SnackBar and re-enable the form for a retry. A delete in progress replaces that item's delete button with a progress indicator.

## Verification

- Run `flutter analyze` and `flutter test` from `smart_pantry`. Pantry coverage is in `food_item_test`, `food_item_validators_test`, `pantry_query_test`, `pantry_service_test`, `pantry_provider_test`, `pantry_screen_test`, `add_food_screen_test`, and `pantry_regression_test`.
- Owner-only `pantryItems` rules are covered by the shared emulator suite (`test/firestore_emulator_test.mjs`, demo project only). The Dart service is tested against an in-memory `PantryDocumentStore`, because Firebase plugins need a device to run against the emulator.

## Isolated UI check

Pump `PantryFeatureHarness` under `ProviderScope` with `firebaseAuthProvider`, `authStateProvider`, `firestoreProvider` or `pantryServiceProvider` overrides. Do not edit production `app.dart` for that.

## Firestore rules

Existing rules already allow owner-only access:

```
match /pantryItems/{itemId} {
  allow read, write: if isOwner(uid);
}
```

No rules file change was made.

## Shared model note

The agreed `FoodItem.location` field is unchanged. `storageLocation` is a getter alias. `dateAdded` and `notes` are optional so existing constructors keep compiling.

## Dependencies

Uses existing `firebase_auth`, `cloud_firestore`, and `flutter_riverpod`. No new packages.
