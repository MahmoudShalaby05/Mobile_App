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

  final Map<int, ExpirationReminder> pending = {};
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
  }

  void clearCalls() {
    scheduledCalls.clear();
    cancelledCalls.clear();
  }
}
