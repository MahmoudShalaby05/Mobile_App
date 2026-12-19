import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_pantry/app.dart';
import 'package:smart_pantry/features/dashboard/dashboard_page.dart';
import 'package:smart_pantry/features/expiration/expiration.dart';
import 'package:smart_pantry/features/pantry/pantry.dart';
import 'package:smart_pantry/features/shopping/shopping_repository.dart';
import 'package:smart_pantry/models/shopping_item.dart';
import 'package:smart_pantry/providers/firebase_providers.dart';
import 'package:smart_pantry/providers/shopping_providers.dart';

import 'support/fake_reminder_scheduler.dart';
import 'support/pantry_test_harness.dart';
import 'support/shell_purchase_recovery_harness.dart';

class _User extends FakeAuthUser {
  _User(super.uid);

  @override
  String? get displayName => null;
  @override
  String? get email => '$uid@example.test';
}

class _Auth extends FakeFirebaseAuth {
  _Auth() : super(null);

  final states = StreamController<User?>.broadcast();

  @override
  Stream<User?> authStateChanges() => states.stream;
  @override
  Stream<User?> userChanges() => states.stream;
}

class _Store extends MemoryPantryDocumentStore {
  final failing = <String>{};
  final stalled = <String>{};
  int watches = 0;

  @override
  Stream<List<PantryDocument>> watch(String uid) {
    watches++;
    if (failing.contains(uid)) {
      return Stream.error(const PantryException('Pantry is offline.'));
    }
    if (stalled.contains(uid)) return StreamController<Never>().stream;
    return super.watch(uid);
  }
}

class _ShoppingRepository extends FakeShellPurchaseRepository {
  List<ShoppingItem> items = const [ShoppingItem('milk', 'Milk', 1, 'L')];
  final _changes = StreamController<void>.broadcast();

  ShoppingListSnapshot get _snapshot => ShoppingListSnapshot(
    items: items,
    isFromCache: false,
    hasPendingWrites: false,
  );

  @override
  Stream<ShoppingListSnapshot> watchItems(String uid) => Stream.multi((out) {
    out.add(_snapshot);
    final changes = _changes.stream.listen((_) => out.add(_snapshot));
    out.onCancel = changes.cancel;
  });

  int _nextPurchase = 0;

  @override
  Future<String?> setPurchased({
    required String uid,
    required String itemId,
    required bool isPurchased,
    void Function()? requireActiveSession,
  }) async {
    requireActiveSession?.call();
    final current = items.singleWhere((item) => item.id == itemId);
    if (current.isPurchased == isPurchased) return current.purchaseId;
    final updated = current.copyWith(
      isPurchased: isPurchased,
      purchaseId: isPurchased ? 'evt-${_nextPurchase++}' : null,
    );
    items = [for (final item in items) item.id == itemId ? updated : item];
    _changes.add(null);
    if (isPurchased) recordCheckOff(uid, updated);
    return updated.purchaseId;
  }
}

