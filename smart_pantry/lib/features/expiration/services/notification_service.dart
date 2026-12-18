import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../../models/food_item.dart';

/// Fixed reminder schedule: days before the expiration date.
const reminderDaysBefore = [3, 1, 0];

/// Local hour (24 h clock) at which reminders are delivered.
const reminderHour = 9;

/// Upper bound on scheduled reminders. Android limits how many alarms one app
/// may hold (500), so only the earliest reminders are kept. The rest are
/// scheduled by later syncs as earlier ones are delivered.
const maxScheduledReminders = 400;

/// Marks notifications owned by this feature, so other notifications the app
/// might schedule in future are never cancelled by expiration sync.
const _payloadPrefix = 'smart_pantry.expiration.v1';

/// Last field of every payload. Changing it changes every payload, so the next
/// sync reschedules all pending reminders in the current format. r2 added the
/// account tag ([reminderTag]).
const _payloadRevision = 'r2';

/// Android notification channel used only by expiration reminders.
const _channelId = 'expiration_reminders';

/// Android notification tag naming the account a reminder belongs to.
///
/// Android keeps the tag on a notification after it is shown, unlike the
/// payload, so reminders already in the notification shade can be traced to
/// their account and removed when that account signs out.
String reminderTag(String uid) => '$_payloadPrefix|$uid';

/// Stable notification ID for one reminder of one pantry item.
///
/// Derived from the user ID, item ID and reminder offset with 32-bit FNV-1a,
/// because [String.hashCode] can differ between app runs. The result is a
/// positive 31-bit integer, as Android notification IDs are Java ints.
int reminderNotificationId(String uid, String itemId, int daysBefore) {
  var hash = 0x811c9dc5;
  for (final unit in '$uid/$itemId/$daysBefore'.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0xffffffff;
  }
  return hash & 0x7fffffff;
}

/// One planned reminder notification.
class ExpirationReminder {
  const ExpirationReminder({
    required this.id,
    required this.uid,
    required this.itemId,
    required this.daysBefore,
    required this.scheduledAt,
    required this.title,
    required this.body,
  });

  final int id;
  final String uid;
  final String itemId;

  /// 3, 1 or 0 days before the expiration date.
  final int daysBefore;

  /// Local delivery time.
  final DateTime scheduledAt;
  final String title;
  final String body;

  /// Android notification tag: see [reminderTag].
  String get tag => reminderTag(uid);

  /// Stored with the notification. Any change to the delivery time or text
  /// produces a different payload, which triggers a reschedule.
  String get payload => [
    _payloadPrefix,
    uid,
    itemId,
    '$daysBefore',
    scheduledAt.toUtc().toIso8601String(),
    title,
    body,
    _payloadRevision,
  ].join('|');
}

/// Reminders for [items] that are still in the future at [now].
///
/// Each item gets up to three reminders at [reminderHour] local time: three
/// days before, one day before and on the expiration date. Times at or before
/// [now] are skipped, so an item added the day before it expires only gets
/// that day's reminders, and expired items get none. The result is ordered by
/// delivery time and capped at [maxScheduledReminders].
List<ExpirationReminder> planReminders({
  required String uid,
  required Iterable<FoodItem> items,
  required DateTime now,
}) {
  final reminders = <ExpirationReminder>[];
  final usedIds = <int>{};
  for (final item in items) {
    final expiration = item.expirationDate;
    for (final daysBefore in reminderDaysBefore) {
      // The local DateTime constructor normalizes day underflow and keeps the
      // wall-clock hour across daylight-saving changes.
      final at = DateTime(
        expiration.year,
        expiration.month,
        expiration.day - daysBefore,
        reminderHour,
      );
      if (!at.isAfter(now)) continue;
      final id = reminderNotificationId(uid, item.id, daysBefore);
      if (!usedIds.add(id)) {
        developer.log(
          'Skipped reminder for ${item.id}: notification ID collision.',
          name: 'expiration',
        );
        continue;
      }
      reminders.add(
        ExpirationReminder(
          id: id,
          uid: uid,
          itemId: item.id,
          daysBefore: daysBefore,
          scheduledAt: at,
          title: switch (daysBefore) {
            0 => '${item.name} expires today',
            1 => '${item.name} expires tomorrow',
            _ => '${item.name} expires in $daysBefore days',
          },
          body:
              'Expiration date ${formatFoodDate(expiration)}. '
              'Use it first to avoid waste.',
        ),
      );
    }
  }
  reminders.sort((a, b) {
    final byTime = a.scheduledAt.compareTo(b.scheduledAt);
    return byTime != 0 ? byTime : a.id.compareTo(b.id);
  });
  return reminders.length > maxScheduledReminders
      ? reminders.sublist(0, maxScheduledReminders)
      : reminders;
}

