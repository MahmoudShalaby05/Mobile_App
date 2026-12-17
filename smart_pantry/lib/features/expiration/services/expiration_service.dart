import '../../../models/food_item.dart';

/// Expiration state of a pantry item, based on whole calendar days.
enum ExpirationStatus {
  /// More than [ExpirationRules.soonDays] days remaining.
  fresh('Fresh'),

  /// 1 to [ExpirationRules.soonDays] days remaining.
  expiringSoon('Expiring soon'),

  /// The expiration date is today.
  expiresToday('Expires today'),

  /// The expiration date has passed.
  expired('Expired');

  const ExpirationStatus(this.label);

  /// User-facing name of the status.
  final String label;
}

/// Thresholds shared by the expiration status and the Use First screen.
abstract final class ExpirationRules {
  /// Items with this many days or fewer remaining are "expiring soon".
  static const soonDays = 3;
}

/// Whole calendar days from [today] to [expirationDate].
///
/// Only the year, month and day of each value are compared, so the time of
/// day never changes the result: an item expiring today is 0 at 00:01 and at
/// 23:59. Dates are compared in UTC so daylight-saving changes cannot turn a
/// day into 23 or 25 hours. This matches [FoodItem.daysRemaining], with an
/// injectable [today] for testing.
int calendarDaysUntil(DateTime expirationDate, DateTime today) {
  final end = DateTime.utc(
    expirationDate.year,
    expirationDate.month,
    expirationDate.day,
  );
  final start = DateTime.utc(today.year, today.month, today.day);
  return end.difference(start).inDays;
}

/// Status for an item with [daysRemaining] calendar days left.
ExpirationStatus expirationStatusFor(int daysRemaining) => switch (daysRemaining) {
  < 0 => ExpirationStatus.expired,
  0 => ExpirationStatus.expiresToday,
  <= ExpirationRules.soonDays => ExpirationStatus.expiringSoon,
  _ => ExpirationStatus.fresh,
};

/// Short description of [daysRemaining], such as "Expires tomorrow".
String daysRemainingLabel(int daysRemaining) => switch (daysRemaining) {
  < -1 => 'Expired ${-daysRemaining} days ago',
  -1 => 'Expired yesterday',
  0 => 'Expires today',
  1 => 'Expires tomorrow',
  _ => 'Expires in $daysRemaining days',
};

/// A pantry item with its expiration information for one calendar day.
class ExpirationEntry {
  const ExpirationEntry({
    required this.item,
    required this.daysRemaining,
    required this.status,
  });

  /// Builds the entry for [item] as of [today].
  factory ExpirationEntry.of(FoodItem item, DateTime today) {
    final days = calendarDaysUntil(item.expirationDate, today);
    return ExpirationEntry(
      item: item,
      daysRemaining: days,
      status: expirationStatusFor(days),
    );
  }

  final FoodItem item;

  /// Calendar days until expiration. Negative once the item has expired.
  final int daysRemaining;
  final ExpirationStatus status;

  /// Whether the item should be used first: expired, expiring today, or
  /// expiring within [ExpirationRules.soonDays] days.
  bool get needsAttention => status != ExpirationStatus.fresh;
}

/// Pantry items ordered for the Use First screen.
///
/// Every item in [items] is included: the pantry only holds active items,
/// because consumed and deleted items are removed from it. Items are sorted by
/// expiration day, earliest first, so expired items lead. Items expiring on the
/// same day are ordered by name, then by ID, so the order never jumps between
/// rebuilds.
List<ExpirationEntry> useFirstEntries(
  Iterable<FoodItem> items,
  DateTime today,
) {
  final entries = [for (final item in items) ExpirationEntry.of(item, today)];
  entries.sort((a, b) {
    final byDay = a.daysRemaining.compareTo(b.daysRemaining);
    if (byDay != 0) return byDay;
    final byName = normalizeName(a.item.name).compareTo(
      normalizeName(b.item.name),
    );
    if (byName != 0) return byName;
    return a.item.id.compareTo(b.item.id);
  });
  return entries;
}

/// Number of entries in each status, for summaries.
Map<ExpirationStatus, int> countByStatus(Iterable<ExpirationEntry> entries) {
  final counts = {for (final status in ExpirationStatus.values) status: 0};
  for (final entry in entries) {
    counts[entry.status] = counts[entry.status]! + 1;
  }
  return counts;
}
