# Member 4 — Smart Pantry Shopping List

## 1. Implementation status

- Feature branch: `feature/shopping-firestore`
- Final implementation commit: `d165bce`
- Feature integration commit: `6a57fa5`
- Status: Implemented, verified, pushed, and merged into `main`.

This module does not modify production `app.dart`, Dashboard, authentication, Recipes page, Firebase configuration, or security rules.

Production application integration remains the responsibility of Member 1, with Recipes integration coordinated with Member 5.

## 2. Implemented functionality

- Add, edit, and delete shopping items.
- Mark items as purchased or unpurchased.
- Validate item names and quantities.
- Prevent duplicate unpurchased items.
- Normalize equivalent unit names.
- Display matching, unexpired Pantry stock.
- Persist authenticated Shopping List data in Firestore.
- Isolate Shopping List data between user accounts.
- Handle authentication session changes.
- Provide reactive unpurchased item counts for the Dashboard.
- Accept missing recipe ingredients.
- Display loading, error, cached-data, pending-write, and empty states.
- Preserve compatibility with the existing local guest Shopping List.

## 3. Main implementation files

| File | Responsibility |
|---|---|
| `lib/models/shopping_item.dart` | Shopping Item model and unit normalization |
| `lib/features/shopping/shopping_item_firestore.dart` | Firestore serialization and validation |
| `lib/features/shopping/shopping_repository.dart` | Firestore CRUD, duplicate detection, and mutation handling |
| `lib/providers/shopping_providers.dart` | Riverpod providers and authentication session management |
| `lib/features/shopping/shopping_firestore_page.dart` | Authenticated Shopping List UI adapter |
| `lib/features/shopping/shopping_page.dart` | Shopping List user interface |
| `lib/features/shopping/add_shopping_item_dialog.dart` | Add and edit item dialogs |

## 4. Firestore structure

Shopping items are stored under:

```text
users/{uid}/shoppingItems/{itemId}
```

Each document contains:

| Field | Type |
|---|---|
| `name` | String |
| `quantity` | Number |
| `unit` | String |
| `isPurchased` | Boolean |

The document ID represents the Shopping Item ID and is stored separately from the document fields.

The repository uses the authenticated user's UID and validates authentication before performing operations.

Existing Firestore security rules provide owner-only access. No security rule changes are required.

## 5. Public providers

Import:

```dart
import 'package:smart_pantry/providers/shopping_providers.dart';
```

| Provider | Return type |
|---|---|
| `shoppingRepositoryProvider` | `Provider<ShoppingRepository>` |
| `shoppingSessionProvider` | `Provider<AsyncValue<ShoppingSession?>>` |
| `shoppingItemsProvider` | `StreamProvider.autoDispose.family<ShoppingListSnapshot, ShoppingSession>` |
| `currentShoppingItemsProvider` | `Provider.autoDispose<AsyncValue<ShoppingListSnapshot?>>` |
| `shoppingUnpurchasedCountProvider` | `Provider.autoDispose<AsyncValue<int?>>` |
| `shoppingMutationControllerProvider` | `Provider.autoDispose.family<ShoppingMutationController, ShoppingSession>` |

`ShoppingListSnapshot` exposes:

```dart
List<ShoppingItem> items;
bool isFromCache;
bool hasPendingWrites;
```

Use the session-aware providers for production integration rather than creating independent Shopping List state.

## 6. Shopping List page integration — Member 1

Import:

```dart
import 'package:smart_pantry/features/shopping/shopping_firestore_page.dart';
```

Public constructor:

```dart
const ShoppingFirestorePage({
  super.key,
  required List<FoodItem> pantry,
});
```

For authenticated users, mount:

```dart
ShoppingFirestorePage(
  pantry: pantryItems,
)
```

The page handles authenticated Shopping List state internally.

The page is intended to be mounted inside the existing application shell and scrolling layout.

For guest users, preserve the existing local `ShoppingPage` and its callbacks.

Do not use the local demo Shopping List as the authenticated user's source of truth.

## 7. Live Pantry integration — Members 1 and 2

Import Member 2's Pantry module:

```dart
import 'package:smart_pantry/features/pantry/pantry.dart';
```

Member 2 exposes:

```dart
pantryItemsProvider
```

Its type is:

```dart
StreamProvider<List<FoodItem>>
```

