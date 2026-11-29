# Member 2 — Smart Pantry inventory

Branch: `Pantry_feature`

This module does **not** change `lib/app.dart`, authentication, dashboard, Firebase providers, or security rules. Member 1 can mount `PantryScreen` in the pantry tab when ready.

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
for (final item in pantry.valueOrNull ?? const <FoodItem>[]) {
  item.id;
  item.name;
  item.expirationDate;
}
```

Replace the demo `PantryPage` in the shell with `const PantryScreen()` after a signed-in user is available. Keep guest mode on the existing demo page until that wiring is approved.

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
