# Member 5 · Recipes integration and handover

The normal Smart Pantry **Recipes** tab includes the 24-recipe catalog, title and ingredient search, category and pantry filters, recipe details, the weekly planner, and Pantry Assistant. Users launch the app from `lib/main.dart`. The standalone Recipes preview was retired.

## Run the normal Android app against local Firebase

Start a Pixel emulator and run the Firebase emulators in one PowerShell window from the Flutter project directory.

```powershell
firebase.cmd emulators:start --only auth,firestore --project demo-smart-pantry --config firebase.emulators.json
```

In a second PowerShell window, launch the normal app.

```powershell
flutter run -d emulator-5554 --dart-define=USE_FIREBASE_EMULATORS=true
```

Sign in with a local emulator account. Open **Recipes**, choose a dish, and select **Add missing to shopping list**. Open details refresh as the Pantry changes. The app checks Pantry again before submitting and sends only the quantities still needed. A confirmed write opens **Shopping**. If all ingredients are available, the recipe stays open and no Shopping write is made. A failed write leaves the recipe open for retry.

The baseline purchase workflow saves a checked-off ingredient directly to Pantry and offers **Edit** in the confirmation message. The prefilled screen is **Edit Food** and opens after the save. Return to Recipes or ask Pantry Assistant about the ingredient to see the live change.

Try **Ask Pantry Assistant** with “What expires first?” or “What can I make with spinach in 15 minutes?” Replies come from the active pantry and the bundled catalog. Chat history lasts for the open chat route. The weekly planner supports one recipe per calendar day, with replacement and removal. Guest sessions keep their own in-memory plan. Signed-in accounts use Firestore.

## Gemini on the Android emulator

Start the local Firebase emulators as above. In another PowerShell window, from the Flutter project directory, enter a Gemini API key at the masked prompt and run the loopback proxy.

```powershell
$geminiSecret = Read-Host 'Gemini API key' -AsSecureString
$env:GEMINI_API_KEY = [System.Net.NetworkCredential]::new('', $geminiSecret).Password
try { node --use-system-ca tool/pantry_gemini_proxy.mjs }
finally { Remove-Item Env:GEMINI_API_KEY -ErrorAction SilentlyContinue }
```

Run the Android app with `--dart-define=USE_FIREBASE_EMULATORS=true`. Open **Recipes → Ask Pantry Assistant**. Ask a question and then a follow-up such as “What am I missing?” The Flutter app sends the last four turns, current ingredient quantities and expiry offsets, and calculated recipe shortfalls. The proxy calls Gemini and returns a structured reply and an optional catalog recipe ID. The UI falls back to the bundled assistant with a message if Gemini is unavailable. Account IDs, profile information, and SQLite notes are excluded from the request.

The key lives in the local proxy process. The default model is `gemini-3.1-flash-lite`, which can be overridden using `GEMINI_MODEL` in the proxy terminal. This proxy listens on the host loopback and is intended for the emulator demo.

## Branch and shared changes

- **Working and review branch** `mahmoudsnew_branch`
- **Fetched main baseline** `a73ee46eff875ef4fdf0653fae821b66f67785be`
- **Reviewed Member 5 commits** `a0dbe01` (Recipes and Planner) and `9b27380` (Pantry Assistant)
- **Shell coordination** The user confirmed Member 1’s approval for the minimal `lib/app.dart` wiring. The dashboard retains its three starter recommendations and its existing statistics.
- **Scope** `lib/app.dart` mounts the feature, owns and disposes one guest meal-plan store, and routes successful handoffs to the existing Shopping tab. Its dashboard recipe details use the same result handling. UID-keyed navigation, auth forms, the theme, and Firebase initialization keep their baseline behavior.
- **Other owners** Recipes reads Member 2’s `pantryItemsProvider` and shared food fields. It uses the existing three-day expiration window and leaves Member 3’s screens and calculations in place. Member 4’s existing Shopping provider, controller, repository, fields, count, and purchase callback remain the source of Shopping behavior. The only shared production file changed is `lib/app.dart`.

## Interfaces and data

