import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/food_item.dart';
import '../../theme/pantry_theme.dart';
import '../../widgets/pantry_widgets.dart';
import 'services/expiration_service.dart';
import 'widgets/expiration_item_card.dart';
import 'widgets/reminder_status_banner.dart';

/// Use First list for an already-loaded pantry.
///
/// Shows every item in [items], soonest to expire first, with its expiration
/// status. Works with the guest demo pantry and with the signed-in pantry.
/// Inside a [ProviderScope] it also keeps expiration reminders in sync and
/// asks for the notification permission when it is missing. For a version
/// that loads the pantry itself, with loading and error states, use
/// `UseFirstScreen`.
class UseFirstPage extends StatelessWidget {
  const UseFirstPage({required this.items, super.key});

  final List<FoodItem> items;

  @override
  Widget build(BuildContext context) {
    final entries = useFirstEntries(items, DateTime.now());
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const PageHeading(
          'Use first',
          'Everything in your pantry, soonest to expire first.',
        ),
        if (_hasProviderScope(context)) const ReminderStatusBanner(),
        if (entries.isEmpty)
          const UseFirstEmptyState()
        else ...[
          ExpirationSummary(countByStatus(entries)),
          const SizedBox(height: 16),
          for (final entry in entries) ExpirationItemCard(entry),
        ],
      ],
    );
  }

  /// Guest mode on web and desktop runs without Riverpod, and reminders do
  /// not apply there.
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
