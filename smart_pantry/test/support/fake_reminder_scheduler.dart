import 'package:smart_pantry/features/expiration/expiration.dart';

/// In-memory [ReminderScheduler] that records every call.
class FakeReminderScheduler implements ReminderScheduler {
  FakeReminderScheduler({this.enabled = true, this.grantOnRequest = true});

  /// Whether notifications are currently allowed.
  bool enabled;

  /// What the permission prompt returns.
  bool grantOnRequest;

  /// Runs before each schedule call, for example to switch accounts midway.
  Future<void> Function()? beforeSchedule;

  /// Runs before pending reminders are read.
  Future<void> Function()? duringPending;

  /// Runs while the permission prompt is open.
  Future<void> Function()? duringPrompt;

  /// When set, every call throws it.
  Object? failWith;

  /// When set, reading delivered reminders throws it.
  Object? failDeliveredWith;

  final Map<int, ExpirationReminder> pending = {};

  /// Pending reminders scheduled by an earlier app version, by ID: payloads
  /// in an older format.
  final Map<int, String> legacyPending = {};

  /// Reminders shown in the notification shade: ID to Android tag.
  final Map<int, String?> delivered = {};
  final List<DeliveredReminder> dismissedCalls = [];
  final List<ExpirationReminder> scheduledCalls = [];
  final List<int> cancelledCalls = [];
  int permissionRequests = 0;
  int settingsOpened = 0;

  void _check() {
    if (failWith case final error?) throw error;
  }

  @override
  Future<bool> notificationsEnabled() async {
    _check();
    return enabled;
  }

  @override
  Future<bool> requestPermission() async {
    _check();
    permissionRequests++;
    await duringPrompt?.call();
    enabled = grantOnRequest;
    return enabled;
  }

  @override
  Future<bool> openSettings() async {
    settingsOpened++;
    return true;
  }

  @override
  Future<List<ScheduledReminder>> pendingReminders() async {
    _check();
    await duringPending?.call();
    return [
      for (final reminder in pending.values)
        ScheduledReminder(id: reminder.id, payload: reminder.payload),
      for (final MapEntry(:key, :value) in legacyPending.entries)
        ScheduledReminder(id: key, payload: value),
    ];
  }

  @override
  Future<void> schedule(ExpirationReminder reminder) async {
    _check();
    await beforeSchedule?.call();
    scheduledCalls.add(reminder);
    pending[reminder.id] = reminder;
  }

  @override
  Future<void> cancel(int id) async {
    _check();
    cancelledCalls.add(id);
    pending.remove(id);
    legacyPending.remove(id);
    // Like Android: cancelling by ID alone only removes an untagged
    // notification from the shade.
    if (delivered.containsKey(id) && delivered[id] == null) {
      delivered.remove(id);
    }
  }

  /// Shows the pending reminder [id], as Android does at its delivery time.
  void deliver(int id) {
    final reminder = pending.remove(id)!;
    delivered[id] = reminder.tag;
  }

  @override
  Future<List<DeliveredReminder>> deliveredReminders() async {
    _check();
    if (failDeliveredWith case final error?) throw error;
    return [
      for (final MapEntry(:key, :value) in delivered.entries)
        DeliveredReminder(id: key, tag: value),
    ];
  }

  @override
  Future<void> dismiss(DeliveredReminder reminder) async {
    _check();
    dismissedCalls.add(reminder);
    // Android removes a shown notification only when the tag matches too.
    if (delivered.containsKey(reminder.id) &&
        delivered[reminder.id] == reminder.tag) {
      delivered.remove(reminder.id);
    }
  }

  void clearCalls() {
    scheduledCalls.clear();
    cancelledCalls.clear();
    dismissedCalls.clear();
  }
}