| API | Value or behavior |
| --- | --- |
| `RecipesFeature({onShoppingUpdated})` | Signed-in Recipes tab that reads the active Pantry and writes shortfalls through the existing Shopping controller |
| `RecipesFeature.guest({pantry, mealPlanner, addMissing, onShoppingUpdated})` | Guest Recipes tab. The handoff callback receives a `List<Ingredient>` and may return `void` or `Future<void>`. |
| `recipeCatalogProvider` | `List<Recipe>` with stable IDs, categories, serving counts, times, ingredients, and steps |
| `recipeMatchesProvider` | `AsyncValue<List<RecipeMatch>>` from the active user's pantry, or an empty list when signed out |
| `mealPlanRepositoryProvider(uid)` | `MealPlanRepository` scoped to the requested active UID |
| `mealPlanWeekProvider((repository: repository, monday: monday))` | `AsyncValue<List<PlannedMeal>>` for the week |
| `showRecipe(context, recipe, addMissing, ...)` | Opens live details for a signed-in `sessionUid` or a `guestPantry`. Calls `onShoppingUpdated` after a successful write and route dismissal. |
| `addRecipeShortfalls(container, uid, ingredients)` | Runs the existing `shoppingSessionProvider` and `shoppingMutationControllerProvider` flow through `ShoppingRepository.addMissingIngredients()` and propagates failure |

The feature reads `users/{uid}/pantryItems` and hands Shopping data to `users/{uid}/shoppingItems/{itemId}` through the shared repositories. Signed-in plans use `users/{uid}/mealPlans/{YYYY-MM-DD}` with the same `date` and `recipeId` strings. Matching aggregates compatible stock, uses older stock first, and ignores expired ingredients. Ingredient labels display **1 piece**, while stored units continue using the agreed values. The module requires no new packages.

## Review findings

| ID | Resolution |
| --- | --- |
| M5-01 | Full Recipes feature is reachable through the regular bottom tab. |
| M5-02 | Existing purchase-to-Pantry callback is preserved. The baseline saves immediately and exposes an Edit action. |
| M5-03 | The normal app supplies existing-account login, registration, logout, and UID-keyed navigation. The duplicate preview entry point was removed. |
| M5-04 | Recipe details and assistant replies use a shared singular display label for one piece. |
| M5-05 | Handoffs from Recipes and the dashboard keep details open on failure, support retry, and switch tabs on confirmed success. A stale session cannot navigate a new account. |
| M5-06 | This guide documents the current architecture, emulator commands, and verification. |
| NEW-M5-01 | Open details observe Pantry changes and recalculate at submission. Partial stock reduces the handoff quantity. Full stock skips Shopping entirely. Expired stock stays excluded and failed Pantry checks leave details open for retry. |

## Changed files

Relative to the reviewed commit `9b27380`:

- `lib/app.dart` mounts Recipes, retains the guest planner for the lifetime of the shell, and opens Shopping after a successful handoff.
- `lib/features/recipes/recipes_feature.dart`, `recipes_page.dart`, and `recipe_providers.dart` connect successful route results, retryable errors, and the existing Shopping session guard.
- `lib/features/recipes/recipe.dart` and `pantry_assistant.dart` share a quantity formatter for recipe and chat labels.
- `test/pantry_shell_test.dart` and `test/recipes_feature_test.dart` verify integration and update the failure assertion to require the detail screen to stay open.
- `docs/member5_recipes.md` records the handoff. `tool/recipes_preview.dart` was removed because the normal app now supplies the full feature.
- `docs/member5_evidence/` contains the six screenshots linked below.

Relative to `origin/main`, the branch also adds this guide, `meal_plan_repository.dart`, `pantry_assistant.dart`, `pantry_assistant_page.dart`, `recipe_providers.dart`, `recipes.dart`, `recipes_feature.dart`, and `weekly_meal_planner_page.dart` under `lib/features/recipes/`, plus `test/pantry_assistant_test.dart` and `test/recipes_feature_test.dart`. The modified baseline files are `lib/app.dart`, `test/pantry_shell_test.dart`, and `recipe.dart`, `recipe_catalog.dart`, `recipe_matcher.dart`, `recipe_presentation.dart`, and `recipes_page.dart` in the Recipes folder. The baseline has no deleted files.

