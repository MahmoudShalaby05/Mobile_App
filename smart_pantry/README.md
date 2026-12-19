# Smart Pantry

Smart Pantry helps households reduce food waste. Keep track of what is in stock, use food before it expires, buy only what is missing, and plan meals around ingredients already on hand. The app was built for the CSC422 Food Waste Reduction & Smart Pantry project.

## Integrated features

| Owner | Module | What it does |
| --- | --- | --- |
| Member 1 | Account and Home | Register, sign in, reset or change a password, update a display name or profile picture, and sign out. Home shows live Pantry and Shopping counts, expiration priorities, and recipe previews. |
| Member 2 | Pantry | Add, edit, and remove food. Track quantities, units, storage locations, and expiration dates. Search, filter, and sort inventory. |
| Member 3 | Use First | See expired and soon-to-expire items before fresh stock. Android reminders follow Pantry changes and request notification permission where needed. |
| Member 4 | Shopping List | Add, edit, remove, and check off items. Recipe shortfalls can update the list, and purchases can create Pantry batches. |
| Member 5 | Recipes and meal planning | Match a 24-recipe catalog against usable Pantry stock, send missing ingredients to Shopping, and save meals for individual days. The Pantry Assistant uses bundled data. |

## Architecture

Flutter renders the application and Riverpod connects screens to session-aware state, repositories, and services. On Android, Firebase Auth controls access to the signed-in shell. Firebase keeps the native session across app restarts. The shell replaces the account's navigation state on logout or UID changes.

Cloud Firestore stores each account's data under `users/{uid}`. The profile document stores a thumbnail when one is set. Pantry, Shopping, and meal plans use the `pantryItems`, `shoppingItems`, and `mealPlans` subcollections. [Firestore rules](firestore.rules) enforce access by UID. Android expiration reminders are local device notifications. The desktop and web guest preview uses in-memory sample data that resets when the app restarts.

## Requirements

