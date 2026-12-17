import 'package:flutter_test/flutter_test.dart';
import 'package:smart_pantry/features/expiration/expiration.dart';
import 'package:smart_pantry/models/food_item.dart';

FoodItem item(String id, DateTime expires, {String? name}) => FoodItem(
  id: id,
  name: name ?? id,
  quantity: 1,
  unit: 'pieces',
  category: 'Produce',
  location: 'Fridge',
  expirationDate: expires,
);

void main() {
  final today = DateTime(2026, 12, 11, 10, 30);
  DateTime inDays(int days) => DateTime(2026, 12, 11 + days);

  group('expiration status', () {
    final cases = {
      5: (ExpirationStatus.fresh, 'Expires in 5 days'),
      4: (ExpirationStatus.fresh, 'Expires in 4 days'),
      3: (ExpirationStatus.expiringSoon, 'Expires in 3 days'),
      1: (ExpirationStatus.expiringSoon, 'Expires tomorrow'),
      0: (ExpirationStatus.expiresToday, 'Expires today'),
      -1: (ExpirationStatus.expired, 'Expired yesterday'),
      -4: (ExpirationStatus.expired, 'Expired 4 days ago'),
    };
    for (final MapEntry(key: days, value: (status, label)) in cases.entries) {
      test('$days days remaining is ${status.label}', () {
        final entry = ExpirationEntry.of(item('a', inDays(days)), today);
        expect(entry.daysRemaining, days);
        expect(entry.status, status);
        expect(daysRemainingLabel(entry.daysRemaining), label);
      });
    }
  });

  test('compares calendar dates, not the time of day', () {
    final expiresLateToday = DateTime(2026, 12, 11, 23, 59);
    final expiresEarlyTomorrow = DateTime(2026, 12, 12, 0, 1);
    for (final now in [
      DateTime(2026, 12, 11, 0, 0),
      DateTime(2026, 12, 11, 23, 59, 59),
    ]) {
      expect(calendarDaysUntil(expiresLateToday, now), 0);
      expect(calendarDaysUntil(expiresEarlyTomorrow, now), 1);
    }
    // One minute before midnight versus one minute after: a full day apart.
    expect(
      calendarDaysUntil(DateTime(2026, 12, 12), DateTime(2026, 12, 11, 23, 59)),
      1,
    );
    expect(
      calendarDaysUntil(DateTime(2026, 12, 12), DateTime(2026, 12, 12, 0, 1)),
      0,
    );
  });

  test('handles month, year and leap-day boundaries', () {
    expect(calendarDaysUntil(DateTime(2027, 1, 1), DateTime(2026, 12, 31)), 1);
    expect(calendarDaysUntil(DateTime(2028, 3, 1), DateTime(2028, 2, 28)), 2);
    expect(calendarDaysUntil(DateTime(2026, 3, 1), DateTime(2026, 2, 28)), 1);
  });

  test('matches FoodItem.daysRemaining for today', () {
    final now = DateTime.now();
    for (final days in [-2, 0, 1, 3, 10]) {
      final food = item('a', DateTime(now.year, now.month, now.day + days));
      expect(calendarDaysUntil(food.expirationDate, now), food.daysRemaining);
    }
  });

  test('statuses follow the agreed thresholds exactly', () {
    expect(expirationStatusFor(4), ExpirationStatus.fresh);
    expect(expirationStatusFor(ExpirationRules.soonDays), ExpirationStatus.expiringSoon);
    expect(expirationStatusFor(1), ExpirationStatus.expiringSoon);
    expect(expirationStatusFor(0), ExpirationStatus.expiresToday);
    expect(expirationStatusFor(-1), ExpirationStatus.expired);
  });

  test('matches the shared FoodItem rules used by Home and Pantry', () {
    final now = DateTime.now();
    for (var days = -5; days <= 8; days++) {
      final food = item('x', DateTime(now.year, now.month, now.day + days, 23));
      final entry = ExpirationEntry.of(food, now);
      expect(entry.daysRemaining, food.daysRemaining);
      // Home's "Expiring soon" leaves out expired items; Use First adds them.
      expect(
        food.isExpiringSoon,
        entry.needsAttention && entry.status != ExpirationStatus.expired,
      );
      expect(entry.needsAttention, days <= 3);
    }
  });

  group('Use First ordering', () {
    test('sorts by nearest expiration with expired items first', () {
      final entries = useFirstEntries([
        item('fresh', inDays(5)),
        item('today', inDays(0)),
        item('expired', inDays(-1)),
        item('tomorrow', inDays(1)),
        item('three', inDays(3)),
      ], today);
      expect(entries.map((e) => e.item.id), [
        'expired',
        'today',
        'tomorrow',
        'three',
        'fresh',
      ]);
    });

    test('orders items with the same date by name, then ID', () {
      final entries = useFirstEntries([
        item('3', inDays(2), name: 'yogurt'),
        item('2', DateTime(2026, 12, 13, 18), name: 'Apples'),
        item('1', inDays(2), name: 'apples'),
        item('4', inDays(2), name: 'Bread'),
      ], today);
      expect(entries.map((e) => e.item.id), ['1', '2', '4', '3']);
      // Same day regardless of the stored time.
      expect(entries.map((e) => e.daysRemaining).toSet(), {2});
    });

    test('an empty pantry gives no entries and zero counts', () {
      final entries = useFirstEntries(const [], today);
      expect(entries, isEmpty);
      expect(countByStatus(entries).values, everyElement(0));
    });

    test('counts entries by status', () {
      final counts = countByStatus(
        useFirstEntries([
          item('a', inDays(-1)),
          item('b', inDays(0)),
          item('c', inDays(1)),
          item('d', inDays(2)),
          item('e', inDays(9)),
        ], today),
      );
      expect(counts, {
        ExpirationStatus.fresh: 1,
        ExpirationStatus.expiringSoon: 2,
        ExpirationStatus.expiresToday: 1,
        ExpirationStatus.expired: 1,
      });
    });
  });
}
