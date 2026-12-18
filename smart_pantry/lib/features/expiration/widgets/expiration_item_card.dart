import 'package:flutter/material.dart';

import '../../../models/food_item.dart';
import '../../../theme/pantry_theme.dart';
import '../services/expiration_service.dart';

/// Colors and icon for each [ExpirationStatus].
({Color background, Color foreground, IconData icon}) expirationStatusStyle(
  ExpirationStatus status,
) => switch (status) {
  ExpirationStatus.fresh => (
    background: lime,
    foreground: pine,
    icon: Icons.check_circle_outline,
  ),
  ExpirationStatus.expiringSoon => (
    background: const Color(0xfffbefc9),
    foreground: const Color(0xff6b4e00),
    icon: Icons.schedule,
  ),
  ExpirationStatus.expiresToday => (
    background: peach,
    foreground: clay,
    icon: Icons.notifications_active_outlined,
  ),
  ExpirationStatus.expired => (
    background: clay,
    foreground: Colors.white,
    icon: Icons.error_outline,
  ),
};

/// Pill showing an expiration status with an icon, so the state does not rely
/// on color alone.
class ExpirationStatusBadge extends StatelessWidget {
  const ExpirationStatusBadge(this.status, {super.key});

  final ExpirationStatus status;

  @override
  Widget build(BuildContext context) {
    final style = expirationStatusStyle(status);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: style.background,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(style.icon, size: 16, color: style.foreground),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                status.label,
                style: TextStyle(
                  color: style.foreground,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One pantry item on the Use First screen.
class ExpirationItemCard extends StatelessWidget {
  const ExpirationItemCard(this.entry, {super.key});

  final ExpirationEntry entry;

  @override
  Widget build(BuildContext context) {
    final item = entry.item;
    final style = expirationStatusStyle(entry.status);
    final textTheme = Theme.of(context).textTheme;
    final urgent = entry.status != ExpirationStatus.fresh;
    return Card(
      key: ValueKey('expiration-item-${item.id}'),
      color: Colors.white,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: urgent ? style.background : line),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
            // Keep enough width for the details alongside the status.
            final inlineStatus = constraints.maxWidth >= 280 * textScale;
            final badge = ExpirationStatusBadge(entry.status);
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CircleAvatar(
                  backgroundColor: style.background,
                  foregroundColor: style.foreground,
                  child: Icon(style.icon),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.name,
                        style: textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${quantityLabel(item.quantity)} ${item.unit} · '
                        '${item.category}',
                        style: textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${formatFoodDate(item.expirationDate)} · '
                        '${daysRemainingLabel(entry.daysRemaining)}',
                        style: textTheme.bodyMedium?.copyWith(
                          color: entry.status == ExpirationStatus.expired
                              ? clay
                              : leaf,
                          fontWeight: urgent ? FontWeight.w700 : null,
                        ),
                      ),
                      if (!inlineStatus) ...[const SizedBox(height: 8), badge],
                    ],
                  ),
                ),
                if (inlineStatus) ...[const SizedBox(width: 8), badge],
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Count of items per status, shown above the Use First list.
class ExpirationSummary extends StatelessWidget {
  const ExpirationSummary(this.counts, {super.key});

  final Map<ExpirationStatus, int> counts;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final status in [
        ExpirationStatus.expired,
        ExpirationStatus.expiresToday,
        ExpirationStatus.expiringSoon,
        ExpirationStatus.fresh,
      ])
        Chip(
          key: ValueKey('expiration-count-${status.name}'),
          avatar: Icon(
            expirationStatusStyle(status).icon,
            size: 18,
            color: pine,
          ),
          label: Text('${status.label}: ${counts[status] ?? 0}'),
          backgroundColor: Colors.white,
          side: const BorderSide(color: line),
        ),
    ],
  );
}
