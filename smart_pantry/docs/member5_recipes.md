# Member 5 · Recipes and meal planning

The module browses 24 curated recipes and keeps the recipe catalog in typed Dart records. The existing build can keep using its three featured recipes with the existing `RecipesPage`, `showRecipe` and `matchRecipes` calls. The full catalog and planner are exposed via `RecipesFeature` for Member 1 to integrate.

## Pantry Assistant

Open **Ask Pantry Assistant** in the full Recipes feature. Try “What expires first?”, “What can I make with spinach in 15 minutes?”, or “What am I missing?” after a recommendation. The assistant recognizes pantry and recipe questions and answers from the active pantry and bundled catalog on the device. Signed-in replies use the existing live pantry provider, and guests use the demo inventory. Chat history lasts for the open chat session. **View recipe** opens the existing details and shopping handoff.

Embedding `RecipesFeature` or `RecipesFeature.guest` enables the assistant automatically. The lower-level `RecipesPage` also accepts an optional `onAssistant: VoidCallback?` for hosts that provide their own route. No new service, dependency, or Firebase collection is required.

## Integration for Member 1

Import `package:smart_pantry/features/recipes/recipes.dart`. Embed the feature inside the shell's Recipes scroll view.

```dart
// Signed-in Recipes tab
RecipesFeature(onShoppingUpdated: () => openShoppingTab());

// Guest Recipes tab. Create one MemoryMealPlanRepository per guest session,
// reuse it when switching tabs, and dispose it when the session ends.
RecipesFeature.guest(
  pantry: guestPantry,
  mealPlanner: guestMealPlanner,
  addMissing: addMissingToGuestList,
  onShoppingUpdated: () => openShoppingTab(),
);
```

The guest shopping callback receives a `List<Ingredient>` and may return `void` or `Future<void>`. It should update the guest cart and throw on failure. Navigation can be deferred to `onShoppingUpdated`. Signed-in writes already use Member 4's shopping controller. The detail screen waits for the write, disables repeated taps while it is pending, and keeps the shortfalls visible on failure. Member 4's existing merge keeps the higher outstanding quantity for the same normalized name and unit.

For the dashboard, use the first few results from `recipeMatchesProvider` or `matchRecipes(recipeCatalog, guestPantry)`. The original `starterRecipes` constant remains available for the current dashboard preview.

### Providers and public types

| API | Value or behavior |
| --- | --- |
| `recipeCatalogProvider` | `List<Recipe>` with stable IDs, categories, serving counts, times, ingredients and steps |
| `recipeMatchesProvider` | `AsyncValue<List<RecipeMatch>>` from the active user's pantry, or an empty list when signed out |
| `mealPlanRepositoryProvider(uid)` | `MealPlanRepository` for the requested UID, with writes and queries restricted to the active user |
| `mealPlanWeekProvider((repository: repository, monday: monday))` | `AsyncValue<List<PlannedMeal>>` for the given week |
| `WeeklyMealPlannerPage(repository:, matches:)` | Standalone seven-day planner with a recipe picker, replacement and removal |
| `RecipesPage(matches:, onOpen:, onPlanner:)` | Browse-only building block with optional planner action |
| `showRecipe(context, match, addMissing)` | Pushes recipe details and returns `Future<void>` |
| `addRecipeShortfalls(container, uid, ingredients)` | Saves through the existing Shopping session controller and returns `Future<void>` |

The matcher aggregates batches by explicit aliases and compatible units. It uses the oldest compatible food first, ignores expired food, and ranks cookable meals first, then dishes that use more expiring ingredients, the earliest expiry, and ingredient coverage. The default window includes today through three days from today. A plan chooses one recipe per calendar day. Planning leaves pantry stock and the shopping list as-is until the user takes a separate action.

Signed-in plans live at `users/{uid}/mealPlans/{YYYY-MM-DD}`. Each document has a `date` string equal to its ID and a `recipeId` string. There are no child collections or other user-specific recipe documents. An entry whose recipe ID was removed from the catalog can still be replaced or removed. Guest plans are in memory for the guest session.

Dependencies are Member 2's `pantryItemsProvider` and `FoodItem`, Member 4's `shoppingSessionProvider` and `shoppingMutationControllerProvider`, and Member 1's auth and Firestore providers. The existing Firestore rules authorize the meal plans path. This module adds no packages.

## Android preview

From the Flutter project directory, start the Pixel emulator in Android Studio's Device Manager, then run:

```powershell
flutter run -d emulator-5554 -t tool/recipes_preview.dart
```

The preview starts in guest mode with demo food. Try the rice bowl to send its chickpeas and lemon to Shopping. In the weekly planner, pick a recipe, switch weeks, return, then replace or remove the meal.

To verify the signed-in path, start the local Firebase emulators in a separate PowerShell window:

```powershell
firebase.cmd emulators:start --only auth,firestore --project demo-smart-pantry --config firebase.emulators.json
```

Then launch the Android preview using the local emulator flag:

```powershell
flutter run -d emulator-5554 -t tool/recipes_preview.dart --dart-define=RECIPES_FIREBASE_EMULATORS=true
```

Tap the account icon to create a disposable account and populate the demo pantry. That build connects only to local Auth and Firestore through the Android host address. Sign out and create a second account to check that the first account's plans are absent. The preview is a separate entry point for team testing.

## Regression checks

```powershell
flutter analyze
flutter test
```

The recipe suite checks catalog integrity, aliases and unit conversion, expiry ordering, repeated ingredients, week boundaries, meal mutations and failed shopping writes. Existing pantry and shopping integration tests still exercise the current production shell. This work is on `mahmoudsnew_branch` for review before merging.

The full Flutter suite passed all 286 tests. The existing Auth and Firestore emulator suite also passed registration and sign-in checks and 77 Firestore rules assertions, including UID isolation on meal plans.
