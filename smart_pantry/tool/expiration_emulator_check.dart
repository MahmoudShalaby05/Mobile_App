// Device check for expiration monitoring, Use First and reminders.
//
// Runs on an Android emulator against the Firebase Emulator Suite (demo
// project, never production) with the real Firestore rules and the real
// Android notification scheduler. From smart_pantry:
//
//   firebase emulators:start --only auth,firestore \
//     --project demo-smart-pantry --config firebase.emulators.json
//   adb shell pm grant com.example.smart_pantry \
//     android.permission.POST_NOTIFICATIONS
//   flutter run -t tool/expiration_emulator_check.dart
//
// With the permission revoked instead, pass
// --dart-define=EXPECT_PERMISSION_DENIED=true to check the denied path.
// Results are printed with the prefix "[expiration-check]".

import 'dart:async';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smart_pantry/features/expiration/expiration.dart';
import 'package:smart_pantry/features/pantry/pantry.dart';
import 'package:smart_pantry/providers/firebase_providers.dart';
import 'package:smart_pantry/theme/pantry_theme.dart';

const _expectDenied = bool.fromEnvironment('EXPECT_PERMISSION_DENIED');

/// Title of the reminder used to check real delivery.
const deliveryCheckTitle = 'Expiration delivery check';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const _CheckApp());
}

class _CheckApp extends StatefulWidget {
  const _CheckApp();

  @override
  State<_CheckApp> createState() => _CheckAppState();
}

class _CheckAppState extends State<_CheckApp> {
  final _log = <String>[];
  ProviderContainer? _container;
  var _failures = 0;

  void log(String message) {
    debugPrint('[expiration-check] $message');
    if (mounted) setState(() => _log.add(message));
  }

  void check(bool condition, String description) {
    if (condition) {
      log('PASS $description');
    } else {
      _failures++;
      log('FAIL $description');
    }
  }

  @override
  void initState() {
    super.initState();
    unawaited(_run());
  }

  @override
  void dispose() {
    _container?.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    try {
      await _checks();
    } catch (error, stackTrace) {
      _failures++;
      log('FAIL unexpected error: $error\n$stackTrace');
    }
    log(
      _failures == 0
          ? 'ALL CHECKS PASSED'
          : 'CHECKS FAILED: $_failures failure(s)',
    );
  }