/// A reminder already registered with the operating system.
class ScheduledReminder {
  const ScheduledReminder({required this.id, required this.payload});

  final int id;
  final String payload;

  /// User ID the reminder was scheduled for.
  String get uid => payload.split('|')[1];
}

/// An expiration reminder already shown in the notification shade.
///
/// Delivered reminders are no longer pending, so they must be found and
/// removed separately.
class DeliveredReminder {
  const DeliveredReminder({required this.id, this.tag});

  final int id;

  /// Android notification tag. Null for reminders shown before reminders
  /// carried an account tag.
  final String? tag;

  /// Account the reminder belongs to, or null if unknown.
  String? get uid {
    const prefix = '$_payloadPrefix|';
    final tag = this.tag;
    return tag != null && tag.startsWith(prefix)
        ? tag.substring(prefix.length)
        : null;
  }
}

/// Platform notification operations used by [ExpirationReminderService].
abstract class ReminderScheduler {
  /// Whether the app may currently post notifications.
  Future<bool> notificationsEnabled();

  /// Shows the system permission prompt where supported. Returns whether
  /// notifications are allowed afterwards.
  Future<bool> requestPermission();

  /// Opens the system notification settings for this app. Used once the
  /// permission prompt can no longer be shown. Returns whether it opened.
  Future<bool> openSettings();

  /// Pending reminders created by this feature, and no other notifications.
  Future<List<ScheduledReminder>> pendingReminders();

  /// Schedules [reminder], replacing any pending notification with its ID.
  Future<void> schedule(ExpirationReminder reminder);

  /// Cancels the pending reminder with [id].
  Future<void> cancel(int id);

  /// Expiration reminders currently shown in the notification shade.
  Future<List<DeliveredReminder>> deliveredReminders();

  /// Removes [reminder] from the notification shade.
  Future<void> dismiss(DeliveredReminder reminder);
}

/// [ReminderScheduler] backed by `flutter_local_notifications` on Android.
class LocalNotificationReminderScheduler implements ReminderScheduler {
  LocalNotificationReminderScheduler([FlutterLocalNotificationsPlugin? plugin])
    : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _plugin;
  Future<void>? _initialized;

  static NotificationDetails _details(String tag) => NotificationDetails(
    android: AndroidNotificationDetails(
      _channelId,
      'Expiration reminders',
      channelDescription: 'Reminders before pantry items expire.',
      importance: Importance.high,
      priority: Priority.high,
      tag: tag,
    ),
  );

  Future<void> _ready() {
    return _initialized ??= _plugin
        .initialize(
          settings: const InitializationSettings(
            android: AndroidInitializationSettings('@mipmap/ic_launcher'),
          ),
        )
        .then<void>((_) {}, onError: (Object error, StackTrace stackTrace) {
          // Allow a later call to retry initialization.
          _initialized = null;
          Error.throwWithStackTrace(error, stackTrace);
        });
  }

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  @override
  Future<bool> notificationsEnabled() async {
    await _ready();
    return await _android?.areNotificationsEnabled() ?? false;
  }

  @override
  Future<bool> requestPermission() async {
    await _ready();
    return await _android?.requestNotificationsPermission() ?? false;
  }

  @override
  Future<bool> openSettings() async {
    await _ready();
    return await _android?.openAppNotificationSettings() ?? false;
  }

  @override
  Future<List<ScheduledReminder>> pendingReminders() async {
    await _ready();
    final pending = await _plugin.pendingNotificationRequests();
    return [
      for (final request in pending)
        if (request.payload case final payload?
            when payload.startsWith('$_payloadPrefix|'))
          ScheduledReminder(id: request.id, payload: payload),
    ];
  }

