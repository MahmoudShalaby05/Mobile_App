# Member 3: Expiration monitoring, Use First and reminders

Branch: `feature/expiration-monitoring`, up to date with `main` at `fb00adf`.

**Status:** integrated into the app shell and ready for review. Two points need the team before merging, see [Needs a decision](#needs-a-decision).

## What it does

- Classifies every pantry item by whole calendar days remaining: **Fresh** (more than 3), **Expiring soon** (1–3), **Expires today** (0), **Expired** (past).
- Shows a Use First screen: items that need attention first, then fresh items in a separate "Still fresh" section. Both are ordered soonest to expire first, then by name, then by ID.
- Schedules local Android reminders at 09:00 local time, 3 days before, 1 day before and on the expiration day. Reminders follow the pantry on every screen, without opening Use First.
- Updates statuses and reminders at midnight and when the app returns from the background.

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
| `calendarDayProvider` | `NotifierProvider<CalendarDay, DateTime>` | Today's local date. Changes at midnight and on resume |
| `expirationReminderSyncProvider` | `AsyncNotifierProvider<ExpirationReminderSync, ReminderSyncResult>` | Keeps reminders in sync; `app.dart` listens to it |
| `expirationClockProvider` | `Provider<DateTime Function()>` | Current time (override in tests) |
| `reminderSchedulerProvider` | `Provider<ReminderScheduler>` | Notification backend (override in tests) |
| `remindersSupportedProvider` | `Provider<bool>` | True only on Android |
| `expirationReminderServiceProvider` | `Provider<ExpirationReminderService>` | Sync logic |

| Type | Constructor / members |
| --- | --- |
| `UseFirstPage` | `UseFirstPage({required List<FoodItem> items})`: unchanged signature, already used by `app.dart` tab 2. Also works without a `ProviderScope`. |
| `UseFirstScreen` | `const UseFirstScreen()`: loads the pantry itself, with loading, error and empty states. Page content, like `PantryScreen`. |
| `ExpirationEntry` | `item`, `daysRemaining`, `status`, `needsAttention`; `ExpirationEntry.of(FoodItem, DateTime today)` |
| `ExpirationStatus` | `fresh`, `expiringSoon`, `expiresToday`, `expired`, each with a `label` |
| Functions | `calendarDaysUntil`, `expirationStatusFor`, `daysRemainingLabel`, `useFirstEntries`, `countByStatus`, `planReminders`, `reminderNotificationId` |
| `ExpirationReminderSync` | `allowNotifications()`, `openNotificationSettings()` |
| `ReminderSyncResult` | `status` (`synced`, `signedOut`, `permissionDenied`, `superseded`, `unsupported`, `failed`), `scheduled`, `cancelled`, `error` |
| Widgets | `ExpirationItemCard(entry)`, `ExpirationStatusBadge(status)`, `ExpirationSummary(counts)`, `ReminderStatusBanner()` |

Member 2 APIs used: `pantryItemsProvider`, plus `pantryErrorMessage` for error text. Shared providers used: `authStateProvider`. No repository methods are called directly.

## How it works

```text
authStateProvider ─┐
pantryItemsProvider ├─> expirationReminderSyncProvider ─> ExpirationReminderService ─> Android
calendarDayProvider ┘        ▲ listened to once by _SessionApp
```

### App shell integration (`lib/app.dart`)

- `_SessionApp` listens to `expirationReminderSyncProvider`. It sits above the login page and all tabs, so it stays active through sign-out and account switches. Listening does not rebuild the app, and Riverpod removes the listener with the widget.
- `_PantryShell` watches `calendarDayProvider`, so every tab shows the new day. To do so it became a `ConsumerStatefulWidget`, and `PantryScreen` is no longer created with `const`.

Every pantry change reaches the sync through Member 2's stream: add, edit, delete, consume, and Member 4's automatic Shopping-to-Pantry purchases. There is no second listener or sync system.

### Reminder lifecycle

Each sync compares the pending Android reminders with the planned ones. It cancels what no longer applies, reschedules what changed and leaves the rest alone, so nothing is duplicated. The permission prompt appears once by itself, when there is a first reminder to schedule. After that, the Use First banner offers it.

### Account isolation

Reminders belong to a user ID, not to "signed in":

1. Signing out cancels every reminder.
2. When the user ID changes, the previous user's reminders are cancelled **before** the new pantry is loaded. They stay cancelled if that pantry fails or never finishes loading. The same happens on the first sign-in after the app starts.
3. Work still running for the previous user stops before it schedules anything more.
4. While another account is loading, `expirationProvider` and "Allow notifications" ignore the pantry that Riverpod still retains from the previous account.

If the signed-in user's own pantry fails to load, their own reminders are kept.

### Date refresh

`calendarDayProvider` uses one timer, set for the next local midnight, and checks again on resume. Neither makes a database request. Days are whole local calendar days, so daylight-saving changes do not affect them.

## Use First and Dashboard definitions

All screens use the same calendar-day calculation. A test compares this feature's rules with the shared `FoodItem` rules from 5 days past to 8 days ahead.

| Days remaining | Status | Use First | Dashboard "Expiring soon" |
| --- | --- | --- | --- |
| Below 0 | Expired | Top section | Not counted |
| 0 | Expires today | Top section | Counted |
| 1–3 | Expiring soon | Top section | Counted |
| 4 or more | Fresh | "Still fresh" section | Not counted |

The Dashboard is unchanged. Its "Expiring soon" number covers today to 3 days, so it is higher than the "Expiring soon" chip in Use First when something expires today. "In pantry" counts every item, including expired ones.

## Needs a decision

1. **Use First (Member 1).** The original page showed only expired items and items expiring within three days. The Member 3 task asks for all active items ordered by date. The page now does both, with fresh items kept apart. To go back to attention items only, remove the "Still fresh" block in `use_first_page.dart`.
2. **`lib/app.dart` (Member 1).** This is a shared file. Please review the small change described above.

## Dependencies added

| Package | Version | Why |
| --- | --- | --- |
| `flutter_local_notifications` | 23.0.4 | Scheduled local notifications on Android |
| `timezone` | 0.11.2 | `TZDateTime`, required by the plugin's scheduling API |

### Flutter version

Flutter pins `test_api` exactly: every 3.47.x release needs 0.7.12, and every 3.50.x release needs 0.7.14. No lockfile can satisfy both. The lockfile on `main` matches 3.47.x. An earlier commit on this branch was made with 3.50.1 and moved `test_api`, `meta` and `vector_math`. These are back to the versions on `main`, so the lockfile now only adds the notification packages and their dependencies.

| Flutter | Dependencies | Analyze | Tests | Debug APK |
| --- | --- | --- | --- | --- |
| 3.47.9 (Dart 3.13.7) | Resolve with `--enforce-lockfile` | No issues | 375 passed | Builds |
| 3.50.1 (Dart 3.14.0) | Resolve, but `pub get` rewrites those three lockfile entries | 0 errors, 0 warnings | 375 passed | Builds |

Anyone on 3.50.x should not commit the rewritten `pubspec.lock`, or should use 3.47.x like the rest of the team.

## Android configuration

| Setting | Value | Why |
| --- | --- | --- |
| `compileSdk` | `maxOf(flutter.compileSdkVersion, 37)` | The plugin compiles against 37. `targetSdk` is unchanged |
| Desugaring | `desugar_jdk_libs:2.1.4` | Required by the plugin, which uses the same version |
| Android Gradle Plugin | 9.1.0 → 9.1.1 | The plugin uses 9.1.1, and Flutter 3.50.1 refuses 9.1.0. Flutter 3.47.x supports up to 9.2 |
| Gradle wrapper | 9.3.1, unchanged | Supported by AGP 9.1.1 |
| Kotlin | 2.4.0, unchanged | Supported by Flutter 3.47.x |

`AndroidManifest.xml` has the `POST_NOTIFICATIONS` and `RECEIVE_BOOT_COMPLETED` permissions, plus the plugin's `ScheduledNotificationReceiver` and `ScheduledNotificationBootReceiver`. Reminders use inexact scheduling, so no exact-alarm permission is needed.

## Modified files

| File | Change |
| --- | --- |
| `lib/app.dart` (shared) | Reminder sync listener and day refresh |
| `lib/features/expiration/**` | This feature |
| `pubspec.yaml`, `pubspec.lock` (shared) | Two notification packages |
| `android/settings.gradle.kts`, `android/app/build.gradle.kts`, `AndroidManifest.xml` (shared) | See above |
| `macos/`, `windows/` generated plugin files | Written by Flutter for the new plugin |
| `test/expiration_*.dart`, `test/use_first_page_test.dart`, `test/support/fake_reminder_scheduler.dart` | Tests |
| `tool/expiration_emulator_check.dart` | Device check |

Authentication, Dashboard, Pantry, Shopping, Recipes, Firebase configuration and security rules are not changed.

## Tests

Commands: `flutter pub get`, `flutter pub deps`, `flutter analyze`, `flutter test`, `flutter build apk --debug`. Results are in the Flutter version table. 352 of the tests existed before the app shell integration, and 23 are new.

`test/expiration_app_sync_test.dart` runs the real signed-in app shell. It covers add, edit, delete, purchase, sign-out, account switching, failed and stalled pantries, midnight, resume and the counts on Home and Use First. `test/expiration_reminders_test.dart` covers the race conditions.

### On an Android 17 emulator, with the local Firebase emulators

| Check | Result |
| --- | --- |
| `tool/expiration_emulator_check.dart`: schedule, cancel, reschedule, sign-out, second account, security rules | Passed, with the real app shell and without opening Use First |
| Same check with notifications blocked | Passed. Nothing is scheduled, and Use First shows the banner |
| Item added and checked off in Shopping | Added to the pantry. Its three reminders were scheduled |
| App process killed, then device rebooted | Reminders were kept |
| Reminder scheduled by the app for 09:00, app closed, after the reboot | "Tofu expires in 3 days" was delivered within 5 minutes |
| Use First left open across midnight | Changed from Fresh to Expiring soon without any input |
| Back from the background on a later day | Home showed the new days remaining |
| Normal app: log in, allow notifications, force-stop and reopen, log out, log in as another user | Reminders followed the signed-in user each time |

To run the device check:
```powershell
firebase emulators:start --only auth,firestore --project demo-smart-pantry --config firebase.emulators.json
adb shell pm grant com.example.smart_pantry android.permission.POST_NOTIFICATIONS
flutter run -t tool/expiration_emulator_check.dart
```

Not checked: a physical phone, a release build, and the production Firebase project. A pantry that fails to load after an account switch is covered by automated tests only.

## Known limits

- If the device clock or time zone is changed while the app stays in the foreground, the new date is picked up on the next resume.
- An already open detail or edit page is not refreshed at midnight. The tabs are.
- Expiration dates are stored as timestamps at local midnight. Moving to a time zone further west can show them a day earlier. This is part of the shared data model.
- If the account session itself fails to load, existing reminders are kept, because the app cannot tell who is signed in.
- Android's "Force stop" removes an app's reminders. They return when the app is opened.
- Tapping a reminder opens the app on its normal start screen. Opening Use First directly would need a navigation change in the app shell.
- The notification icon is the launcher icon. Android recommends a single-color small icon.
- Found during testing, outside this feature (`lib/main.dart`, app shell owner): after a run with `USE_FIREBASE_EMULATORS=true`, a normal `flutter run` on the same device opened still signed in as the emulator test account and showed emulator data from the local cache. The comment in `main.dart` says emulator sessions are isolated, but on this device they were not. Workaround: `adb shell pm clear com.example.smart_pantry` when switching between emulator mode and the real project.
- Signing out logs an unhandled `permission-denied` for `shoppingItems`: Firestore ends the shopping list stream before the app stops listening. It comes from the Shopping stream, not from this feature, and had no visible effect.
- On Flutter 3.50.1, Gradle prints warnings, unrelated to this feature, that AGP 9.1.1, Gradle 9.3.1 and Kotlin 2.4.10 will soon be unsupported by Flutter.
