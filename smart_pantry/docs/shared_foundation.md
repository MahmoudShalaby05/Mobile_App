# Shared Firebase and Riverpod foundation

The Firebase CLI verified project `smart-pantry-10613` and its default Firestore database. The Android application ID is `com.example.smart_pantry`. FlutterFire reused the Android registration `1:311411859125:android:425fe8ccfbd87dc97be8fc` to generate `lib/firebase_options.dart`, `android/app/google-services.json`, and the Flutter settings in `firebase.json`. Android is the configured Firebase target. Web, iOS, macOS, Windows, and Linux start in guest mode without Firebase.

## Dependencies

| Package | Declared | Resolved |
| --- | --- | --- |
| `firebase_core` | `^5.2.0` | `5.2.0` |
| `firebase_auth` | `^7.1.0` | `7.1.0` |
| `cloud_firestore` | `^7.2.0` | `7.2.0` |
| `flutter_riverpod` | `^3.5.0` | `3.5.0` |

## Startup and authentication state

`lib/main.dart` waits for Firebase initialization on Android, then enables authentication in `SmartPantryApp`. The router uses the first `authStateProvider` event to choose the existing login flow or the authenticated shell. Firebase Auth persists the native session across restarts. A logout or UID change replaces the navigator and resets the shell’s in-memory state, including the current tab and local demo edits. Non-Android targets still provide the local preview.

Email/password registration saves the full name to the Firebase Auth profile. The Account screen shows the Auth name and email and supports logout. A new account does not create a Firestore profile document or seed feature data. If the profile name cannot be saved, the account remains usable and the Account screen shows the email.

`lib/providers/firebase_providers.dart` exposes three providers:

- `firebaseAuthProvider` and `firestoreProvider` lazily resolve the default Firebase instances when read. Use them on a configured platform after initialization succeeds.
- `authStateProvider` wraps Firebase Auth's `authStateChanges()` in a `StreamProvider<User?>`. In a consumer or provider, use `ref.watch(authStateProvider)`. Handle loading and error states explicitly. The data value is null for a signed-out user and `user.uid` identifies a signed-in user's data.

For isolated tests, override `firebaseAuthProvider` or `firestoreProvider` in a provider container or scope. The original widget tests can continue to pump `SmartPantryApp` directly.

## Firestore paths and ownership

| Path | Owner | Provider contract |
| --- | --- | --- |
| `users/{uid}` | Member 1 | User profile document scoped to the signed-in UID |
| `users/{uid}/pantryItems/{itemId}` | Member 2 | `pantryItemsProvider` exposes the active user's inventory as `FoodItem` records |
| `users/{uid}/settings/notifications` | Member 3 | `expirationProvider` derives Use First from active-user Pantry data. The rules reserve this document path. Current reminder scheduling uses local Android notifications. |
| `users/{uid}/shoppingItems/{itemId}` | Member 4 | `currentShoppingItemsProvider` exposes the active user's Shopping snapshot. `shoppingUnpurchasedCountProvider` supplies Home independently of Pantry. |
| `users/{uid}/shoppingPendingKeys/{key}` | Member 4 | The candidate rules authorize reservations for a pending Shopping item's normalized identity |
| `users/{uid}/shoppingPurchaseEvents/{purchaseId}` | Member 4 | The candidate rules authorize durable purchase records and validated state transitions |
| `users/{uid}/mealPlans/{planId}` | Member 5 | `mealPlanRepositoryProvider(uid)` supplies the user's saved plans. `recipeMatchesProvider` derives recommendations from current Pantry stock. |

Production still uses the rules approved on November 28, 2026 for `smart-pantry-10613`, ruleset `3746ccac-54a6-4953-91de-59e833bc16ba`. It covers profiles, thumbnail validation, Pantry, Shopping items, notification settings, and meal plans. The repository candidate adds the two Shopping subcollections above and validates creation of canonical Pantry purchase batches. Ordinary Pantry CRUD and the other owner-scoped feature permissions remain available. An isolated comparison during Phase 07F.2 returned HTTP 403 for an ordinary Shopping add under a copy of the deployed rules and HTTP 200 under the repository candidate.

