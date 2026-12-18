import 'package:flutter_test/flutter_test.dart';
import 'package:smart_pantry/features/expiration/expiration.dart';
import 'package:smart_pantry/models/food_item.dart';

import 'support/fake_reminder_scheduler.dart';

FoodItem food(String id, DateTime expires, {String name = 'Milk'}) => FoodItem(
  id: id,
  name: name,
  quantity: 1,
  unit: 'L',
  category: 'Dairy',
  location: 'Fridge',
  expirationDate: expires,
);

void main() {
  // 10:00 on 11 December 2026: today's 09:00 slot has already passed.
  final now = DateTime(2026, 12, 11, 10);
  DateTime day(int offset) => DateTime(2026, 12, 11 + offset);
  DateTime at9(int offset) => DateTime(2026, 12, 11 + offset, reminderHour);

  List<(int, DateTime)> plan(FoodItem item, {DateTime? time}) => [
    for (final r in planReminders(uid: 'u1', items: [item], now: time ?? now))
      (r.daysBefore, r.scheduledAt),
  ];

  group('planReminders', () {
    test('item expiring in 5 days gets all three reminders', () {
      expect(plan(food('a', day(5))), [
        (3, at9(2)),
        (1, at9(4)),
        (0, at9(5)),
      ]);
    });

    test('item expiring in 3 days skips the reminder that already passed', () {
      // The 3-days-before slot was today at 09:00, before "now".
      expect(plan(food('a', day(3))), [(1, at9(2)), (0, at9(3))]);
    });

    test('item expiring tomorrow gets only the on-the-day reminder', () {
      expect(plan(food('a', day(1))), [(0, at9(1))]);
    });

    test('item expiring today gets a reminder only before 09:00', () {
      expect(plan(food('a', day(0))), isEmpty);
      expect(plan(food('a', day(0)), time: DateTime(2026, 12, 11, 8)), [
        (0, at9(0)),
      ]);
    });

    test('expired item gets no reminders', () {
      expect(plan(food('a', day(-1))), isEmpty);
    });

    test('never schedules at or before now', () {
      final items = [for (var d = -3; d < 10; d++) food('i$d', day(d))];
      for (final r in planReminders(uid: 'u1', items: items, now: now)) {
        expect(r.scheduledAt.isAfter(now), isTrue);
      }
    });

    test('uses the expiration day, ignoring the stored time', () {
      expect(plan(food('a', DateTime(2026, 12, 16, 23, 30))), [
        (3, at9(2)),
        (1, at9(4)),
        (0, at9(5)),
      ]);
    });

    test('items with the same date get separate reminders', () {
      final reminders = planReminders(
        uid: 'u1',
        items: [food('a', day(5)), food('b', day(5), name: 'Eggs')],
        now: now,
      );
      expect(reminders, hasLength(6));
      expect(reminders.map((r) => r.id).toSet(), hasLength(6));
    });

    test('reminder text names the item and when it expires', () {
      final reminders = planReminders(
        uid: 'u1',
        items: [food('a', day(5), name: 'Spinach')],
        now: now,
      );
      expect(reminders.map((r) => r.title), [
        'Spinach expires in 3 days',
        'Spinach expires tomorrow',
        'Spinach expires today',
      ]);
      expect(reminders.first.body, contains('2026-12-16'));
    });

    test('keeps only the earliest reminders above the platform limit', () {
      final items = [for (var i = 0; i < 200; i++) food('i$i', day(5 + i))];
      final reminders = planReminders(uid: 'u1', items: items, now: now);
      expect(reminders, hasLength(maxScheduledReminders));
      expect(reminders.first.scheduledAt, at9(2));
      for (var i = 1; i < reminders.length; i++) {
        expect(
          reminders[i].scheduledAt.isBefore(reminders[i - 1].scheduledAt),
          isFalse,
        );
      }
    });
  });

  group('reminderNotificationId', () {
    test('is stable and fits a positive Java int', () {
      final id = reminderNotificationId('u1', 'item-1', 3);
      expect(reminderNotificationId('u1', 'item-1', 3), id);
      expect(id, inInclusiveRange(0, 0x7fffffff));
      // Fixed value: must not change between app versions, or reminders
      // scheduled by an older version could no longer be cancelled.
      // FNV-1a of "//0", computed independently.
      expect(reminderNotificationId('', '', 0), 0x2437de29);
    });

    test('differs by user, item and offset', () {
      final ids = {
        reminderNotificationId('u1', 'item-1', 3),
        reminderNotificationId('u1', 'item-1', 1),
        reminderNotificationId('u1', 'item-1', 0),
        reminderNotificationId('u1', 'item-2', 3),
        reminderNotificationId('u2', 'item-1', 3),
      };
      expect(ids, hasLength(5));
    });
  });

  group('ExpirationReminderService.sync', () {
    late FakeReminderScheduler scheduler;
    late ExpirationReminderService service;

    setUp(() {
      scheduler = FakeReminderScheduler();
      service = ExpirationReminderService(
        scheduler: scheduler,
        clock: () => now,
      );
    });

    test('schedules reminders for every item', () async {
      final result = await service.sync(
        uid: 'u1',
        items: [food('a', day(5)), food('b', day(1))],
      );
      expect(result.status, ReminderSyncStatus.synced);
      expect(result.scheduled, 4);
      expect(scheduler.pending, hasLength(4));
    });

    test('syncing the same pantry again creates no duplicates', () async {
      final items = [food('a', day(5)), food('b', day(1))];
      await service.sync(uid: 'u1', items: items);
      scheduler.clearCalls();

      final result = await service.sync(uid: 'u1', items: items);
      expect(result.scheduled, 4);
      expect(scheduler.scheduledCalls, isEmpty);
      expect(scheduler.cancelledCalls, isEmpty);
      expect(scheduler.pending, hasLength(4));
    });

    test('deleting or consuming an item cancels its reminders', () async {
      await service.sync(uid: 'u1', items: [food('a', day(5)), food('b', day(5))]);
      final aIds = {
        for (final d in reminderDaysBefore) reminderNotificationId('u1', 'a', d),
      };
      scheduler.clearCalls();

      // Consumed and deleted items both leave the pantry.
      await service.sync(uid: 'u1', items: [food('b', day(5))]);
      expect(scheduler.cancelledCalls.toSet(), aIds);
      expect(scheduler.pending.keys.toSet().intersection(aIds), isEmpty);
      expect(scheduler.pending, hasLength(3));
      expect(scheduler.scheduledCalls, isEmpty);
    });

    test('changing the expiration date reschedules under the same IDs', () async {
      await service.sync(uid: 'u1', items: [food('a', day(5))]);
      final ids = scheduler.pending.keys.toSet();
      scheduler.clearCalls();

      await service.sync(uid: 'u1', items: [food('a', day(8))]);
      expect(scheduler.pending.keys.toSet(), ids);
      expect(
        scheduler.pending.values.map((r) => r.scheduledAt).toSet(),
        {at9(5), at9(7), at9(8)},
      );
      expect(scheduler.scheduledCalls, hasLength(3));
    });

    test('moving the date closer drops reminders that would be in the past', () async {
      await service.sync(uid: 'u1', items: [food('a', day(5))]);
      await service.sync(uid: 'u1', items: [food('a', day(1))]);
      expect(scheduler.pending.values.map((r) => r.scheduledAt), [at9(1)]);
    });

    test('renaming an item updates the reminder text', () async {
      await service.sync(uid: 'u1', items: [food('a', day(5))]);
      await service.sync(
        uid: 'u1',
        items: [food('a', day(5), name: 'Oat milk')],
      );
      expect(
        scheduler.pending.values.map((r) => r.title),
        everyElement(startsWith('Oat milk')),
      );
    });

    test('an empty pantry clears all reminders', () async {
      await service.sync(uid: 'u1', items: [food('a', day(5))]);
      final result = await service.sync(uid: 'u1', items: const []);
      expect(result.status, ReminderSyncStatus.synced);
      expect(result.scheduled, 0);
      expect(scheduler.pending, isEmpty);
    });

    test('signing out cancels every reminder', () async {
      await service.sync(uid: 'u1', items: [food('a', day(5))]);
      final result = await service.sync(uid: null, items: const []);
      expect(result.status, ReminderSyncStatus.signedOut);
      expect(result.cancelled, 3);
      expect(scheduler.pending, isEmpty);
    });

    test("another user signing in removes the previous user's reminders", () async {
      await service.sync(uid: 'u1', items: [food('a', day(5), name: 'Milk')]);
      await service.sync(uid: 'u2', items: [food('x', day(5), name: 'Eggs')]);
      expect(scheduler.pending, hasLength(3));
      expect(
        scheduler.pending.values.map((r) => r.uid).toSet(),
        {'u2'},
      );
      expect(
        scheduler.pending.values.map((r) => r.title),
        everyElement(startsWith('Eggs')),
      );
    });

    group('reminders already shown', () {
      /// Schedules [item] for [uid] and shows its first reminder, as Android
      /// does at the delivery time. Returns the shown reminder's ID.
      Future<int> showReminder(String uid, FoodItem item) async {
        await service.sync(uid: uid, items: [item]);
        final id = scheduler.pending.values
            .firstWhere((r) => r.uid == uid && r.itemId == item.id)
            .id;
        scheduler.deliver(id);
        return id;
      }

      test('scheduled reminders carry their account tag', () async {
        await service.sync(uid: 'u1', items: [food('a', day(5))]);
        expect(
          scheduler.scheduledCalls.map((r) => r.tag),
          everyElement(reminderTag('u1')),
        );
        expect(DeliveredReminder(id: 1, tag: reminderTag('u1')).uid, 'u1');
        expect(const DeliveredReminder(id: 1).uid, isNull);
        expect(const DeliveredReminder(id: 1, tag: 'other').uid, isNull);
      });

      test('signing out removes shown reminders', () async {
        final shown = await showReminder('u1', food('a', day(5)));
        expect(scheduler.delivered, contains(shown));

        final result = await service.sync(uid: null, items: const []);
        expect(result.status, ReminderSyncStatus.signedOut);
        expect(scheduler.delivered, isEmpty);
        expect(scheduler.pending, isEmpty);
        expect(
          scheduler.dismissedCalls.single.tag,
          reminderTag('u1'),
          reason: 'Android needs the tag to remove a tagged notification',
        );
      });

      test("switching accounts removes the previous account's shown "
          "reminders and keeps the new account's", () async {
        final theirs = await showReminder('u1', food('a', day(5)));

        await service.beginSession('u2');
        expect(scheduler.delivered, isEmpty);
        expect(scheduler.dismissedCalls.single.id, theirs);

        final mine = await showReminder('u2', food('x', day(5), name: 'Eggs'));
        await service.beginSession('u2');
        expect(scheduler.delivered.keys, [mine]);
        expect(scheduler.pending.values.map((r) => r.uid).toSet(), {'u2'});
      });

      test(
        'reopening the app for the same account keeps its shown reminders',
        () async {
          final shown = await showReminder('u1', food('a', day(5)));

          // A new service, as after the app process restarts.
          final restarted = ExpirationReminderService(
            scheduler: scheduler,
            clock: () => now,
          );
          await restarted.beginSession('u1');
          await restarted.sync(uid: 'u1', items: [food('a', day(5))]);
          expect(scheduler.delivered, contains(shown));
          expect(scheduler.dismissedCalls, isEmpty);
        },
      );

      test(
        'syncing the same account again keeps its shown reminders',
        () async {
          final shown = await showReminder('u1', food('a', day(5)));
          await service.sync(uid: 'u1', items: [food('a', day(5))]);
          await service.sync(uid: 'u1', items: [food('a', day(5))]);
          expect(scheduler.delivered, contains(shown));
          expect(scheduler.dismissedCalls, isEmpty);
        },
      );

      test('a sign-in without beginSession still removes the previous '
          "account's shown reminders", () async {
        await showReminder('u1', food('a', day(5)));
        await service.sync(uid: 'u2', items: [food('x', day(5))]);
        expect(scheduler.delivered, isEmpty);
      });

      test('reminders shown before tagging are removed on sign out and on '
          'sign in, as their account is unknown', () async {
        scheduler.delivered[11] = null;
        await service.beginSession('u1');
        expect(scheduler.delivered, isEmpty);

        scheduler.delivered[12] = null;
        await service.sync(uid: null, items: const []);
        expect(scheduler.delivered, isEmpty);
      });

      test('pending reminders from before tagging are rescheduled with the '
          'tag', () async {
        final reminder = planReminders(
          uid: 'u1',
          items: [food('a', day(5))],
          now: now,
        ).first;
        // The previous payload format: the same fields without the revision.
        scheduler.legacyPending[reminder.id] = [
          'smart_pantry.expiration.v1',
          reminder.uid,
          reminder.itemId,
          '${reminder.daysBefore}',
          reminder.scheduledAt.toUtc().toIso8601String(),
          reminder.title,
          reminder.body,
        ].join('|');

        await service.sync(uid: 'u1', items: [food('a', day(5))]);
        expect(scheduler.legacyPending, isEmpty);
        expect(scheduler.cancelledCalls, [reminder.id]);
        expect(scheduler.pending[reminder.id]?.tag, reminderTag('u1'));
        expect(scheduler.pending, hasLength(3));
      });

      test(
        'if shown reminders cannot be read at sign in, pending ones are '
        'still cancelled and the next attempt finishes the cleanup',
        () async {
          final theirs = await showReminder('u1', food('a', day(5)));
          scheduler.failDeliveredWith = Exception('platform error');

          await service.beginSession('u2');
          expect(scheduler.pending.values.where((r) => r.uid == 'u1'), isEmpty);
          expect(scheduler.delivered, contains(theirs));

          scheduler.failDeliveredWith = null;
          await service.beginSession('u2');
          expect(scheduler.delivered, isEmpty);
        },
      );

      test('a failed sign-out cleanup is reported, not thrown', () async {
        await showReminder('u1', food('a', day(5)));
        scheduler.failDeliveredWith = Exception('platform error');

        final result = await service.sync(uid: null, items: const []);
        expect(result.status, ReminderSyncStatus.failed);
        expect(scheduler.pending, isEmpty);
      });
    });

    group('permission denied', () {
      setUp(() {
        scheduler
          ..enabled = false
          ..grantOnRequest = false;
      });

      test('schedules nothing and asks only once by itself', () async {
        final first = await service.sync(uid: 'u1', items: [food('a', day(5))]);
        final second = await service.sync(uid: 'u1', items: [food('a', day(5))]);
        expect(first.status, ReminderSyncStatus.permissionDenied);
        expect(second.status, ReminderSyncStatus.permissionDenied);
        expect(scheduler.permissionRequests, 1);
        expect(scheduler.pending, isEmpty);
        expect(scheduler.scheduledCalls, isEmpty);
      });

      test('cancels reminders scheduled before permission was revoked', () async {
        scheduler
          ..enabled = true
          ..grantOnRequest = true;
        await service.sync(uid: 'u1', items: [food('a', day(5))]);
        expect(scheduler.pending, hasLength(3));
        scheduler
          ..enabled = false
          ..grantOnRequest = false;

        final result = await service.sync(uid: 'u1', items: [food('a', day(5))]);
        expect(result.status, ReminderSyncStatus.permissionDenied);
        expect(scheduler.pending, isEmpty);
      });

      test('askPermission prompts again and schedules once granted', () async {
        await service.sync(uid: 'u1', items: [food('a', day(5))]);
        scheduler.grantOnRequest = true;

        final result = await service.sync(
          uid: 'u1',
          items: [food('a', day(5))],
          askPermission: true,
        );
        expect(scheduler.permissionRequests, 2);
        expect(result.status, ReminderSyncStatus.synced);
        expect(scheduler.pending, hasLength(3));
      });
    });

    test('permission granted at the prompt schedules right away', () async {
      scheduler.enabled = false;
      final result = await service.sync(uid: 'u1', items: [food('a', day(5))]);
      expect(scheduler.permissionRequests, 1);
      expect(result.status, ReminderSyncStatus.synced);
      expect(scheduler.pending, hasLength(3));
    });

    test('platform errors are reported, not thrown', () async {
      scheduler.failWith = StateError('plugin unavailable');
      final result = await service.sync(uid: 'u1', items: [food('a', day(5))]);
      expect(result.status, ReminderSyncStatus.failed);
      expect(result.error, isA<StateError>());
    });

    test('an empty pantry does not trigger the permission prompt', () async {
      scheduler.enabled = false;
      final result = await service.sync(uid: 'u1', items: const []);
      expect(result.status, ReminderSyncStatus.permissionDenied);
      expect(scheduler.permissionRequests, 0);

      await service.sync(uid: 'u1', items: [food('a', day(5))]);
      expect(scheduler.permissionRequests, 1);
      expect(scheduler.pending, hasLength(3));
    });

    group('account isolation', () {
      test("beginSession cancels only other users' reminders", () async {
        await service.sync(uid: 'u1', items: [food('a', day(5))]);
        await service.beginSession('u1');
        expect(scheduler.pending, hasLength(3));
        await service.beginSession('u2');
        expect(scheduler.pending, isEmpty);
      });

      test('beginSession tries again after a failure', () async {
        await service.sync(uid: 'u1', items: [food('a', day(5))]);
        scheduler.failWith = StateError('plugin unavailable');
        await service.beginSession('u2');
        expect(scheduler.pending, hasLength(3));
        scheduler.failWith = null;
        await service.beginSession('u2');
        expect(scheduler.pending, isEmpty);
      });

      test('a running sync stops when another account signs in', () async {
        late Future<void> switched;
        scheduler.beforeSchedule = () async {
          scheduler.beforeSchedule = null;
          switched = service.beginSession('u2');
        };
        final result = await service.sync(
          uid: 'u1',
          items: [food('a', day(5)), food('b', day(5))],
        );
        await switched;
        expect(result.status, ReminderSyncStatus.superseded);
        expect(scheduler.scheduledCalls, hasLength(1));
        expect(scheduler.pending, isEmpty);
      });

      test('a queued sync of the previous account never runs', () async {
        final first = service.sync(uid: 'u1', items: [food('a', day(5))]);
        final second = service.sync(uid: 'u2', items: [food('b', day(5))]);
        expect((await first).status, ReminderSyncStatus.superseded);
        await second;
        expect(scheduler.scheduledCalls.map((r) => r.uid).toSet(), {'u2'});
      });

      test('signing out while the permission prompt is open', () async {
        late Future<ReminderSyncResult> signedOut;
        scheduler
          ..enabled = false
          ..duringPrompt = () async {
            signedOut = service.sync(uid: null, items: const []);
          };
        final result = await service.sync(
          uid: 'u1',
          items: [food('a', day(5))],
        );
        expect(result.status, ReminderSyncStatus.superseded);
        expect((await signedOut).status, ReminderSyncStatus.signedOut);
        expect(scheduler.scheduledCalls, isEmpty);
      });
    });

    test('concurrent syncs run in order and end with the latest pantry', () async {
      final first = service.sync(uid: 'u1', items: [food('a', day(5))]);
      final second = service.sync(uid: 'u1', items: [food('b', day(5))]);
      await Future.wait([first, second]);
      expect(scheduler.pending.values.map((r) => r.itemId).toSet(), {'b'});
    });
  });
}
