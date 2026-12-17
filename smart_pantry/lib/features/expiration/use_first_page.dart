import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/food_item.dart';
import '../../theme/pantry_theme.dart';
import '../../widgets/pantry_widgets.dart';
import 'providers/expiration_provider.dart';
import 'services/expiration_service.dart';
import 'widgets/expiration_item_card.dart';
import 'widgets/reminder_status_banner.dart';

/// Use First list for an already-loaded pantry.
///
/// Items that need attention (expired, or expiring within three days) come
/// first. Fresh items follow in their own section, so they never look urgent.
/// Both are ordered soonest to expire first. Works with the guest demo pantry
/// and with the signed-in pantry.
///
/// Inside a [ProviderScope] it also updates when the calendar day changes, and
/// asks for the notification permission when it is missing. For a version that
/// loads the pantry itself, with loading and error states, use
/// `UseFirstScreen`.
class UseFirstPage extends StatelessWidget {
  const UseFirstPage({required this.items, super.key});

  final List<FoodItem> items;

  /// Shown under the page title.
  static const description =
      'See what has expired or expires within three days.';

  @override
  Widget build(BuildContext context) => _hasProviderScope(context)
      ? Consumer(
          builder: (context, ref, _) => _content(
            context,
            ref.watch(calendarDayProvider),
            banner: const ReminderStatusBanner(),
          ),
        )
      : _content(context, DateTime.now());

  Widget _content(BuildContext context, DateTime today, {Widget? banner}) {
    final entries = useFirstEntries(items, today);
    final attention = entries.where((entry) => entry.needsAttention);
    final fresh = entries.where((entry) => !entry.needsAttention);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const PageHeading('Use first', description),
        ?banner,
        if (entries.isEmpty)
          const UseFirstEmptyState()
        else ...[
          ExpirationSummary(countByStatus(entries)),
          const SizedBox(height: 16),
          if (attention.isEmpty)
            const Text(
              'You’re all caught up.',
              key: ValueKey('use-first-caught-up'),
            ),
          for (final entry in attention) ExpirationItemCard(entry),
          if (fresh.isNotEmpty) ...[
            const SizedBox(height: 16),
            Semantics(
              header: true,
              child: Text(
                'Still fresh',
                key: const ValueKey('use-first-fresh'),
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            const SizedBox(height: 4),
            const Text('No rush. These have more than three days left.'),
            const SizedBox(height: 12),
            for (final entry in fresh) ExpirationItemCard(entry),
          ],
        ],
      ],
    );
  }

  /// The page also works without Riverpod. Reminders do not apply there.
  static bool _hasProviderScope(BuildContext context) {
    try {
      ProviderScope.containerOf(context, listen: false);
      return true;
    } on StateError {
      return false;
    }
  }
}

/// Shown on the Use First screen when the pantry has no items.
class UseFirstEmptyState extends StatelessWidget {
  const UseFirstEmptyState({super.key});

  @override
  Widget build(BuildContext context) => const Padding(
    key: ValueKey('use-first-empty'),
    padding: EdgeInsets.symmetric(vertical: 40),
    child: Column(
      children: [
        Icon(Icons.kitchen_outlined, size: 48, color: leaf),
        SizedBox(height: 12),
        Text(
          'Your pantry is empty',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        SizedBox(height: 6),
        Text(
          'Add food to your pantry and it will appear here, '
          'soonest to expire first.',
          textAlign: TextAlign.center,
        ),
      ],
    ),
  );
}
