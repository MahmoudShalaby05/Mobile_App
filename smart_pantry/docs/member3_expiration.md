# Member 3: Expiration monitoring, Use First and reminders

Branch: `feature/expiration-monitoring`, based on `main` at `6bb32f4`. Not committed yet.

## What it does

- Classifies every pantry item by whole calendar days remaining: **Fresh** (more than 3), **Expiring soon** (1–3), **Expires today** (0), **Expired** (past).
- Shows a Use First screen: every pantry item, soonest to expire first. Items on the same day are ordered by name, then by ID.
- Schedules local Android reminders at 09:00 local time, 3 days before, 1 day before and on the expiration day. Reminders stay in step with the pantry: deleting or consuming an item cancels them, changing its date reschedules them, and signing out or switching accounts removes the previous user's reminders.

## Data used

| Path | Access | Fields read |
| --- | --- | --- |
| `users/{uid}/pantryItems/{itemId}` | Read only, through Member 2's `pantryItemsProvider` | `id`, `name`, `quantity`, `unit`, `category`, `expirationDate` |

This feature writes nothing to Firestore. `users/{uid}/settings/notifications` is unused, because the reminder schedule is fixed.

Consumed and deleted items are both removed from `pantryItems`; there is no consumed field. Reminders react to the item leaving the stream, so both cases are covered without changes to Member 2's model.

## Public API: `lib/features/expiration/expiration.dart`

| Provider | Type | Purpose |
| --- | --- | --- |
| `expirationProvider` | `Provider<AsyncValue<List<ExpirationEntry>>>` | Signed-in pantry with status, in Use First order |
| `expirationReminderSyncProvider` | `AsyncNotifierProvider<ExpirationReminderSync, ReminderSyncResult>` | Keeps reminders in sync while watched |
| `expirationClockProvider` | `Provider<DateTime Function()>` | Current time (override in tests) |
| `reminderSchedulerProvider` | `Provider<ReminderScheduler>` | Notification backend (override in tests) |
| `remindersSupportedProvider` | `Provider<bool>` | True only on Android |
| `expirationReminderServiceProvider` | `Provider<ExpirationReminderService>` | Sync logic |

| Type | Constructor / members |
| --- | --- |
| `UseFirstPage` | `UseFirstPage({required List<FoodItem> items})`: unchanged signature, already used by `app.dart` tab 2. Works without a `ProviderScope` (guest mode). |
| `UseFirstScreen` | `const UseFirstScreen()`: loads the pantry itself, with loading, error and empty states. Page content, like `PantryScreen`. |
| `ExpirationEntry` | `item`, `daysRemaining`, `status`; `ExpirationEntry.of(FoodItem, DateTime today)` |
| `ExpirationStatus` | `fresh`, `expiringSoon`, `expiresToday`, `expired`, each with a `label` |
| Functions | `calendarDaysUntil`, `expirationStatusFor`, `daysRemainingLabel`, `useFirstEntries`, `countByStatus`, `planReminders`, `reminderNotificationId` |
| `ExpirationReminderSync` | `allowNotifications()`, `openNotificationSettings()` |
| `ReminderSyncResult` | `status` (`synced`, `signedOut`, `permissionDenied`, `unsupported`, `failed`), `scheduled`, `cancelled`, `error` |
| Widgets | `ExpirationItemCard(entry)`, `ExpirationStatusBadge(status)`, `ExpirationSummary(counts)`, `ReminderStatusBanner()` |

Member 2 APIs used: `pantryItemsProvider`, plus `pantryErrorMessage` for error text. Shared providers used: `authStateProvider`. No repository methods are called directly.

## Integration (app shell owner)

1. **Needed for reminders to stay correct on every tab.** This branch does not touch `lib/app.dart`. Add one import and this line in `_SessionAppState.build`, after `ref.watch(authStateProvider)`:
   ```dart
   import 'features/expiration/providers/expiration_provider.dart';
   // ...
   ref.listen(expirationReminderSyncProvider, (_, _) {});
   ```
   It keeps reminders in sync on every tab and clears them on sign-out. `listen` is used instead of `watch` so reminder updates never rebuild the app. Guest mode does not use `_SessionApp`, so it is unaffected. Without this line, reminders only re-sync while the Use First tab is open: an item deleted from the Pantry tab keeps its reminders until Use First is opened again. This was tested on the branch before being taken out, and all tests passed with it.
