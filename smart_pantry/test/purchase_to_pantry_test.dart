import 'package:flutter_test/flutter_test.dart';
import 'package:smart_pantry/features/pantry/pantry.dart';
import 'package:smart_pantry/models/shopping_item.dart';

void main() {
  final today = DateTime(2026, 12, 11, 15, 30);

  FoodItem batch({
    required String name,
    required DateTime added,
    required DateTime expires,
    String category = 'Dairy',
    String location = 'Refrigerator',
  }) => FoodItem(
    id: name,
    name: name,
    quantity: 1,
    unit: 'Liters',
    category: category,
    location: location,
    expirationDate: expires,
    dateAdded: added,
  );

  test('uses defaults when the food is new to the pantry', () {
    final item = pantryItemForPurchase(
      const ShoppingItem('s1', ' Lemon ', 2, 'pcs'),
      pantry: const [],
      now: today,
    );
    expect(item.id, isEmpty);
    expect(item.name, 'Lemon');
    expect(item.quantity, 2);
    expect(item.unit, 'Pieces');
    expect(item.category, defaultPurchaseCategory);
    expect(item.storageLocation, defaultPurchaseStorageLocation);
    expect(item.expirationDate, DateTime(2026, 12, 18));
    expect(item.dateAdded, today);
    expect(item.toMap(), isNotEmpty);
  });

  test('maps shopping units to pantry form units', () {
    String unit(String value) => pantryItemForPurchase(
      ShoppingItem('s', 'X', 1, value),
      pantry: const [],
      now: today,
    ).unit;
    expect(unit('g'), 'Grams');
    expect(unit('kg'), 'Kilograms');
    expect(unit('ml'), 'Milliliters');
    expect(unit('L'), 'Liters');
    expect(unit('Bottles'), 'Bottles');
    expect(unit('bunch'), 'bunch');
  });

  test('copies details and shelf life from the latest batch', () {
    final item = pantryItemForPurchase(
      const ShoppingItem('s', 'MILK', 1, 'L'),
      pantry: [
        batch(
          name: 'Milk',
          added: DateTime(2026, 11, 1),
          expires: DateTime(2026, 11, 4),
          location: 'Freezer',
        ),
        batch(
          name: '  milk',
          added: DateTime(2026, 12, 1, 22),
          expires: DateTime(2026, 12, 6, 8),
        ),
        batch(
          name: 'Cheese',
          added: DateTime(2026, 12, 10),
          expires: DateTime(2027, 2, 1),
          category: 'Other',
        ),
      ],
      now: today,
    );
    expect(item.category, 'Dairy');
    expect(item.storageLocation, 'Refrigerator');
    expect(item.expirationDate, DateTime(2026, 12, 16));
  });

  test('falls back to seven days without a usable shelf life', () {
    DateTime expiry(FoodItem previous) => pantryItemForPurchase(
      const ShoppingItem('s', 'Milk', 1, 'L'),
      pantry: [previous],
      now: today,
    ).expirationDate;

    final legacy = FoodItem(
      id: 'm',
      name: 'Milk',
      quantity: 1,
      unit: 'L',
      category: 'Dairy',
      location: 'Fridge',
      expirationDate: DateTime(2026, 12, 20),
    );
    expect(expiry(legacy), DateTime(2026, 12, 18));
    expect(
      expiry(
        batch(
          name: 'Milk',
          added: DateTime(2026, 12, 5),
          expires: DateTime(2026, 12, 5, 23),
        ),
      ),
      DateTime(2026, 12, 18),
    );
  });
}
