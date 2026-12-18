import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_pantry/features/expiration/expiration.dart';
import 'package:smart_pantry/features/pantry/pantry.dart';
import 'package:smart_pantry/providers/firebase_providers.dart';
import 'package:smart_pantry/theme/pantry_theme.dart';

import 'support/fake_reminder_scheduler.dart';
import 'support/pantry_test_harness.dart';

FoodItem food(String id, String name, int days, {String category = 'Dairy'}) {
  final now = DateTime.now();
  return FoodItem(
    id: id,
    name: name,
    quantity: 2,
    unit: 'L',
    category: category,
    location: 'Fridge',
    expirationDate: DateTime(now.year, now.month, now.day + days),
  );
}

Widget page(Widget child) => MaterialApp(
  theme: pantryTheme(),
  home: Scaffold(body: SingleChildScrollView(child: child)),
);

List<String> cardNames(WidgetTester tester) => [
  for (final card in tester.widgetList<ExpirationItemCard>(
    find.byType(ExpirationItemCard),
  ))
    card.entry.item.name,
];

void setPhoneLayout(WidgetTester tester, Size size, double textScale) {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

void main() {
  group('UseFirstPage (guest mode, no ProviderScope)', () {
    testWidgets('lists every item soonest first with status and details', (
      tester,
    ) async {
      await tester.pumpWidget(
        page(
          UseFirstPage(
            items: [
              food('1', 'Rice', 5, category: 'Grains'),
              food('2', 'Milk', 0),
              food('3', 'Yogurt', -1),
              food('4', 'Spinach', 1, category: 'Produce'),
              food('5', 'Cheese', 3),
            ],
          ),
        ),
      );

      expect(cardNames(tester), ['Yogurt', 'Milk', 'Spinach', 'Cheese', 'Rice']);
      final rice = find.byKey(const ValueKey('expiration-item-1'));
      expect(
        find.descendant(of: rice, matching: find.text('2 L · Grains')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: rice, matching: find.textContaining('Expires in 5 days')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: rice, matching: find.byType(ExpirationStatusBadge)),
        findsOneWidget,
      );
      expect(find.textContaining('Expired yesterday'), findsOneWidget);
      expect(find.text('Expired: 1'), findsOneWidget);
      expect(find.text('Expires today: 1'), findsOneWidget);
      expect(find.text('Expiring soon: 2'), findsOneWidget);
      expect(find.text('Fresh: 1'), findsOneWidget);
      // Rice is fresh, so it is listed apart from the items to use first.
      final fresh = tester.getTopLeft(find.text('Still fresh')).dy;
      expect(tester.getTopLeft(rice).dy, greaterThan(fresh));
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('expiration-item-5'))).dy,
        lessThan(fresh),
      );
      expect(find.byKey(const ValueKey('use-first-caught-up')), findsNothing);
      // No Riverpod, so no reminder banner and no crash.
      expect(find.byType(ReminderStatusBanner), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('long names and all statuses fit at 320 px with 2x text', (
      tester,
    ) async {
      setPhoneLayout(tester, const Size(320, 640), 2);
      const longName = 'Whole organic milk with an extra long pantry label';
      final items = [
        food('expired', 'Yogurt', -1),
        food('today', 'Spinach', 0, category: 'Produce'),
        food('soon', longName, 2),
        food('fresh', 'Rice', 5, category: 'Grains'),
      ];

      await tester.pumpWidget(
        page(
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: UseFirstPage(items: items),
          ),
        ),
      );

      final name = find.text(longName);
      final soon = find.byKey(const ValueKey('expiration-item-soon'));
      final details = find.descendant(
        of: soon,
        matching: find.textContaining('Expires in 2 days'),
      );
      expect(tester.getSize(name).height, greaterThan(40));

      for (final (item, status) in [
        (items[0], 'Expired'),
        (items[1], 'Expires today'),
        (items[2], 'Expiring soon'),
        (items[3], 'Fresh'),
      ]) {
        final card = find.byKey(ValueKey('expiration-item-${item.id}'));
        final badge = find.descendant(of: card, matching: find.text(status));
        await tester.ensureVisible(badge);
        await tester.pumpAndSettle();

        final cardBounds = tester.getRect(card);
        final badgeBounds = tester.getRect(badge);
        expect(badgeBounds.left, greaterThanOrEqualTo(cardBounds.left));
        expect(badgeBounds.right, lessThanOrEqualTo(cardBounds.right));
        expect(badgeBounds.bottom, lessThanOrEqualTo(cardBounds.bottom));
        expect(badgeBounds.top, greaterThanOrEqualTo(0));
        expect(badgeBounds.bottom, lessThanOrEqualTo(640));
        expect(tester.getSemantics(badge).label.split('\n'), contains(status));
        expect(
          find.descendant(
            of: card,
            matching: find.text('2 L · ${item.category}'),
          ),
          findsOneWidget,
        );
        if (item.id == 'soon') {
          expect(
            badgeBounds.top,
            greaterThan(tester.getBottomLeft(details).dy),
          );
        }
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('status stays beside item details at standard phone size', (
      tester,
    ) async {
      setPhoneLayout(tester, const Size(390, 844), 1);
      await tester.pumpWidget(
        page(
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: UseFirstPage(items: [food('soon', 'Milk', 2)]),
          ),
        ),
      );

      final name = find.text('Milk');
      final badge = find.byType(ExpirationStatusBadge);
      expect(
        tester.getTopLeft(badge).dx,
        greaterThan(tester.getTopRight(name).dx),
      );
      expect(tester.getTopLeft(badge).dy, tester.getTopLeft(name).dy);
      expect(tester.takeException(), isNull);
    });

    testWidgets('says so when only fresh items are left', (tester) async {
      await tester.pumpWidget(
        page(UseFirstPage(items: [food('1', 'Rice', 4)])),
      );
      expect(find.byKey(const ValueKey('use-first-caught-up')), findsOneWidget);
      expect(find.text('Still fresh'), findsOneWidget);
      expect(cardNames(tester), ['Rice']);
    });

    testWidgets('shows the empty state for an empty pantry', (tester) async {
      await tester.pumpWidget(page(const UseFirstPage(items: [])));
      expect(find.byKey(const ValueKey('use-first-empty')), findsOneWidget);
      expect(find.text('Your pantry is empty'), findsOneWidget);
      expect(find.byType(ExpirationItemCard), findsNothing);
    });
  });

  group('UseFirstScreen', () {
    late FakeReminderScheduler scheduler;

    setUp(() => scheduler = FakeReminderScheduler());

    Widget screen(Stream<List<FoodItem>> pantry) => ProviderScope(
      retry: (_, _) => null,
      overrides: [
        authStateProvider.overrideWith(
          (ref) => Stream<User?>.value(FakeAuthUser('u1')),
        ),
        pantryItemsProvider.overrideWith((ref) => pantry),
        reminderSchedulerProvider.overrideWithValue(scheduler),
        remindersSupportedProvider.overrideWithValue(true),
      ],
      child: page(const UseFirstScreen()),
    );

    testWidgets('shows a loading state until the pantry arrives', (
      tester,
    ) async {
      final controller = StreamController<List<FoodItem>>();
      addTearDown(controller.close);
      await tester.pumpWidget(screen(controller.stream));
      expect(find.byKey(const ValueKey('use-first-loading')), findsOneWidget);

      controller.add([food('1', 'Milk', 2)]);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('use-first-loading')), findsNothing);
      expect(cardNames(tester), ['Milk']);
    });

    testWidgets('shows the error and retries', (tester) async {
      var attempts = 0;
      await tester.pumpWidget(
        ProviderScope(
          // Keep the error settled instead of retrying on a timer.
          retry: (_, _) => null,
          overrides: [
            authStateProvider.overrideWith(
              (ref) => Stream<User?>.value(FakeAuthUser('u1')),
            ),
            pantryItemsProvider.overrideWith((ref) {
              attempts++;
              return attempts == 1
                  ? Stream.error(const PantryException('Pantry is offline.'))
                  : Stream.value([food('1', 'Milk', 2)]);
            }),
            reminderSchedulerProvider.overrideWithValue(scheduler),
          ],
          child: page(const UseFirstScreen()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('use-first-error')), findsOneWidget);
      expect(find.text('Pantry is offline.'), findsOneWidget);

      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(cardNames(tester), ['Milk']);
    });

    testWidgets('shows the empty state for a signed-in empty pantry', (
      tester,
    ) async {
      await tester.pumpWidget(screen(Stream.value(const [])));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('use-first-empty')), findsOneWidget);
    });

    testWidgets('asks for notification permission when it is denied', (
      tester,
    ) async {
      scheduler
        ..enabled = false
        ..grantOnRequest = false;
      await tester.pumpWidget(screen(Stream.value([food('1', 'Milk', 5)])));
      await tester.pumpAndSettle();

      final banner = find.byKey(const ValueKey('reminder-permission-banner'));
      expect(banner, findsOneWidget);
      expect(find.text('Allow notifications'), findsOneWidget);
      expect(scheduler.pending, isEmpty);

      // Denied again: Android stops prompting, so offer the system settings.
      await tester.tap(find.text('Allow notifications'));
      await tester.pumpAndSettle();
      expect(find.text('Open settings'), findsOneWidget);
      await tester.tap(find.text('Open settings'));
      await tester.pumpAndSettle();
      expect(scheduler.settingsOpened, 1);
      expect(scheduler.permissionRequests, 2);
    });

    testWidgets('notification buttons remain usable at 320 px with 2x text', (
      tester,
    ) async {
      setPhoneLayout(tester, const Size(320, 640), 2);
      scheduler
        ..enabled = false
        ..grantOnRequest = false;
      await tester.pumpWidget(screen(Stream.value([food('soon', 'Milk', 2)])));
      await tester.pumpAndSettle();

      final allow = find.widgetWithText(FilledButton, 'Allow notifications');
      await tester.ensureVisible(allow);
      await tester.tap(allow);
      await tester.pumpAndSettle();
      final settings = find.widgetWithText(FilledButton, 'Open settings');
      await tester.ensureVisible(settings);
      await tester.tap(settings);
      await tester.pumpAndSettle();

      expect(scheduler.settingsOpened, 1);
      expect(scheduler.permissionRequests, 2);
      expect(tester.takeException(), isNull);
    });

    testWidgets('schedules reminders once permission is granted', (
      tester,
    ) async {
      scheduler
        ..enabled = false
        ..grantOnRequest = false;
      await tester.pumpWidget(screen(Stream.value([food('1', 'Milk', 5)])));
      await tester.pumpAndSettle();

      scheduler.grantOnRequest = true;
      await tester.tap(find.text('Allow notifications'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('reminder-permission-banner')),
        findsNothing,
      );
      expect(scheduler.pending, hasLength(3));
    });
  });

  group('providers with the real pantry service', () {
    final now = DateTime(2026, 12, 11, 10);
    late MemoryPantryDocumentStore store;
    late FakeFirebaseAuth auth;
    late StreamController<User?> session;
    late FakeReminderScheduler scheduler;
    late ProviderContainer container;

    Map<String, dynamic> doc(String name, int days) => FoodItem(
      id: 'unused',
      name: name,
      quantity: 1,
      unit: 'L',
      category: 'Dairy',
      location: 'Fridge',
      expirationDate: DateTime(2026, 12, 11 + days),
    ).toMap();

    Future<void> settle() async {
      for (var i = 0; i < 20; i++) {
        await Future<void>.delayed(Duration.zero);
      }
    }

    Future<void> signIn(String? uid) async {
      final user = uid == null ? null : FakeAuthUser(uid);
      auth.user = user;
      session.add(user);
      await settle();
    }

    setUp(() async {
      store = MemoryPantryDocumentStore();
      auth = FakeFirebaseAuth(null);
      session = StreamController<User?>.broadcast();
      scheduler = FakeReminderScheduler();
      container = ProviderContainer(
        retry: (_, _) => null,
        overrides: [
          authStateProvider.overrideWith((ref) => session.stream),
          pantryServiceProvider.overrideWithValue(
            PantryService.fromStore(auth: auth, store: store),
          ),
          reminderSchedulerProvider.overrideWithValue(scheduler),
          remindersSupportedProvider.overrideWithValue(true),
          expirationClockProvider.overrideWithValue(() => now),
        ],
      );
      container.listen(expirationProvider, (_, _) {});
      container.listen(expirationReminderSyncProvider, (_, _) {});
      await store.set('u1', 'milk', doc('Milk', 5));
      await store.set('u1', 'eggs', doc('Eggs', 1));
      await store.set('u2', 'tofu', doc('Tofu', 4));
    });

    tearDown(() async {
      container.dispose();
      await session.close();
    });

    List<String> visible() => [
      for (final e in container.read(expirationProvider).value ?? const [])
        e.item.name,
    ];

    test('reads only the signed-in user and keeps reminders in sync', () async {
      await signIn('u1');
      expect(visible(), ['Eggs', 'Milk']);
      expect(
        container.read(expirationProvider).value!.map((e) => e.status),
        [ExpirationStatus.expiringSoon, ExpirationStatus.fresh],
      );
      expect(scheduler.pending, hasLength(4));
      expect(scheduler.pending.values.map((r) => r.uid).toSet(), {'u1'});

      // Deleting (or consuming) through the pantry service cancels reminders.
      await container.read(pantryServiceProvider).deleteFoodItem('milk');
      await settle();
      expect(visible(), ['Eggs']);
      expect(scheduler.pending.values.map((r) => r.itemId).toSet(), {'eggs'});

      // Editing the expiration date reschedules.
      final eggs = (await container.read(pantryServiceProvider).getFoodItems())
          .single;
      await container
          .read(pantryServiceProvider)
          .updateFoodItem(eggs.copyWith(expirationDate: DateTime(2026, 12, 20)));
      await settle();
      expect(
        scheduler.pending.values.map((r) => r.scheduledAt).toSet(),
        {
          DateTime(2026, 12, 17, reminderHour),
          DateTime(2026, 12, 19, reminderHour),
          DateTime(2026, 12, 20, reminderHour),
        },
      );
    });

    test('switching accounts never shows the previous user data', () async {
      await signIn('u1');
      expect(scheduler.pending, hasLength(4));

      await signIn('u2');
      expect(visible(), ['Tofu']);
      expect(scheduler.pending.values.map((r) => r.uid).toSet(), {'u2'});
      expect(
        scheduler.pending.values.map((r) => r.title),
        everyElement(startsWith('Tofu')),
      );

      await signIn(null);
      expect(container.read(expirationProvider).hasError, isTrue);
      expect(scheduler.pending, isEmpty);
      expect(
        container.read(expirationReminderSyncProvider).value?.status,
        ReminderSyncStatus.signedOut,
      );
    });

    test("an outdated build never pairs a user with another's pantry", () async {
      // u2 signs in while the sync for u1 is cancelling old reminders, so the
      // u1 build resumes with u2's pantry available.
      await signIn(null);
      scheduler.duringPending = () async {
        scheduler.duringPending = null;
        await signIn('u2');
      };
      await signIn('u1');
      await settle();
      expect(scheduler.duringPending, isNull);
      expect(
        {
          for (final r in scheduler.scheduledCalls) (r.uid, r.itemId),
        },
        {('u2', 'tofu')},
      );
      expect(scheduler.pending.values.map((r) => r.uid).toSet(), {'u2'});
    });

    test('a pantry error leaves existing reminders untouched', () async {
      await signIn('u1');
      expect(scheduler.pending, hasLength(4));
      scheduler.clearCalls();

      // The pantry read fails while the session still reports u1.
      auth.user = null;
      container.invalidate(pantryItemsProvider);
      await settle();
      expect(container.read(expirationProvider).hasError, isTrue);
      expect(
        container.read(expirationReminderSyncProvider).value?.status,
        ReminderSyncStatus.failed,
      );
      expect(scheduler.cancelledCalls, isEmpty);
      expect(scheduler.pending, hasLength(4));
    });
  });
}