Watch the provider in the authenticated application shell:

```dart
final pantryState = ref.watch(pantryItemsProvider);
```

An integration example is:

```dart
pantryState.when(
  data: (items) => ShoppingFirestorePage(
    pantry: items,
  ),
  loading: () => const Center(
    child: CircularProgressIndicator(),
  ),
  error: (error, stackTrace) => const Center(
    child: Text('Unable to load pantry inventory.'),
  ),
)
```

Adapt the loading and error UI to the existing application shell.

Do not silently treat unavailable Pantry data as an empty inventory.

The shared `FoodItem` constructor, fields, and helper functions remain compatible with the Shopping List.

The Shopping List excludes expired Pantry items when calculating available stock.

## 8. Dashboard integration — Member 1

Watch:

```dart
final shoppingCountState =
    ref.watch(shoppingUnpurchasedCountProvider);
```

The provider returns:

```dart
AsyncValue<int?>
```

Interpret its state as follows:

| State | Meaning |
|---|---|
| `AsyncData(0)` | Successfully loaded; no unpurchased items |
| `AsyncData(n)` | Number of unpurchased items |
| `AsyncData(null)` | No authenticated Shopping List session |
| `AsyncLoading` | Shopping List count is loading |
| `AsyncError` | Shopping List count could not be loaded |

Do not display zero as a fallback for loading or error states.

The Dashboard and Shopping List should use the same underlying provider state so that purchasing, adding, and deleting items update the count reactively.

Preserve the existing local count calculation for guest users.

## 9. Recipes integration — Member 5

Import:

```dart
import 'package:smart_pantry/providers/shopping_providers.dart';
```

The mutation controller exposes:

```dart
Future<void> addMissingIngredients({
  required List<Ingredient> ingredients,
});
```

The existing recipe ingredient model is:

```dart
class Ingredient {
  const Ingredient(
    this.name,
    this.quantity,
    this.unit,
  );

  final String name;
  final double quantity;
  final String unit;
}
```

Obtain the active `ShoppingSession` from `shoppingSessionProvider`.

Watch the mutation controller for that session:

```dart
final controller = ref.watch(
  shoppingMutationControllerProvider(session),
);
```

When the user selects the Add Missing Ingredients action:

```dart
await controller.addMissingIngredients(
  ingredients: missingIngredients,
);
```

The caller should handle loading, success, and error feedback and perform navigation only when appropriate.

### Important provider lifecycle requirement

The mutation controller is session-scoped and auto-disposed.

Maintain an active provider subscription throughout the awaited operation. A one-time `ref.read` without an active subscription may allow the controller to be disposed before the operation finishes.

Member 1 may keep the controller watched in the authenticated application shell for the duration of the active session.

Do not reuse a controller from a previous authentication session.

### Recipe quantity rules

- Add a new item if no matching unpurchased item exists.
- If a matching unpurchased item exists, retain the greater quantity.
- Do not sum existing and requested quantities.
- Purchased items do not prevent adding a new unpurchased item.
- Matching uses normalized names and equivalent unit names.
- Different measurement scales are not converted.

Example:

Existing Shopping List: Milk, 2 L.

Missing recipe ingredient: Milk, 3 L.

Result: Milk, 3 L, rather than 5 L.

Member 5 should pass the calculated missing quantities, not the complete recipe ingredient quantities.

Member 5 should also account for equivalent Pantry unit labels when calculating recipe shortfalls.

## 10. Unit normalization

The shared function is:

```dart
normalizeShoppingUnit(String unit)
```

Equivalent units include:

| Accepted spellings | Normalized value |
|---|---|
| g, gram, grams | g |
| kg, kilogram, kilograms | kg |
| ml, milliliter, milliliters | ml |
| L, liter, liters | l |
| pcs, piece, pieces | pieces |

Normalization ignores case and surrounding whitespace.

This supports Member 2's full Pantry unit labels and the Shopping List's abbreviated units.

It does not convert between different measurement scales, such as grams and kilograms or milliliters and liters.

## 11. Authentication and session safety

The Shopping List uses the existing shared Firebase providers.

Each authenticated Shopping List session has its own session identity.

The implementation checks session validity around asynchronous operations and prevents inactive controllers from initiating further mutations.

Account switching and logout invalidate the previous Shopping List session.

An already-submitted Firestore transaction may still complete against its original account. Firestore security rules continue to enforce account ownership.

