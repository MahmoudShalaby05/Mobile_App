/// Member 3 public API: expiration monitoring, Use First and reminders.
///
/// Reads the signed-in user's pantry at `users/{uid}/pantryItems` through
/// Member 2's `pantryItemsProvider`. Stores nothing in Firestore.
///
/// Providers
/// - [expirationProvider] → `AsyncValue<List<ExpirationEntry>>`, the pantry
///   with status, soonest to expire first
/// - [expirationReminderSyncProvider] → `AsyncValue<ReminderSyncResult>`;
///   watch it for the whole signed-in session to keep reminders in sync
/// - [expirationClockProvider], [reminderSchedulerProvider],
///   [remindersSupportedProvider], [expirationReminderServiceProvider]:
///   infrastructure, overridable in tests
///
/// Widgets
/// - `UseFirstPage(items: ...)`: Use First list for an already-loaded pantry
///   (guest or signed in)
/// - `UseFirstScreen()`: loads the signed-in pantry itself, with loading,
///   error and empty states
/// - `ExpirationItemCard`, `ExpirationStatusBadge`, `ExpirationSummary`
///
/// Usage in the app shell:
/// ```dart
/// // Once, in a widget mounted for the whole signed-in session:
/// ref.watch(expirationReminderSyncProvider);
///
/// // Use First tab:
/// const UseFirstScreen();
///
/// // Counting urgent items elsewhere:
/// final urgent = ref.watch(expirationProvider).value
///     ?.where((e) => e.status != ExpirationStatus.fresh)
///     .length;
/// ```
library;

export 'providers/expiration_provider.dart';
export 'screens/use_first_screen.dart';
export 'services/expiration_service.dart';
export 'services/notification_service.dart'
    show
        ExpirationReminder,
        ExpirationReminderService,
        LocalNotificationReminderScheduler,
        ReminderScheduler,
        ReminderSyncResult,
        ReminderSyncStatus,
        ScheduledReminder,
        maxScheduledReminders,
        planReminders,
        reminderDaysBefore,
        reminderHour,
        reminderNotificationId;
export 'use_first_page.dart';
export 'widgets/expiration_item_card.dart';
export 'widgets/reminder_status_banner.dart';
