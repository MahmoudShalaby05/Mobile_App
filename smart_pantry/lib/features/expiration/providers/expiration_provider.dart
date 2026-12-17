import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../providers/firebase_providers.dart';
import '../../pantry/providers/pantry_provider.dart';
import '../services/expiration_service.dart';
import '../services/notification_service.dart';

/// Current time. Override in tests to fix "today".
final expirationClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

/// Counts returns from the background.
///
/// The only lifecycle listener of this feature. The providers below watch it,
/// instead of each adding a listener that could be disposed while Flutter is
/// still notifying listeners.
final _appResumesProvider = NotifierProvider<_AppResumes, int>(_AppResumes.new);

class _AppResumes extends Notifier<int> {
  @override
  int build() {
    final lifecycle = AppLifecycleListener(onResume: () => state++);
    ref.onDispose(lifecycle.dispose);
    return 0;
  }
}

/// Today's local calendar date, at 00:00.
///
/// Changes only when the date does: at local midnight while the app is open,
/// or when the app returns from the background on a later day. Watch it from
/// anything that shows or uses days remaining. It uses one timer, and makes no
/// database requests.
final calendarDayProvider = NotifierProvider<CalendarDay, DateTime>(
  CalendarDay.new,
);

class CalendarDay extends Notifier<DateTime> {
  @override
  DateTime build() {
    // Timers stop while Android suspends the app, so check again on resume.
    ref.watch(_appResumesProvider);
    final now = ref.watch(expirationClockProvider)();
    final midnight = Timer(
      // The local DateTime constructor gives the real next midnight, also on
      // the 23- and 25-hour days around daylight-saving changes.
      DateTime(now.year, now.month, now.day + 1).difference(now),
      ref.invalidateSelf,
    );
    ref.onDispose(midnight.cancel);
    return DateTime(now.year, now.month, now.day);
  }
}

/// The signed-in user's pantry with expiration status, ordered for Use First.
///
/// Built on [pantryItemsProvider], so it reads only `users/{uid}/pantryItems`
/// of the signed-in user and updates in real time. Statuses are recomputed
/// when the pantry or the calendar day changes. While another account loads or
/// fails to load, no entries of the previous account are exposed.
final expirationProvider = Provider<AsyncValue<List<ExpirationEntry>>>((ref) {
  final today = ref.watch(calendarDayProvider);
  return ref
      .watch(pantryItemsProvider)
      .when(
        data: (items) => AsyncData(useFirstEntries(items, today)),
        error: AsyncError.new,
        loading: () => const AsyncLoading(),
      );
});

/// Whether this platform can show expiration reminders. Only the Android app
/// has notification support. Guest mode on web and desktop does not.
final remindersSupportedProvider = Provider<bool>(
  (ref) => !kIsWeb && defaultTargetPlatform == TargetPlatform.android,
);

/// Notification backend. Override in tests with a fake [ReminderScheduler].
final reminderSchedulerProvider = Provider<ReminderScheduler>(
  (ref) => LocalNotificationReminderScheduler(),
);

final expirationReminderServiceProvider = Provider<ExpirationReminderService>(
  (ref) => ExpirationReminderService(
    scheduler: ref.watch(reminderSchedulerProvider),
    clock: ref.watch(expirationClockProvider),
  ),
);

/// Keeps expiration reminders in sync with the signed-in user's pantry.
///
/// While listened to, the reminders are re-synced after every pantry change
/// (add, edit, delete, consume, purchase), every sign-in, sign-out or account
/// switch, at midnight, and when the app returns from the background. The app
/// shell listens to it once for the whole session (`_SessionApp` in
/// `app.dart`), so no screen has to be open.
///
/// Reminders belong to a user ID. When it changes, the previous user's
/// reminders are cancelled before the new pantry is even loaded. If that
/// pantry then fails to load, the result is [ReminderSyncStatus.failed], and
/// only reminders of the signed-in user are kept.
final expirationReminderSyncProvider =
    AsyncNotifierProvider<ExpirationReminderSync, ReminderSyncResult>(
      ExpirationReminderSync.new,
    );

class ExpirationReminderSync extends AsyncNotifier<ReminderSyncResult> {
  @override
  Future<ReminderSyncResult> build() async {
    // Keep this build's own ref. `this.ref` always points at the latest build,
    // so after an await an outdated build could otherwise combine its user with
    // the next user's pantry.
    final ref = this.ref;
    if (!ref.watch(remindersSupportedProvider)) {
      return const ReminderSyncResult(ReminderSyncStatus.unsupported);
    }
    ref.watch(calendarDayProvider);
    // The notification permission or time zone may have changed meanwhile.
    ref.watch(_appResumesProvider);

    final service = ref.watch(expirationReminderServiceProvider);
    try {
      final uid = (await ref.watch(authStateProvider.future))?.uid;
      if (!ref.mounted) return _superseded;
      if (uid == null) return await service.sync(uid: null, items: const []);

      await service.beginSession(uid);
      if (!ref.mounted) return _superseded;
      final items = await ref.watch(pantryItemsProvider.future);
      if (!_isCurrent(ref, uid)) return _superseded;
      return await service.sync(uid: uid, items: items);
    } catch (error) {
      // The session or pantry is unavailable. The signed-in user's own
      // reminders stay, so a temporary error does not lose them.
      return ReminderSyncResult(ReminderSyncStatus.failed, error: error);
    }
  }

  static const _superseded = ReminderSyncResult(ReminderSyncStatus.superseded);

  static bool _isCurrent(Ref ref, String uid) =>
      ref.mounted && ref.read(authStateProvider).value?.uid == uid;

  /// Shows the notification permission prompt again, then re-syncs.
  ///
  /// Returns the new result, or null when there is no loaded pantry. When
  /// notifications are still blocked, the caller can offer
  /// [openNotificationSettings].
  Future<ReminderSyncResult?> allowNotifications() async {
    final ref = this.ref;
    if (!ref.read(remindersSupportedProvider)) return null;
    final uid = ref.read(authStateProvider).value?.uid;
    final pantry = ref.read(pantryItemsProvider);
    // While loading or failed, the retained value may be another account's.
    if (uid == null || pantry.isLoading || pantry.hasError) return null;
    final result = await ref
        .read(expirationReminderServiceProvider)
        .sync(uid: uid, items: pantry.requireValue, askPermission: true);
    if (_isCurrent(ref, uid)) state = AsyncData(result);
    return result;
  }

  /// Opens the system notification settings for this app.
  Future<bool> openNotificationSettings() =>
      ref.read(expirationReminderServiceProvider).openNotificationSettings();
}