No automatic logout, session timeout, or additional authentication mechanism was introduced.

## 12. Dependencies

The module uses existing project dependencies:

- `firebase_auth`
- `cloud_firestore`
- `flutter_riverpod`

No new packages, Firebase projects, or production security rule changes were introduced.

## 13. Verification results

### Manual application verification

All 14 manual test cases passed on a physical Samsung Android phone using local Firebase Authentication and Firestore emulators.

Verified functionality included:

- Item creation and input validation.
- Duplicate prevention.
- Editing and deletion.
- Purchasing and unpurchasing.
- Reactive unpurchased item counts.
- Recipe missing ingredient additions.
- Repeated recipe additions.
- Equivalent piece-unit matching.
- Application restart persistence.
- Account isolation and account switching.

The temporary verification application was removed after testing.

These manual checks were performed before the final Pantry full-unit-label normalization correction.

### Automated verification

Earlier converter, repository, provider, and emulator verification passed.

Final combined application regression results:

- 248 tests passed.
- 1 test failed.
- No reported Shopping List test failures.

The failed test is:

```text
test/pantry_provider_test.dart
```

Test name:

```text
filtered pantry provider combines search, filters and sort
```

The investigation identified a pre-existing Pantry test assertion issue. The raw fixture stream emits Milk followed by Tomato, while the test expects Tomato followed by Milk before applying the sorting provider.

The relevant Pantry implementation and test were identical to `origin/main` at commit `7ac3e25`.

Member 2 should correct the raw-stream assertion. No Shopping List correction is required for this failure.

### Static analysis

```text
flutter analyze --no-pub
No issues found!
```

### Final code review

- Critical findings: 0.
- High-severity findings: 0.
- Medium-severity finding: Pantry unit-label mismatch, corrected.
- Low-severity finding: Malformed stored document recovery limitation, documented below.

## 14. Known limitations

- Firestore mutations are online-first.
- Duplicate prevention is not globally atomic across multiple devices.
- Recipe ingredient additions are sequential and may partially complete if an operation fails.
- Malformed stored Shopping List documents may prevent the collection from loading and block operations that scan the collection.
- Retrying does not repair malformed stored documents.
- Unit normalization does not perform measurement-scale conversion.
- Guest Shopping List data remains local.
- Production Dashboard, Pantry, Shopping List navigation, and Recipes integration require the responsible members to connect the exposed interfaces.

The production application entry point was not modified or verified as part of the isolated Shopping List UI testing.

## 15. Remaining team integration responsibilities

### Member 1

- Mount `ShoppingFirestorePage` for authenticated users.
- Preserve the existing local Shopping List for guest users.
- Supply live Pantry inventory.
- Connect the Dashboard count provider.
- Maintain appropriate session-scoped provider subscriptions.
- Handle loading and error states.
- Verify the combined production application.

### Member 2

- Correct the existing Pantry test assertion failure.

### Member 5

- Connect the Add Missing Ingredients action to the Shopping mutation controller.
- Maintain an active controller subscription during asynchronous operations.
- Normalize equivalent Pantry unit labels when calculating recipe shortfalls.
- Handle operation feedback and navigation.

## 16. Delivery status

The Shopping List module is implemented, committed, pushed, and merged into remote `main`.

The feature branch is retained for reference.

Member 4's implementation is complete. Remaining production integration is coordinated with the responsible team members.

---

## 17. Final Application Integration Update — December 2026

### 17.1 Current implementation status

The Shopping List frontend and backend are now integrated into the normal authenticated Android application.

The application-shell integration was introduced by the existing team implementation in commit `ce4b0d4` and subsequently reviewed and verified by Member 4.

Earlier sections of this document describing pending application-shell integration represent the original implementation and handover stage. The current integration status is provided below.

### 17.2 Integration completion status

| Integration | Current status |
|---|---|
| Shopping List frontend | Complete |
| Shopping List Firestore backend | Complete |
| Firebase Authentication integration | Complete |
| Authenticated user Shopping storage | Complete |
| Dashboard Shopping counter | Complete |
| Live Pantry stock integration | Complete |
| Recipe-to-Shopping integration | Complete |
| Purchase-to-Pantry integration | Implemented and verified locally |
| Application restart persistence | Verified locally |
| Account separation | Verified locally |
| Production Shopping creation | Verified |
| Production Shopping editing | Verified |
| Production Shopping deletion | Verified |

