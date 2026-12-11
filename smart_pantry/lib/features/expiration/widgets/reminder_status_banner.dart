import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../theme/pantry_theme.dart';
import '../providers/expiration_provider.dart';
import '../services/notification_service.dart';

/// Keeps expiration reminders in sync while shown, and asks the user to allow
/// notifications when they are blocked.
///
/// Shows nothing unless notifications are blocked. Returning to the app (for
/// example from the system settings) re-checks the permission.
class ReminderStatusBanner extends ConsumerStatefulWidget {
  const ReminderStatusBanner({super.key});

  @override
  ConsumerState<ReminderStatusBanner> createState() =>
      _ReminderStatusBannerState();
}

class _ReminderStatusBannerState extends ConsumerState<ReminderStatusBanner> {
  late final AppLifecycleListener _lifecycle;

  /// Set after the prompt was shown and notifications stayed blocked. Android
  /// stops showing the prompt after repeated denials, so offer the settings.
  bool _offerSettings = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () => ref.invalidate(expirationReminderSyncProvider),
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _allow() async {
    setState(() => _busy = true);
    final notifier = ref.read(expirationReminderSyncProvider.notifier);
    try {
      if (_offerSettings) {
        await notifier.openNotificationSettings();
      } else {
        final result = await notifier.allowNotifications();
        if (mounted &&
            result?.status == ReminderSyncStatus.permissionDenied) {
          setState(() => _offerSettings = true);
        }
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = ref.watch(expirationReminderSyncProvider).value?.status;
    if (status != ReminderSyncStatus.permissionDenied) {
      return const SizedBox.shrink();
    }
    return Card(
      key: const ValueKey('reminder-permission-banner'),
      color: peach,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 16),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.notifications_off_outlined, color: clay),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Expiration reminders are off',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              _offerSettings
                  ? 'Turn on notifications for Smart Pantry in your device '
                        'settings to get reminders.'
                  : 'Allow notifications to be reminded 3 days before, '
                        '1 day before and on the day food expires.',
            ),
            const SizedBox(height: 10),
            FilledButton(
              onPressed: _busy ? null : _allow,
              child: Text(
                _offerSettings ? 'Open settings' : 'Allow notifications',
              ),
            ),
          ],
        ),
      ),
    );
  }
}