The candidate uses document lookups for reservations and a single-field purchase status query. The current paths need no new composite index with default indexing. Review and authorize the rules separately, then coordinate rollout with the compatible recovery code and historical-event policy. Use isolated Firebase emulators and synthetic accounts for Shopping write tests. [Firestore indexing](https://firebase.google.com/docs/firestore/query-data/index-overview)

The isolated regression suite checks owner CRUD, collection queries, cross-user and anonymous denial, and denied unapproved paths. It uses Auth emulator session tokens against the Firestore emulator.

Keep the existing model conventions. `FoodItem` and `ShoppingItem` use string IDs, names, units, and double quantities. `FoodItem` carries category, location, and an expiration date. `ShoppingItem` carries purchase state. Existing name normalization trims whitespace, folds case, and collapses internal whitespace. Coordinate ingredient names, compatible units, date semantics, and Firestore field serialization before integrating persistence.

## Shopping stock and purchase handoff

The authenticated shell uses `ShoppingFirestorePage.withStock(stock: ..., onPurchased: ...)`. It supplies `ShoppingStock.loading()` during loading or refresh, `ShoppingStock.unavailable()` after a failed Pantry read, and `ShoppingStock.known(items)` on success, including a genuinely empty list. The existing Shopping session controls list reads and mutations. Pantry recovery updates stock hints in place and Home continues to use the independent Shopping count. Guest Shopping keeps its in-memory list.

A check-off can finish while Pantry stock is loading or unavailable. Shopping returns a stable purchase ID, and the shell uses that ID to reconcile the committed event. The visible row never supplies the name, quantity, or unit for a Pantry batch. The shell displays the Shopping result separately from the Pantry outcome.

`pendingShoppingPurchasesProvider` exposes `AsyncValue<List<ShoppingPurchaseEvent>?>`. A signed-out session returns null. A confirmed empty list means there are no outstanding events in that snapshot. Loading and errors mean the result is unknown. The stream skips cached snapshots and snapshots with pending writes.

Use `shoppingMutationControllerProvider(session)` with the current `ShoppingSession` to call these APIs.

```dart
Future<ShoppingPurchaseEvent?> getPurchase({required String purchaseId});
Future<void> recordPurchaseFailure({
  required String purchaseId,
  required ShoppingPurchaseFailure failure,
});
Future<ShoppingPurchaseEvent?> stagePurchaseCompletion({
  required Transaction transaction,
  required String purchaseId,
});
```

1. **Discovery and restart.** The authenticated shell listens above the five tabs and reconciles each outstanding purchase ID once on first discovery in that session. The recovery page offers reloading after a discovery failure and retrying an unresolved transfer. Logout, a UID change, or a replaced Shopping session retires recovery state and open routes.
2. **Atomic handoff.** Call `pantryPurchaseTransferProvider` using the captured Shopping controller. The Pantry operation reads the canonical batch at `users/{uid}/pantryItems/purchase_<purchaseId>` before staging event completion. If creation is authorized, it uses the immutable committed event and writes the batch and completion together. If the canonical batch already exists, the same transaction completes the event while preserving the batch and its edits.
3. **Historical and new events.** The first attempt uses `createIfMissing: false`. A missing batch triggers a fresh server event check. If the event is still outstanding, the user may confirm that the food has never been transferred and choose **Confirm and add to Pantry**. **Not now** leaves it available for later review. The shell checks the same ID and session again before the transaction. Automatic creation is disabled for all missing batches because the contract has no trusted cutover marker and legacy clients can still write.
4. **Terminal results and retry.** A completed event remains terminal after the batch is edited or deleted. The shell rechecks the server after an uncertain acknowledgement and suppresses review if an event completed elsewhere. Retry uses the original purchase ID and only retains creation permission from an explicit confirmation in the same session. The supported failure codes are `unavailable`, `timeout`, and `interrupted`.
5. **Rules enforcement and rollout.** A new `purchase_<purchaseId>` batch requires an outstanding event for the same owner and completion in the same commit. The rules validate the committed name, quantity, normalized Pantry unit and required Pantry fields. Reconciliation preserves pre-existing batches and their edits. Manual Pantry CRUD and ordinary edits and deletes of completed batches remain available. Run the purchase-event emulator script when changing Shopping normalization or the Pantry payload because the rules check those fields.

   Retire incompatible builds in the controlled tester group and verify the current build on the Samsung using isolated emulators. The rules cannot verify a review-dialog confirmation or identify the writer of an ordinary Pantry document. Keep automatic creation disabled and leave ambiguous historical events for individual review. If incompatible installs cannot be excluded, stop rollout until a separately approved server-enforced boundary is available.

   With separate production authorization, re-read and back up the active rules. Deploy only Firestore rules to the `(default)` database of `smart-pantry-10613` and compare the released source with the reviewed file. Keep post-deployment checks read-only unless an isolated live write smoke test is separately approved. If verification fails, pause testing, redeploy the saved source, and verify the restored release. Leave existing accounts, documents, and historical purchase records intact.

Android debug compilation and automated Dart/Firebase emulator verification do not exercise native FlutterFire recovery. Run the supported Samsung acceptance flow with isolated test accounts and a reachable Auth and Firestore emulator once authorized. Cover check-off, app restart, offline and reconnect, concurrent review, and account switching.

See [Member 4's durable purchase contract](member4_shopping.md#18-m4-03-durable-purchase-contract) and [Firestore transaction ordering](https://firebase.google.com/docs/firestore/manage-data/transactions).

## Permanent account deletion prerequisites

Self-service email changes and permanent account deletion remain unavailable. The current Spark project has billing disabled and no approved durable deletion service. The deployed and candidate rules authorize access by UID. Neither version supplies a deletion-time write fence.

### Cleanup inventory for owner approval

The table lists the approved paths. Feature owners must confirm production records, any additional storage, and any background writers before the cleanup scope is approved.

| Owner | Known data | Confirmation needed |
| --- | --- | --- |
| Member 1 | Firebase Auth identity and `users/{uid}`, including the `profilePictureThumbnail` JPEG Blob. Display name and email also live on the Auth identity. | Confirm the profile schema and any retained deletion-job metadata. Coordinate retries and session invalidation. |
| Member 2 | `users/{uid}/pantryItems/{itemId}` | Confirm child paths and any import or sync writer that could repopulate pantry records. |
| Member 3 | `users/{uid}/settings/notifications` is the only approved document in `settings`. | Confirm any additional persisted preferences or scheduled notifications, and how to stop or clear them. |
| Member 4 | `users/{uid}/shoppingItems/{itemId}`, `users/{uid}/shoppingPendingKeys/{key}`, and `users/{uid}/shoppingPurchaseEvents/{purchaseId}` | Include all three collections in approved cleanup. Stop writers and recovery before removing reservations and terminal history. |
| Member 5 | `users/{uid}/mealPlans/{planId}` | Confirm child paths and any retained user-specific recipe or meal plan data outside this path. |

### Required execution and completion checks

1. Require recent email/password reauthentication and explicit confirmation. The deletion service must obtain the target UID and recent authentication time from the verified session. The app must discard an unsubmitted request if the signed-in UID changes. An accepted job stays bound to its original UID and continues independently of the app. Passwords must stay in the Auth reauthentication step.
2. Start or resume one durable job per UID. Block client reads and writes under the target UID with an approved rules change that also covers queued writes from offline devices. Feature owners must stop any background writers that can bypass client rules.
3. Delete and verify each approved path in bounded, retryable steps. Deleting the parent document leaves its subcollections intact. Record progress outside the profile tree so an interrupted job can resume after the profile is gone.
4. Delete the Auth identity only after cleanup is verified. Keep the access block in force for residual sessions. If data cleanup or Auth deletion fails, record the incomplete state and retry from the last verified step. Show completion only after both cleanup and identity removal are confirmed. The existing auth gate must retire the protected routes and previous UID state.
5. Verify retries, concurrent and offline writes, stale tokens, no access from another UID, and the Android Back behavior using disposable emulator identities before exposing a destructive action.

Firebase Auth and Firestore do not share an atomic delete transaction. Auth deletion revokes refresh tokens, but previously issued ID tokens can remain usable until expiry if access checks accept them. An identity deleted outside this workflow can also leave orphaned records that require authorized cleanup. A Firebase-hosted worker or the Delete User Data extension requires Blaze. The extension runs after Auth deletion, so it would still need an approved way to track cleanup completion. An alternative trusted backend and any rule changes require separate approval. Keep privileged credentials on the approved backend.

[Firestore deletion behavior](https://firebase.google.com/docs/firestore/manage-data/delete-data) · [Firebase session lifetime](https://firebase.google.com/docs/auth/admin/manage-sessions) · [Delete User Data extension](https://firebase.google.com/docs/extensions/official/delete-user-data) · [Firebase Functions and Extensions billing](https://firebase.google.com/docs/functions/faq-and-troubleshooting)

## Local Auth and Firestore verification

Run these commands from `smart_pantry`. The loopback-only configuration uses the demo project `demo-smart-pantry` and the repository’s proposed `firestore.rules`. It starts Auth on port 19099 and Firestore on port 18080.

```powershell
firebase.cmd emulators:exec --only auth,firestore --project demo-smart-pantry --config firebase.emulators.json "node test/firestore_emulator_test.mjs"
```

Run the deletion feasibility audit with disposable loopback identities.

```powershell
firebase.cmd emulators:exec --only auth,firestore --project demo-smart-pantry --config firebase.emulators.json "node test/account_deletion_emulator_test.mjs"
```
For interactive checks, start the emulators in one terminal, then run the Android build from a second terminal.

```powershell
firebase.cmd emulators:start --only auth,firestore --project demo-smart-pantry --config firebase.emulators.json
flutter run -d <android-emulator-id> --dart-define=USE_FIREBASE_EMULATORS=true
```

The debug flag selects a separate named Firebase app and routes both shared providers to the emulators through Android’s host address `10.0.2.2`. The demo app has a separate persistent Auth session. Stop the emulators when finished. Use local test credentials for signup, login, relaunch, logout, and account-switch checks. A normal Android build uses the existing project configuration.

## Adoption after merge

1. Run `flutter pub get` from `smart_pantry` and use a configured Android build or isolated provider overrides for development and tests. The generated client configuration is included. Account access is needed if you regenerate it with FlutterFire.
2. Watch `ref.watch(authStateProvider)` before starting feature queries. Wait for a signed-in `User` while authentication is settled, then use `user.uid` and obtain the shared Firestore instance with `ref.watch(firestoreProvider)`. Build document and collection references under `users/{uid}` using the table above. Use the local emulators for synthetic data and automated tests.
3. Key user-scoped providers by UID or rebuild them when the UID changes. Dispose old listeners and invalidate user-scoped caches on logout and account switch. Clear the displayed data while loading the next account and disregard stale in-flight results for the previous UID.
4. Pantry, Use First, Shopping, and Recipes with meal planning already use the shared shell. Coordinate composable purchase completion with Members 2 and 4. Before Android acceptance, verify permission and delivered-notification cleanup, reconnect and session restore, and recipe and meal-plan behavior on an authorized device. Phase 07F.3A verification is automated.

The Firebase plugin modules require Android SDK Platform 34 alongside the app's existing compile SDK. If Kotlin reports that the project and Pub cache have different roots on Windows, build with the project and Pub cache on the same drive.

## Mandatory before final Android distribution

The Android `release` build type currently uses the debug signing configuration. Replace it with the approved release signing configuration and verify the signed release artifact before distribution. Keep signing keys and credentials outside version control. The current milestone covers development and Android debug testing.
