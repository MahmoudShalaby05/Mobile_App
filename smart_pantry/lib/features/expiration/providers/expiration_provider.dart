import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../models/food_item.dart';
import '../../../providers/firebase_providers.dart';
import '../../pantry/providers/pantry_provider.dart';
import '../services/expiration_service.dart';
import '../services/notification_service.dart';

/// Current time. Override in tests to fix "today".
final expirationClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

/// The signed-in user's pantry with expiration status, ordered for Use First.
///
/// Built on [pantryItemsProvider], so it has the same loading and error
/// states, reads only `users/{uid}/pantryItems` of the signed-in user, and
/// updates in real time. Statuses are computed when the pantry changes.
final expirationProvider = Provider<AsyncValue<List<ExpirationEntry>>>((ref) {
  final now = ref.watch(expirationClockProvider);
  return ref
      .watch(pantryItemsProvider)
      .whenData((items) => useFirstEntries(items, now()));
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
/// While watched, every pantry change (add, edit, delete, consume) and every
/// sign-in, sign-out or account switch re-syncs the reminders. Watch it from a
/// widget that stays mounted for the whole signed-in session, such as the app
/// shell, so reminders stay correct on every tab:
///
/// ```dart
/// ref.watch(expirationReminderSyncProvider);
/// ```
///
/// If the pantry cannot be loaded, scheduled reminders are left unchanged and
/// the result is [ReminderSyncStatus.failed].
final expirationReminderSyncProvider =
    AsyncNotifierProvider<ExpirationReminderSync, ReminderSyncResult>(
      ExpirationReminderSync.new,
    );

class ExpirationReminderSync extends AsyncNotifier<ReminderSyncResult> {
  @override
  Future<ReminderSyncResult> build() async {
    if (!ref.watch(remindersSupportedProvider)) {
      return const ReminderSyncResult(ReminderSyncStatus.unsupported);
    }
    final service = ref.watch(expirationReminderServiceProvider);
    try {
      final user = await ref.watch(authStateProvider.future);
      if (user == null) return await service.sync(uid: null, items: const []);
      final items = await ref.watch(pantryItemsProvider.future);
      return await service.sync(uid: user.uid, items: items);
    } catch (error) {
      // The session or pantry is unavailable. Keep existing reminders rather
      // than cancelling them on a temporary error.
      return ReminderSyncResult(ReminderSyncStatus.failed, error: error);
    }
  }

  /// Shows the notification permission prompt again, then re-syncs.
  ///
  /// Returns the new result. When notifications are still blocked, the caller
  /// can offer [openNotificationSettings].
  Future<ReminderSyncResult?> allowNotifications() async {
    if (!ref.read(remindersSupportedProvider)) return null;
    final uid = ref.read(authStateProvider).value?.uid;
    final List<FoodItem>? items = ref.read(pantryItemsProvider).value;
    if (uid == null || items == null) return null;
    final result = await ref
        .read(expirationReminderServiceProvider)
        .sync(uid: uid, items: items, askPermission: true);
    if (ref.mounted) state = AsyncData(result);
    return result;
  }

  /// Opens the system notification settings for this app.
  Future<bool> openNotificationSettings() =>
      ref.read(expirationReminderServiceProvider).openNotificationSettings();
}