2. Optional: replace `UseFirstPage(items: pantry)` with `const UseFirstScreen()` for the signed-in Use First tab. The current call already works for guests and signed-in users.
3. Optional: the dashboard's urgent list uses `FoodItem.isExpiringSoon` (0–3 days), which leaves out expired items. To match Use First, use `expirationProvider` and filter `status != ExpirationStatus.fresh`.

## Dependencies added

| Package | Version | Why |
| --- | --- | --- |
| `flutter_local_notifications` | 23.0.4 | Scheduled local notifications on Android |
| `timezone` | 0.11.2 | `TZDateTime`, required by the plugin's scheduling API |

## Android configuration

- `AndroidManifest.xml`: `POST_NOTIFICATIONS` and `RECEIVE_BOOT_COMPLETED` permissions, plus the plugin's `ScheduledNotificationReceiver` and `ScheduledNotificationBootReceiver`.
- `android/app/build.gradle.kts`: core library desugaring (`desugar_jdk_libs:2.1.4`), and `compileSdk = maxOf(flutter.compileSdkVersion, 37)`. The plugin needs 37; this does not change `targetSdk` or runtime behavior.
- `android/settings.gradle.kts`: AGP 9.1.0 → 9.1.1. Flutter 3.50.1 refuses to build with 9.1.0, and the plugin requires 9.1.1.

No exact-alarm permission is needed, because reminders use inexact scheduling. On the device check, delivery was about 50 seconds after the scheduled time.

## Tests

| Command | Result |
| --- | --- |
| `flutter analyze` | 0 errors, 0 warnings. 54 info notes: 49 existed before, 5 are the same `material.dart` deprecation in new files |
| `flutter test` | 326 passed (274 existing + 52 new) |
| `tool/expiration_emulator_check.dart` on an Android 17 emulator with the Firebase emulators | All checks passed, including the permission-denied run |

New test files: `test/expiration_service_test.dart`, `test/expiration_reminders_test.dart`, `test/use_first_page_test.dart`, and the fake scheduler in `test/support/fake_reminder_scheduler.dart`. They cover 5 days, 3 days, tomorrow, today, yesterday, delete, consume, date change, an empty pantry, items with the same date, permission denied, sign-out, account switching, guest mode and the screen states.

The device check runs against the demo project `demo-smart-pantry`. It checks:
- Use First order and statuses read from Firestore.
- The real Android scheduler: 9 reminders scheduled, delete cancels, a date change reschedules, no duplicates.
- Sign-out clears reminders. User B sees only their own pantry, and the security rules deny B access to A's data.
- A real notification is delivered.

To run it:
```powershell
firebase emulators:start --only auth,firestore --project demo-smart-pantry --config firebase.emulators.json
adb shell pm grant com.example.smart_pantry android.permission.POST_NOTIFICATIONS
flutter run -t tool/expiration_emulator_check.dart
```

## Known limits

- Statuses are computed when the pantry changes or the screen rebuilds. They don't flip at midnight while the screen stays open.
- Tapping a reminder opens the app on its normal start screen. Opening Use First directly would need a navigation change in the app shell.
- The notification icon is the launcher icon. Android recommends a single-color small icon.
- Found during testing, outside this feature (`lib/main.dart`, app shell owner): after a run with `USE_FIREBASE_EMULATORS=true`, a normal `flutter run` on the same device opened still signed in as the emulator test account and showed emulator data from the local cache. The comment in `main.dart` says emulator sessions are isolated, but on this device they were not. Workaround: `adb shell pm clear com.example.smart_pantry` when switching between emulator mode and the real project.
- Gradle prints warnings, unrelated to this feature, that AGP 9.1.1, Gradle 9.3.1 and Kotlin 2.4.10 will soon be unsupported by Flutter.