/// Runs the real signed-in app shell and checks that reminders and statuses
/// stay correct without opening the Use First tab.
void main() {
  test('Shopping test double retains purchase IDs until unchecking', () async {
    final repository = _ShoppingRepository();
    addTearDown(repository._changes.close);

    Future<String?> setPurchased(bool purchased) => repository.setPurchased(
      uid: 'user',
      itemId: 'milk',
      isPurchased: purchased,
    );

    final purchaseId = await setPurchased(true);
    expect(purchaseId, isNotNull);
    expect(repository.items.single.purchaseId, purchaseId);
    expect(await setPurchased(true), purchaseId);
    expect(await setPurchased(false), isNull);
    expect(repository.items.single.purchaseId, isNull);

    final nextPurchaseId = await setPurchased(true);
    expect(nextPurchaseId, isNotNull);
    expect(nextPurchaseId, isNot(purchaseId));
  });

  late _Auth auth;
  late _Store store;
  late FakeReminderScheduler scheduler;

  /// Time seen by the expiration feature. Starts today, because the dashboard
  /// and pantry cards read the real date through the shared `FoodItem` model.
  late DateTime now;
  DateTime day(int offset) => DateTime(now.year, now.month, now.day + offset);

  setUp(() {
    auth = _Auth();
    store = _Store();
    scheduler = FakeReminderScheduler();
    final real = DateTime.now();
    now = DateTime(real.year, real.month, real.day, 10);
  });

  Future<void> seed(String uid, String name, int days) => store.set(
    uid,
    name,
    testFoodItem(name: name).copyWith(expirationDate: day(days)).toMap(),
  );

  Future<void> mount(WidgetTester tester) async {
    addTearDown(auth.states.close);
    final shopping = _ShoppingRepository();
    addTearDown(shopping._changes.close);
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          firebaseAuthProvider.overrideWithValue(auth),
          shoppingRepositoryProvider.overrideWithValue(shopping),
          pantryPurchaseTransferProvider.overrideWithValue(
            FakeShellPurchaseTransfer(
              service: PantryService.fromStore(auth: auth, store: store),
              store: store,
              shopping: shopping,
            ),
          ),
          pantryServiceProvider.overrideWithValue(
            PantryService.fromStore(auth: auth, store: store),
          ),
          reminderSchedulerProvider.overrideWithValue(scheduler),
          remindersSupportedProvider.overrideWithValue(true),
          expirationClockProvider.overrideWithValue(() => now),
        ],
        child: const SmartPantryApp(authenticationEnabled: true),
      ),
    );
  }

  Future<void> signIn(WidgetTester tester, String? uid) async {
    auth.user = uid == null ? null : _User(uid);
    auth.states.add(auth.user);
    await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester, String tab) async {
    await tester.tap(
      find.descendant(of: find.byType(NavigationBar), matching: find.text(tab)),
    );
    await tester.pumpAndSettle();
  }

  ProviderContainer container(WidgetTester tester) =>
      ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));

  Set<String> itemIds() => {
    for (final reminder in scheduler.pending.values) reminder.itemId,
  };
  Set<String> uids() => {
    for (final reminder in scheduler.pending.values) reminder.uid,
  };
  DashboardPage dashboard(WidgetTester tester) =>
      tester.widget(find.byType(DashboardPage));

  Future<void> background(WidgetTester tester) async {
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pump();
  }

  Future<void> resume(WidgetTester tester) async {
    for (final state in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pumpAndSettle();
  }

  group('pantry changes', () {
    testWidgets('add, edit and delete sync from the Home tab', (tester) async {
      await mount(tester);
      await signIn(tester, 'a');
      expect(scheduler.pending, isEmpty);
      final pantry = container(tester).read(pantryServiceProvider);

      final egg = await pantry.addFoodItem(
        testFoodItem(name: 'Egg').copyWith(expirationDate: day(5)),
      );
      await tester.pumpAndSettle();
      expect(scheduler.pending.values.map((r) => r.scheduledAt).toSet(), {
        for (final offset in [2, 4, 5])
          day(offset).copyWith(hour: reminderHour),
      });

      await pantry.updateFoodItem(egg.copyWith(expirationDate: day(9)));
      await tester.pumpAndSettle();
      expect(scheduler.pending.values.map((r) => r.scheduledAt).toSet(), {
        for (final offset in [6, 8, 9])
          day(offset).copyWith(hour: reminderHour),
      });

      // Consuming an item also removes it from the pantry.
      await pantry.deleteFoodItem(egg.id);
      await tester.pumpAndSettle();
      expect(scheduler.pending, isEmpty);
      expect(find.byType(UseFirstPage), findsNothing);
    });

    testWidgets('deleting from the Pantry tab cancels reminders', (
      tester,
    ) async {
      await seed('a', 'Egg', 5);
      await seed('a', 'Rice', 5);
      await mount(tester);
      await signIn(tester, 'a');
      expect(itemIds(), {'Egg', 'Rice'});

      await open(tester, 'Pantry');
      await tester.tap(find.byTooltip('Delete Egg'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();
      expect(itemIds(), {'Rice'});
    });

    testWidgets('a checked-off shopping item gets reminders', (tester) async {
      await mount(tester);
      await signIn(tester, 'a');
      await open(tester, 'Shopping');
      expect(scheduler.pending, isEmpty);

      await tester.tap(find.widgetWithText(CheckboxListTile, 'Milk'));
      await tester.pumpAndSettle();
      expect(scheduler.pending, isEmpty);
      await recoverCheckedOffPurchase(tester);

      final saved = FoodItem.fromMap(
        store.documentsFor('a').single.data,
        id: store.documentsFor('a').single.id,
      );
      expect(itemIds(), {saved.id});
      expect(
        scheduler.pending.values.map((r) => r.title),
        everyElement(startsWith('Milk')),
      );
      expect(scheduler.pending, hasLength(3));
      expect(find.byType(UseFirstPage), findsNothing);
    });

    testWidgets('changing tabs does not schedule anything again', (
      tester,
    ) async {
      await seed('a', 'Egg', 5);
      await mount(tester);
      await signIn(tester, 'a');
      scheduler.clearCalls();
      for (final tab in ['Pantry', 'Use first', 'Shopping', 'Home']) {
        await open(tester, tab);
      }
      expect(scheduler.scheduledCalls, isEmpty);
      expect(scheduler.cancelledCalls, isEmpty);
      expect(scheduler.pending, hasLength(3));
    });
  });

  group('accounts', () {
    testWidgets('signing out cancels every reminder', (tester) async {
      await seed('a', 'Egg', 5);
      await mount(tester);
      await signIn(tester, 'a');
      expect(scheduler.pending, hasLength(3));
      await signIn(tester, null);
      expect(scheduler.pending, isEmpty);
    });

    testWidgets('switching accounts keeps only the new account', (
      tester,
    ) async {
      await seed('a', 'Egg', 5);
      await seed('b', 'Tofu', 5);
      await mount(tester);
      await signIn(tester, 'a');
      await signIn(tester, 'b');
      expect(uids(), {'b'});
      expect(itemIds(), {'Tofu'});
    });

    testWidgets("a failed pantry load still cancels the previous account's", (
      tester,
    ) async {
      await seed('a', 'Egg', 5);
      store.failing.add('b');
      await mount(tester);
      await signIn(tester, 'a');
      expect(scheduler.pending, hasLength(3));

      await signIn(tester, 'b');
      expect(find.text('Pantry is offline.'), findsOneWidget);
      expect(scheduler.pending, isEmpty);
    });

    testWidgets("a pantry that never loads still cancels the previous "
        "account's, and Allow cannot use its items", (tester) async {
      await seed('a', 'Egg', 5);
      store.stalled.add('b');
      await mount(tester);
      await signIn(tester, 'a');
      auth.user = _User('b');
      auth.states.add(auth.user);
      for (var i = 0; i < 10; i++) {
        await tester.pump();
      }
      expect(scheduler.pending, isEmpty);

      final providers = container(tester);
      expect(
        await providers
            .read(expirationReminderSyncProvider.notifier)
            .allowNotifications(),
        isNull,
      );
      expect(providers.read(expirationProvider).value, isNull);
      expect(scheduler.pending, isEmpty);
    });

    testWidgets("reminders left by another account's earlier run go first", (
      tester,
    ) async {
      for (final reminder in planReminders(
        uid: 'old',
        items: [testFoodItem(id: 'x').copyWith(expirationDate: day(5))],
        now: now,
      )) {
        await scheduler.schedule(reminder);
      }
      store.failing.add('b');
      await mount(tester);
      await signIn(tester, 'b');
      expect(scheduler.pending, isEmpty);
    });
  });

  group('calendar day', () {
    testWidgets('midnight updates statuses and reminders on an open app', (
      tester,
    ) async {
      await seed('a', 'Egg', 0);
      await seed('a', 'Rice', 4);
      await mount(tester);
      await signIn(tester, 'a');
      await open(tester, 'Use first');
      Finder badge(String item, String label) => find.descendant(
        of: find.byKey(ValueKey('expiration-item-$item')),
        matching: find.widgetWithText(ExpirationStatusBadge, label),
      );
      expect(badge('Egg', 'Expires today'), findsOneWidget);
      expect(badge('Rice', 'Fresh'), findsOneWidget);
      final watches = store.watches;

      // One second before midnight nothing has changed yet.
      final midnight = day(1);
      final wait = midnight.difference(now);
      now = midnight.subtract(const Duration(seconds: 1));
      await tester.pump(wait - const Duration(seconds: 1));
      expect(badge('Egg', 'Expires today'), findsOneWidget);

      now = midnight;
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(badge('Egg', 'Expired'), findsOneWidget);
      expect(badge('Rice', 'Expiring soon'), findsOneWidget);
      expect(store.watches, watches, reason: 'no extra database requests');

      // The timer is armed again for the following midnight.
      final next = day(1);
      final nextWait = next.difference(now);
      now = next;
      await tester.pump(nextWait);
      expect(container(tester).read(calendarDayProvider), next);
    });

    testWidgets('a new day rebuilds the dashboard and pantry cards', (
      tester,
    ) async {
      await seed('a', 'Egg', 2);
      await mount(tester);
      await signIn(tester, 'a');
      final home = dashboard(tester);
      await background(tester);
      now = day(1);
      await resume(tester);
      expect(dashboard(tester), isNot(same(home)));

      await open(tester, 'Pantry');
      FoodItemCard card() => tester.widget(find.byType(FoodItemCard));
      final before = card();
      await background(tester);
      now = day(1);
      await resume(tester);
      expect(card(), isNot(same(before)));
    });

    testWidgets('resuming re-checks the day and the permission', (
      tester,
    ) async {
      await seed('a', 'Egg', 3);
      await mount(tester);
      await signIn(tester, 'a');
      await open(tester, 'Use first');
      expect(find.textContaining('Expires in 3 days'), findsOneWidget);
      expect(scheduler.pending, hasLength(2));
      final watches = store.watches;

      await background(tester);
      now = day(2).copyWith(hour: 10);
      scheduler
        ..enabled = false
        ..grantOnRequest = false;
      await resume(tester);
      expect(find.textContaining('Expires tomorrow'), findsOneWidget);
      expect(scheduler.pending, isEmpty);
      expect(
        find.byKey(const ValueKey('reminder-permission-banner')),
        findsOneWidget,
      );

      // Notifications turned on in the system settings, with Home open.
      await open(tester, 'Home');
      await background(tester);
      scheduler.enabled = true;
      await resume(tester);
      expect(scheduler.pending.values.single.daysBefore, 0);
      expect(store.watches, watches, reason: 'no extra database requests');
    });

    testWidgets('resuming on the same day changes nothing', (tester) async {
      await seed('a', 'Egg', 5);
      await mount(tester);
      await signIn(tester, 'a');
      final home = dashboard(tester);
      scheduler.clearCalls();
      await background(tester);
      await resume(tester);
      expect(dashboard(tester), same(home));
      expect(scheduler.scheduledCalls, isEmpty);
      expect(scheduler.cancelledCalls, isEmpty);
    });
  });

  testWidgets('Home and Use First count the same categories', (tester) async {
    for (final days in [-2, 0, 1, 3, 4, 10]) {
      await seed('a', 'Item $days', days);
    }
    await mount(tester);
    await signIn(tester, 'a');
    // Home counts what can still be used in time: today to three days.
    expect(dashboard(tester).pantryCount, 6);
    expect(dashboard(tester).urgent.map((item) => item.name), [
      'Item 0',
      'Item 1',
      'Item 3',
    ]);

    await open(tester, 'Use first');
    expect(find.text('Expired: 1'), findsOneWidget);
    expect(find.text('Expires today: 1'), findsOneWidget);
    expect(find.text('Expiring soon: 2'), findsOneWidget);
    expect(find.text('Fresh: 2'), findsOneWidget);
    final freshTop = tester
        .getTopLeft(find.byKey(const ValueKey('use-first-fresh')))
        .dy;
    for (final days in [-2, 0, 1, 3, 4, 10]) {
      final top = tester
          .getTopLeft(find.byKey(ValueKey('expiration-item-Item $days')))
          .dy;
      expect(top > freshTop, days > 3, reason: '$days days');
    }
  });
}