### 17.3 Shared-file integration corrections

Following the integration review, limited corrections were introduced in the branch `feature/shopping-integration-fixes`.

The modified source files are:

- `lib/app.dart`
- `lib/features/dashboard/dashboard_page.dart`

The corrections improve equivalent-unit matching in the local Shopping flow and ensure that authenticated Dashboard data is not incorrectly labeled as demo data.

No additional changes were made to the Shopping repository, Shopping providers, Pantry implementation, Recipe implementation, authentication logic, Firebase configuration, security rules or dependencies.

### 17.4 Verification summary

The normal Android application was verified using both the local Firebase Emulator Suite and the production Firebase project `smart-pantry-10613`.

The planned authenticated Android integration scenarios passed.

Production verification confirmed successful Shopping creation, editing, deletion and Dashboard synchronization.

Static analysis completed with no issues.

The final read-only Codex review identified:

- Critical findings: 0
- High findings: 0
- Medium findings: 0
- Low findings: 1

The remaining low-severity finding concerns equivalent-unit display spelling in the local demo Shopping flow and is non-blocking.

### 17.5 Remaining limitations

- Local demo runtime verification was deferred because the Android authentication interface does not expose guest access.
- Production purchase-to-Pantry and recipe-write operations were not repeated after successful local verification.
- Comprehensive production security-rule enforcement was not independently verified.
- Existing repository concurrency and network-related limitations remain documented.
- The automatic opening of the Pantry form after marking a Shopping item as purchased remains a usability improvement opportunity for future team discussion.

These limitations do not block the tested authenticated Shopping workflows.

### 17.6 Detailed integration report

For the complete shared-file modification report, verification results, teammate impact assessment and deferred improvements, refer to:

[Member 4 — Shopping List Integration Review and Modification Report](member4_integration_report.md)

### 17.7 Final delivery status

The Shopping List frontend and backend implementation is complete.

The authenticated application integration has been successfully verified in the tested scenarios.

The integration corrections and supporting documentation are ready for final Git delivery and team review.

## 18. M4-03 durable purchase contract

**Integration status.** Shopping records intent. Pantry and the shell still use
the existing `ValueChanged<ShoppingItem>? onPurchased` callback. It can insert
a batch without completing an event. No recovery worker is enabled. A pending
event from this period can therefore represent a purchase already transferred
and subsequently consumed. Never automatically replay these events.

### Storage and lifecycle

The event path is `users/{uid}/shoppingPurchaseEvents/{purchaseId}`.
The two IDs come from the path. Shopping allocates the existing Firestore auto
ID once outside the transaction callback. A false-to-true transition checks
that the event is absent, reads the reservation, then atomically updates
`shoppingItems/{shoppingItemId}`, releases only its owned `shoppingPendingKeys`
document and creates the event from the transaction's Shopping snapshot.

| Field | Firestore type | Contract |
|---|---|---|
| schemaVersion | integer | Required, 1 |
| shoppingItemId | string | Required original item ID |
| name, unit | string each | Required nonblank original display values |
| quantity | number | Required positive finite original quantity |
| createdAt | timestamp | Required server creation time |
| status | string | Required, pending, retryableFailure or completed |
| lastErrorCode | string | Required only for retryableFailure, one of unavailable, timeout, interrupted |
| completedAt | timestamp | Required only for completed, server completion time |
| pantryItemId | string | Required only for completed, `purchase_<purchaseId>` |

All fields other than status and its conditional fields are immutable.
Pending and retryableFailure can move to retryableFailure or completed.
Completion clears lastErrorCode and is terminal. Never persist raw errors.
The event exposes `uid`, `purchaseId`, `item` (a purchased ShoppingItem),
`createdAt`, `status`, `failure`, `completedAt` and `pantryItemId`. Dates are UTC.

Repeated checks preserve the stored ID, including null on legacy items.
Unchecking clears the item's ID. Deleting or editing Shopping items never
changes history. A genuine repurchase gets a new ID. Never backfill a missing
event from a checked item or infer transfer status from a missing Pantry batch.

### Public Dart API