## Reproduce regression checks

```powershell
flutter analyze --no-pub
flutter test --no-pub
node test/firestore_emulator_test.mjs
```

### Final automated results

Static analysis reported no issues. All **300 Flutter tests passed**. The local Firebase rules suite passed the Auth registration and login checks and **77 Firestore rules assertions**. The NEW-M5-01 tests cover live replenishment, expired stock, partial quantities, a fresh Pantry read before the stream catches up, failed reads, and account changes during a pending read. Earlier regressions cover retryable Shopping errors, meal restoration, and guest isolation.

## Android and Firestore evidence

Executed on Pixel 7 with the normal Android entry point and two disposable users in the local Firebase emulators.

For NEW-M5-01, a second local Firebase client added 80 g of spinach while the rice bowl details stayed open. The screen changed to **Ready to cook**, the Shopping action disappeared, and the Shopping collection stayed empty. Changing that batch to 30 g updated the open shortfall to 50 g. Submitting created exactly one Shopping entry for 50 g of spinach.

| Review checks | Executed result |
| --- | --- |
| INT-01–03, INT-25 | Built and launched `lib/main.dart`, signed in through the existing login screen, used the normal bottom navigation, and saw the dashboard move from two pending purchases to zero. |
| INT-04–05, INT-10 | Saved purchased items to Pantry, edited Chickpeas from 200 g to 220 g, and verified Use First listed expired Milk and upcoming Tomato and Spinach. The scramble still needed 50 ml Milk despite an expired carton in Pantry. The suite also runs add, edit, and delete tests for Pantry. |
| INT-06 | Added a temporary Shopping item, edited it from 1 to 2 kg, then deleted it through the existing Shopping controls. |
| INT-07–09, INT-15–17 | Opened the full 24-recipe tab and searched by title. The Soups filter returned four recipes and Uses expiring food narrowed that to Tomato and rice soup. The rice bowl passed Ready to cook after its missing items were saved. Pantry Assistant included the saved 220 g of Chickpeas in its answer. |
| INT-11–14 | Repeated the rice bowl handoff. Firestore kept both existing Shopping document IDs, raised Chickpeas from 100 to 200 g, and kept the existing 2 lemons. Checking off the two ingredients saved them to Pantry through the shell callback. The existing Edit screen opened prefilled for Chickpeas. |
| INT-18–21 | Added an omelette, replaced it with the rice bowl, removed it, then saved the rice bowl again. The plan was visible after restart. Account B showed its own Banana and Oats and an empty planner. Signing back into A restored the rice bowl. Local Firestore stored one dated meal document for A and denied six cross-account collection queries. |
| INT-22, INT-24 | Automated through the normal shell with controlled account transitions. A guest meal survived tab changes and was absent in the signed-in planner. A pending account A handoff could neither write nor navigate after switching to B. |
| INT-23 | Disconnected the Android emulator while recipe details were open. The Shopping write failed and left the missing ingredients and retry action visible. Restored connectivity and retried successfully. Both dashboard and Recipes failure paths also passed widget tests. |

The Firestore rules, deployed configuration, Shopping repository, purchase callback, and profile routes were inspected and remain at the fetched baseline. The checks used only local emulators. In one rapid transition away from Shopping during checkout, Lemon was marked purchased before its Pantry write ran. Unchecking, checking again, and waiting for the Pantry confirmation completed the save. The existing callback timing is a separate follow-up for the Pantry and Shopping owners.

[Normal Recipes tab](member5_evidence/recipes.png) · [Purchase saved to Pantry](member5_evidence/shopping-purchase.png) · [Pantry Assistant](member5_evidence/pantry-assistant.png) · [Planner after restart](member5_evidence/planner-after-restart.png) · [Account B planner](member5_evidence/account-b-planner.png) · [Retryable handoff](member5_evidence/retryable-handoff.png)