  @override
  Future<void> schedule(ExpirationReminder reminder) async {
    await _ready();
    await _plugin.zonedSchedule(
      id: reminder.id,
      // An absolute instant: the local wall-clock time was resolved when the
      // reminder was planned. A time zone change produces a new payload and
      // a reschedule on the next sync.
      scheduledDate: tz.TZDateTime.from(reminder.scheduledAt, tz.UTC),
      notificationDetails: _details(reminder.tag),
      // Inexact delivery needs no exact-alarm permission and may arrive a few
      // minutes late, which is fine for a daily reminder.
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      title: reminder.title,
      body: reminder.body,
      payload: reminder.payload,
    );
  }

  @override
  Future<void> cancel(int id) async {
    await _ready();
    await _plugin.cancel(id: id);
  }

  @override
  Future<List<DeliveredReminder>> deliveredReminders() async {
    await _ready();
    final android = _android;
    if (android == null) return const [];
    final active = await android.getActiveNotifications();
    return [
      for (final notification in active)
        if (notification.id case final id?
            // The channel finds reminders shown before they were tagged. It is
            // reported on Android 8.0 or newer only, the tag on every version.
            when notification.channelId == _channelId ||
                (notification.tag?.startsWith('$_payloadPrefix|') ?? false))
          DeliveredReminder(id: id, tag: notification.tag),
    ];
  }

  @override
  Future<void> dismiss(DeliveredReminder reminder) async {
    await _ready();
    // Android identifies a shown notification by its tag and ID together.
    await _plugin.cancel(id: reminder.id, tag: reminder.tag);
  }
}

/// Outcome of one reminder sync.
enum ReminderSyncStatus {
  /// Reminders match the pantry.
  synced,

  /// No signed-in user. All expiration reminders were cancelled.
  signedOut,

  /// Notifications are blocked. All expiration reminders were cancelled.
  permissionDenied,

  /// Another account became active before this sync finished. Its own sync
  /// replaces this one.
  superseded,

  /// This platform has no notification support (guest mode on web/desktop).
  unsupported,

  /// The sync failed. See [ReminderSyncResult.error].
  failed,
}

class ReminderSyncResult {
  const ReminderSyncResult(
    this.status, {
    this.scheduled = 0,
    this.cancelled = 0,
    this.error,
  });

  final ReminderSyncStatus status;

  /// Reminders that are pending after the sync.
  final int scheduled;

  /// Reminders cancelled by the sync.
  final int cancelled;
  final Object? error;
}

/// Keeps scheduled reminders equal to the reminders planned for the pantry.
///
/// Each sync compares the pending reminders with [planReminders]:
/// - reminders for items no longer in the pantry (deleted or consumed) are
///   cancelled;
/// - reminders whose time or text changed (for example a new expiration date)
///   are rescheduled under the same ID;
/// - unchanged reminders are left alone, so nothing is ever duplicated;
/// - reminders of any other user are cancelled, so one account's food names
///   never appear after another account signs in. This includes reminders
///   already shown in the notification shade, which are also removed on sign
///   out. Reminders of unknown owner, shown before reminders were tagged with
///   their account, are removed too.
///
/// Operations run one at a time, in call order. The user of the latest call is
/// the active one: a sync still running for an earlier user stops scheduling.
class ExpirationReminderService {
  ExpirationReminderService({
    required this._scheduler,
    this._clock = DateTime.now,
  });

  final ReminderScheduler _scheduler;
  final DateTime Function() _clock;
  Future<void> _queue = Future.value();
  bool _permissionRequested = false;

  /// User of the latest [beginSession] or [sync] call. Null when signed out.
  String? _activeUid;

  /// User for whom all other users' reminders are known to be cancelled.
  String? _isolatedUid;