- **Flutter and Dart.** The lockfile requires Flutter 3.47.0 or newer and Dart 3.13.4 or newer within Dart 3. The verified toolchain used Flutter 3.47.5 and Dart 3.13.4.
- **Android.** Install SDK Platform 37 for the app and Platform 34 for the locked Firebase plugins, Build Tools 36.0.0, Android Platform Tools, and NDK 28.2.13676358. The app targets API 36 and supports API 24 and newer. The project uses Gradle Wrapper 9.3.1 and Android Gradle Plugin 9.1.1, which requires JDK 17 or newer. [Android Gradle Plugin compatibility](https://developer.android.com/build/releases/agp-9-1-0-release-notes#compatibility)
- **Locked packages.** Firebase Core 5.2.0, Firebase Auth 7.1.0, Cloud Firestore 7.2.0, Riverpod 3.5.0, Image Picker 1.2.4, Image 4.3.0, Local Notifications 23.0.4, and Timezone 0.11.2. See [pubspec.yaml](pubspec.yaml) and [pubspec.lock](pubspec.lock) for the full dependency set.
- **Firebase emulator tests.** Use Node.js 20 or newer, a Firebase CLI version compatible with that Node release, and JDK 21 or newer. The regression scripts use Node's built-in test utilities and fetch API. [Firebase CLI setup](https://firebase.google.com/docs/cli) · [Local Emulator Suite setup](https://firebase.google.com/docs/emulator-suite/install_and_configure)

## Project structure

```text
lib/main.dart                       Firebase setup and application entry point
lib/app.dart                        Session gate and tab shell
lib/features/                       Authentication, Home, Pantry, Use First, Shopping, Recipes
lib/providers/                      Shared Firebase and Shopping providers
lib/models/                         Shared food and Shopping item models
lib/theme/ and lib/widgets/         Shared styling and widgets
assets/                             Branding and food imagery
android/                            Android app and Gradle configuration
firestore.rules                     Firestore ownership and profile thumbnail rules
firebase.emulators.json             Loopback Auth and Firestore setup
test/                               Flutter tests and Node emulator regressions
tool/                               Android device test entry points
docs/                               Member handoff and shared foundation notes
```

## Set up and debug

From the repository root, open the Flutter project and resolve the locked dependencies.

```sh
cd smart_pantry
flutter doctor -v
flutter pub get --enforce-lockfile
```

For Android, connect an authorized USB-debugging device and select its ID explicitly. Use hot reload with `r` or hot restart with `R` in an existing Flutter debug session.

```sh
flutter devices
flutter run -d "<android-device-id>"
flutter build apk --debug
```

A normal Android debug run uses the checked-in Firebase client configuration and the team's live project. Run automated and data-changing acceptance checks with synthetic accounts in the isolated Firebase emulators.

## Firebase emulators

The demo project is `demo-smart-pantry`. The configuration binds Auth to `127.0.0.1:19099` and Firestore to `127.0.0.1:18080` and loads the checked-in rules. Run the isolated regression scripts from `smart_pantry`. In Windows PowerShell, use `firebase.cmd` if the script shim is blocked by execution policy.

```sh
firebase emulators:exec --only auth,firestore --project demo-smart-pantry --config firebase.emulators.json "node test/firestore_emulator_test.mjs && node test/profile_picture_rules_emulator_test.mjs && node test/account_deletion_emulator_test.mjs"
```

For interactive checks with an approved Android virtual device, start the Firebase emulators in one terminal and run the debug app in a second terminal.

```sh
firebase emulators:start --only auth,firestore --project demo-smart-pantry --config firebase.emulators.json
flutter run -d "<android-emulator-id>" --dart-define=USE_FIREBASE_EMULATORS=true
```

The flag selects a separate named Firebase app, disables demo Firestore persistence, and connects through the Android emulator's host loopback alias, `10.0.2.2`. Interactive Firebase testing on a physical Android device requires a reachable host and port setup for that device. [Android emulator networking](https://developer.android.com/studio/run/emulator-networking-address) · [Shared Firebase foundation](docs/shared_foundation.md)

## Static analysis and tests

```sh
flutter pub get --offline --enforce-lockfile  # Once dependencies are cached
flutter analyze --no-pub --fatal-infos
flutter test --no-pub test/expiration_app_sync_test.dart test/use_first_page_test.dart
flutter test --no-pub
git diff --check
```

## Known limitations and acceptance

- **Shopping availability.** The list and check-off remain available during Pantry loading or failure. The shell shows the stock state and updates its hints when Pantry recovers.
- **Purchase recovery.** Check-off and restart discover outstanding purchases by their committed ID. Existing canonical batches are confirmed without changing their contents. For missing batches, open **Purchase recovery** and confirm that the stock was never transferred before adding it. Automatic creation is disabled, including for newly checked-off purchases. [Purchase handoff](docs/shared_foundation.md#shopping-stock-and-purchase-handoff)
- **Firebase rollout.** Production rules still lack the two Shopping collection permissions. Use the Firebase emulators for writes. Production requires separate rules approval and a verified way to keep incompatible legacy writers out of the new purchase protocol.
- **Member 3.** Automated scheduler checks cover pending and delivered reminder cleanup. Android acceptance still needs to verify the actual notification shade on logout and account switch.
- **Release.** Self-service email changes and permanent account deletion are unavailable. An approved deletion process and Android release signing are pending before distribution. The current release variant uses debug signing.

Physical-device acceptance is pending for the current changes. On an authorized device or in an approved test environment, check cold start, session restore, logout and Android Back, account switching, password recovery and profile photos, offline and reconnect behavior, and purchase recovery after restart. Verify recipe-to-Shopping handoff, meal-plan persistence, notification permissions and delivery, and TalkBack with large text. Widget tests cover the Use First card at standard phone width and at 320 logical pixels with 2× text.
