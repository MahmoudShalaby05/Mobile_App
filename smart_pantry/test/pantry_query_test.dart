import 'package:flutter_test/flutter_test.dart';
import 'package:smart_pantry/features/pantry/pantry_query.dart';

import 'support/pantry_test_harness.dart';

void main() {
  final milk = testFoodItem(name: 'Milk', category: 'Dairy', days: 5);
  final tomato = testFoodItem(
    name: 'Tomato',
    category: 'Fruits',
    location: 'Freezer',
    days: 1,
  );
  final rice = testFoodItem(
    name: 'Rice',
    category: 'Grains',
    location: 'Pantry/Cupboard',
    days: 20,
  );
  final items = [milk, tomato, rice];

  test('searches by name without regard to capitalization', () {
    final result = applyPantryView(items: items, query: '  MiLk ');
    expect(result.map((item) => item.name), ['Milk']);
  });

  test('filters by category', () {
    final result = applyPantryView(items: items, category: 'Fruits');
    expect(result.map((item) => item.name), ['Tomato']);
  });

  test('filters by storage location', () {
    final result = applyPantryView(
      items: items,
      storageLocation: 'Pantry/Cupboard',
    );
    expect(result.map((item) => item.name), ['Rice']);
  });

  test('sorts by name and expiration together with filters', () {
    final byName = applyPantryView(items: items, sort: PantrySort.name);
    expect(byName.map((item) => item.name), ['Milk', 'Rice', 'Tomato']);

    final soon = applyPantryView(
      items: items,
      sort: PantrySort.expirationDate,
    );
    expect(soon.map((item) => item.name), ['Tomato', 'Milk', 'Rice']);

    final combined = applyPantryView(
      items: items,
      query: 'i',
      category: 'Dairy',
      sort: PantrySort.name,
    );
    expect(combined.map((item) => item.name), ['Milk']);
  });
}