  Future<T> _enqueue<T>(Future<T> Function() operation) {
    final result = _queue.then((_) => operation());
    _queue = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  /// Makes [uid] the active user and removes every other user's reminders,
  /// pending or already shown. The user's own shown reminders stay.
  ///
  /// Call this before loading the user's pantry, so a pantry that is slow or
  /// fails to load cannot leave another account's reminders scheduled. Repeated
  /// calls for the same user do nothing. If cancelling fails, the next call
  /// tries again.
  Future<void> beginSession(String uid) {
    _activeUid = uid;
    if (_isolatedUid == uid) return Future.value();
    return _enqueue(() async {
      if (_activeUid != uid) return;
      try {
        await _cancelAll([
          for (final reminder in await _scheduler.pendingReminders())
            if (reminder.uid != uid) reminder,
        ]);
        await _dismissOthers(uid);
        _isolatedUid = uid;
      } catch (error, stackTrace) {
        developer.log(
          "Could not cancel the previous account's reminders.",
          name: 'expiration',
          error: error,
          stackTrace: stackTrace,
        );
      }
    });
  }

  /// Brings scheduled reminders in line with [items] for [uid].
  ///
  /// A null [uid] cancels every expiration reminder and removes those already
  /// shown. The system permission
  /// prompt is shown at most once per service, when there is a first reminder
  /// to schedule. With [askPermission], as from an "Allow notifications"
  /// button, it is always shown.
  Future<ReminderSyncResult> sync({
    required String? uid,
    required List<FoodItem> items,
    bool askPermission = false,
  }) {
    _activeUid = uid;
    return _enqueue(
      () => _sync(uid: uid, items: items, askPermission: askPermission),
    );
  }

  Future<ReminderSyncResult> _sync({
    required String? uid,
    required List<FoodItem> items,
    required bool askPermission,
  }) async {
    const superseded = ReminderSyncResult(ReminderSyncStatus.superseded);
    if (uid != _activeUid) return superseded;
    try {
      final pending = await _scheduler.pendingReminders();
      if (uid == null) {
        await _cancelAll(pending);
        await _dismissOthers(null);
        _isolatedUid = null;
        return ReminderSyncResult(
          ReminderSyncStatus.signedOut,
          cancelled: pending.length,
        );
      }

      // Covers a sign-in whose beginSession could not finish its cleanup.
      if (_isolatedUid != uid) await _dismissOthers(uid);

      var allowed = await _scheduler.notificationsEnabled();
      if (!allowed &&
          (askPermission ||
              !_permissionRequested &&
                  planReminders(
                    uid: uid,
                    items: items,
                    now: _clock(),
                  ).isNotEmpty)) {
        _permissionRequested = true;
        allowed = await _scheduler.requestPermission();
      }
      // The account may have changed while the prompt was open.
      if (uid != _activeUid) return superseded;
      if (!allowed) {
        await _cancelAll(pending);
        return ReminderSyncResult(
          ReminderSyncStatus.permissionDenied,
          cancelled: pending.length,
        );
      }

      final planned = planReminders(uid: uid, items: items, now: _clock());
      final plannedPayloads = {for (final r in planned) r.id: r.payload};
      final pendingPayloads = {for (final p in pending) p.id: p.payload};

      var cancelled = 0;
      for (final reminder in pending) {
        if (plannedPayloads[reminder.id] != reminder.payload) {
          await _scheduler.cancel(reminder.id);
          cancelled++;
        }
      }
      var scheduled = 0;
      for (final reminder in planned) {
        if (uid != _activeUid) return superseded;
        if (pendingPayloads[reminder.id] == reminder.payload) {
          scheduled++;
          continue;
        }
        try {
          await _scheduler.schedule(reminder);
          scheduled++;
        } on ArgumentError catch (error) {
          // The delivery time passed while this sync was running.
          developer.log(
            'Skipped reminder ${reminder.id}: ${error.message}',
            name: 'expiration',
          );
        }
      }
      return ReminderSyncResult(
        ReminderSyncStatus.synced,
        scheduled: scheduled,
        cancelled: cancelled,
      );
    } catch (error, stackTrace) {
      developer.log(
        'Expiration reminder sync failed.',
        name: 'expiration',
        error: error,
        stackTrace: stackTrace,
      );
      return ReminderSyncResult(ReminderSyncStatus.failed, error: error);
    }
  }

  /// Opens the system notification settings for this app.
  Future<bool> openNotificationSettings() async {
    try {
      return await _scheduler.openSettings();
    } catch (error) {
      developer.log(
        'Could not open notification settings.',
        name: 'expiration',
        error: error,
      );
      return false;
    }
  }

  Future<void> _cancelAll(List<ScheduledReminder> pending) async {
    for (final reminder in pending) {
      await _scheduler.cancel(reminder.id);
    }
  }

  /// Removes shown reminders that do not belong to [uid]: all of them when
  /// [uid] is null, and always those of unknown owner.
  Future<void> _dismissOthers(String? uid) async {
    for (final reminder in await _scheduler.deliveredReminders()) {
      if (uid == null || reminder.uid != uid) {
        await _scheduler.dismiss(reminder);
      }
    }
  }
}