  Future<void> _checks() async {
    final app = await Firebase.initializeApp(demoProjectId: 'demo-smart-pantry');
    check(
      app.options.projectId == 'demo-smart-pantry',
      'uses the isolated demo project, not production',
    );
    final auth = FirebaseAuth.instanceFor(app: app);
    final firestore = FirebaseFirestore.instanceFor(app: app);
    await auth.useAuthEmulator('10.0.2.2', 19099);
    firestore.settings = const Settings(persistenceEnabled: false);
    firestore.useFirestoreEmulator('10.0.2.2', 18080);
    await auth.signOut();

    final scheduler = LocalNotificationReminderScheduler();
    for (final reminder in await scheduler.pendingReminders()) {
      await scheduler.cancel(reminder.id);
    }

    final container = ProviderContainer(
      overrides: [
        firebaseAuthProvider.overrideWithValue(auth),
        firestoreProvider.overrideWithValue(firestore),
        reminderSchedulerProvider.overrideWithValue(scheduler),
      ],
    );
    _container = container;
    container.listen(expirationProvider, (_, _) {});
    container.listen(expirationReminderSyncProvider, (_, _) {});

    final run = Random().nextInt(1 << 30);
    final userA = await auth.createUserWithEmailAndPassword(
      email: 'expiration-a-$run@example.com',
      password: 'Password1!',
    );
    final uidA = userA.user!.uid;
    log('Signed in user A ($uidA)');

    final service = container.read(pantryServiceProvider);
    final today = DateTime.now();
    DateTime inDays(int d) => DateTime(today.year, today.month, today.day + d);
    FoodItem food(String name, int days) => FoodItem(
      id: '',
      name: name,
      quantity: 1,
      unit: 'Pieces',
      category: 'Produce',
      location: 'Refrigerator',
      expirationDate: inDays(days),
    );
    final added = <String, FoodItem>{};
    for (final (name, days) in [
      ('Rice', 5),
      ('Bread', 5),
      ('Cheese', 3),
      ('Spinach', 1),
      ('Milk', 0),
      ('Yogurt', -1),
    ]) {
      added[name] = await service.addFoodItem(food(name, days));
    }
    log('Added 6 items to users/$uidA/pantryItems');

    if (_expectDenied) {
      final result = await _waitForSync(
        container,
        (r) => r.status != ReminderSyncStatus.failed,
      );
      check(
        result?.status == ReminderSyncStatus.permissionDenied,
        'permission denied is reported (${result?.status})',
      );
      check(
        (await scheduler.pendingReminders()).isEmpty,
        'nothing is scheduled while notifications are blocked',
      );
      _showScreen(container);
      return;
    }

    // Use First data from Firestore.
    final entries = await _waitFor(
      () => container.read(expirationProvider).value,
      (e) => e.length == 6,
    );
    check(
      entries?.map((e) => e.item.name).join(',') ==
          'Yogurt,Milk,Spinach,Cheese,Bread,Rice',
      'Use First order from Firestore: '
      '${entries?.map((e) => e.item.name).join(',')}',
    );
    check(
      entries?.map((e) => e.status.name).join(',') ==
          'expired,expiresToday,expiringSoon,expiringSoon,fresh,fresh',
      'statuses: ${entries?.map((e) => e.status.name).join(',')}',
    );

    // Reminders on the real Android scheduler.
    List<int> expectedIds(String uid, Iterable<FoodItem> items) =>
        planReminders(uid: uid, items: items, now: DateTime.now())
            .map((r) => r.id)
            .toList()
          ..sort();
    Future<List<ScheduledReminder>> pendingWhen(
      bool Function(List<ScheduledReminder>) ok,
    ) async =>
        await _waitFor(scheduler.pendingReminders, ok) ??
        await scheduler.pendingReminders();

    var expected = expectedIds(uidA, added.values);
    var pending = await pendingWhen((p) => p.length == expected.length);
    check(
      _sameIds(pending, expected),
      'scheduled ${pending.length} reminders, expected ${expected.length}',
    );
    check(
      pending.every((p) => p.uid == uidA),
      'every reminder belongs to user A',
    );

    // Consuming or deleting removes the item; its reminders must go.
    await service.deleteFoodItem(added.remove('Rice')!.id);
    expected = expectedIds(uidA, added.values);
    pending = await pendingWhen((p) => _sameIds(p, expected));
    check(_sameIds(pending, expected), 'deleting Rice cancels its reminders');

    // Changing the expiration date reschedules.
    final bread = added['Bread']!;
    added['Bread'] = await service.updateFoodItem(
      bread.copyWith(expirationDate: inDays(9)),
    );
    final newBreadTime = DateTime(
      today.year,
      today.month,
      today.day + 9,
      reminderHour,
    ).toUtc().toIso8601String();
    pending = await pendingWhen(
      (p) => p.any((r) => r.payload.contains(newBreadTime)),
    );
    check(
      pending.any((r) => r.payload.contains(newBreadTime)),
      'changing the Bread date reschedules its reminder',
    );
    check(
      _sameIds(pending, expectedIds(uidA, added.values)),
      'no duplicate reminders after the date change',
    );

    // UID isolation, enforced by the emulator's security rules.
    await auth.signOut();
    final signedOut = await _waitForSync(
      container,
      (r) => r.status == ReminderSyncStatus.signedOut,
    );
    check(signedOut != null, 'signing out reports signedOut');
    check(
      (await scheduler.pendingReminders()).isEmpty,
      "signing out removes user A's reminders",
    );

    final userB = await auth.createUserWithEmailAndPassword(
      email: 'expiration-b-$run@example.com',
      password: 'Password1!',
    );
    final uidB = userB.user!.uid;
    log('Signed in user B ($uidB)');
    final tofu = await container
        .read(pantryServiceProvider)
        .addFoodItem(food('Tofu', 4));
    final bEntries = await _waitFor(
      () => container.read(expirationProvider).value,
      (e) => e.length == 1,
    );
    check(
      bEntries?.single.item.name == 'Tofu',
      "user B sees only their own pantry (${bEntries?.map((e) => e.item.name)})",
    );
    pending = await pendingWhen(
      (p) => _sameIds(p, expectedIds(uidB, [tofu])),
    );
    check(
      pending.isNotEmpty && pending.every((p) => p.uid == uidB),
      "only user B's reminders are scheduled",
    );
    try {
      await firestore.collection('users/$uidA/pantryItems').get();
      check(false, "user B cannot read user A's pantry");
    } on FirebaseException catch (error) {
      check(
        error.code == 'permission-denied',
        "user B cannot read user A's pantry (${error.code})",
      );
    }

    // Real delivery: one reminder about a minute from now.
    final deliverAt = DateTime.now().add(const Duration(seconds: 65));
    await scheduler.schedule(
      ExpirationReminder(
        id: reminderNotificationId(uidB, 'delivery-check', 0),
        uid: uidB,
        itemId: 'delivery-check',
        daysBefore: 0,
        scheduledAt: deliverAt,
        title: deliveryCheckTitle,
        body: 'If you can read this, reminders are delivered.',
      ),
    );
    log('Scheduled "$deliveryCheckTitle" for $deliverAt');

    _showScreen(container);
  }

  void _showScreen(ProviderContainer container) {
    if (!mounted) return;
    setState(() {});
  }

  Future<ReminderSyncResult?> _waitForSync(
    ProviderContainer container,
    bool Function(ReminderSyncResult) ok,
  ) => _waitFor(
    () => container.read(expirationReminderSyncProvider).value,
    ok,
  );

  static bool _sameIds(List<ScheduledReminder> pending, List<int> expected) {
    final ids = pending.map((p) => p.id).toList()..sort();
    return ids.length == expected.length &&
        Iterable.generate(ids.length).every((i) => ids[i] == expected[i]);
  }

  static Future<T?> _waitFor<T>(
    FutureOr<T?> Function() read,
    bool Function(T) ok,
  ) async {
    for (var i = 0; i < 75; i++) {
      final value = await read();
      if (value != null && ok(value)) return value;
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final container = _container;
    final done = _log.any((line) => line.startsWith('ALL') || line.startsWith('CHECKS'));
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: pantryTheme(),
      home: Scaffold(
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: done && container != null
                ? UncontrolledProviderScope(
                    container: container,
                    child: const UseFirstScreen(),
                  )
                : Text(_log.join('\n')),
          ),
        ),
      ),
    );
  }
}