`lib/features/shopping/shopping_purchase_event.dart` defines
`ShoppingPurchaseStatus { pending, retryableFailure, completed }` and
`ShoppingPurchaseFailure { unavailable, timeout, interrupted }`.
In `lib/providers/shopping_providers.dart`, watch
`pendingShoppingPurchasesProvider` for `AsyncValue<List<ShoppingPurchaseEvent>?>`.
Null means signed out. An empty list means no outstanding events in a confirmed
snapshot. Loading or error is unknown. Cached snapshots and pending local writes
are skipped. Do not treat the last snapshot as authority to apply a transfer.

Use `shoppingMutationControllerProvider(session)` for these methods.

```dart
Future<String?> setPurchased({required String itemId, required bool isPurchased});
Future<ShoppingPurchaseEvent?> getPurchase({required String purchaseId});
Future<void> recordPurchaseFailure({
  required String purchaseId, required ShoppingPurchaseFailure failure,
});
Future<ShoppingPurchaseEvent?> stagePurchaseCompletion({
  required Transaction transaction, required String purchaseId,
});
```

The underlying `ShoppingRepository` in
`lib/features/shopping/shopping_repository.dart` exposes these signatures.

```dart
Future<String?> setPurchased({
  required String uid, required String itemId, required bool isPurchased,
  void Function()? requireActiveSession,
});
Stream<List<ShoppingPurchaseEvent>> watchPendingPurchases({
  required String uid, required void Function() requireActiveSession,
});
Future<ShoppingPurchaseEvent?> getPurchase({
  required String uid, required String purchaseId,
  required void Function() requireActiveSession,
});
Future<void> recordPurchaseFailure({
  required String uid, required String purchaseId,
  required ShoppingPurchaseFailure failure,
  required void Function() requireActiveSession,
});
Future<ShoppingPurchaseEvent?> stagePurchaseCompletion({
  required Transaction transaction, required String uid,
  required String purchaseId, required void Function() requireActiveSession,
});
```

The guard must throw for a disposed or obsolete session. Use the controller
to supply it. Authentication must also match the UID. A server lookup returns
null for a missing event. Failure recording and staging reject missing events.
Invalid data raises FormatException. Do not turn lookup or permission errors
into an empty result. A late failure on a completed event is a no-op.

### Layla's Pantry transaction

1. Use the same authenticated Firestore instance and captured Shopping session.
   Read `users/{uid}/pantryItems/purchase_<purchaseId>` and all other Pantry
   inputs inside the transaction before staging any writes. Current
   `PantryService.purchaseDocumentId` uses an underscore. The older
   `origin/Pantry_feature` used a hyphen. Confirm the canonical path and
   reconcile any alternate historical IDs before enabling recovery.
2. Call `controller.stagePurchaseCompletion(transaction: tx, purchaseId: id)`
   for the final read. Null means completed. Return without writing anything,
   even if the batch was subsequently deleted. Otherwise the returned event
   contains the original snapshot and completion is staged in this transaction.
3. Confirm a known matching batch without overwriting edits, or create the
   intended batch from `event.item` using the purchase date for shelf life.
   Only create when the coordinated handover proves this event eligible.
   Throw on uncertainty, invalid input or session loss so the transaction
   aborts. Never catch an error and commit only the staged completion.
4. Do not call the current standalone `addPurchasedFoodItem` inside this
   transaction. It starts a separate write. Allow transaction retries and
   publish success only after commit. A completed event survives batch deletion.

### Member 1 and Firebase handover

- Keep the controller listened to during the operation. Bind work to session
  identity and UID, cancel on account change and suppress obsolete results.
  Recheck the event inside every transaction. Deduplicate concurrent UI actions
  and use bounded retry or explicit user retry. Show pending separately from
  confirmed transfers. Never recheck the Shopping item to retry.
- Retire the old callback writer and its retry actions before enabling a new
  writer. Agree on a reliable cutover marker or new schema version for eligible
  events, including older deployed clients. Review ambiguous historical and
  transition-period purchases manually. No exactly-once effect is guaranteed
  during the current callback period.
- The Firebase owner must review, test and deploy the event rules before
  releasing the client. Creation checks the Shopping transition, completion
  requires the canonical batch after commit, and client deletion is denied.
  Existing Shopping write permissions remain unchanged, so old or direct
  writers can still omit events. Agree on receipt retention and include
  events and pending keys in privileged account cleanup. Parent deletion
  alone does not clear subcollections. No deployment or cleanup is automatic.
