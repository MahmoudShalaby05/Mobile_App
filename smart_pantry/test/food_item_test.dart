import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_pantry/models/food_item.dart';

void main() {
  final expiration = DateTime(2026, 12, 1, 8);
  final added = DateTime(2026, 11, 29, 9);

  FoodItem item() => FoodItem(
    id: 'abc',
    name: ' Milk ',
    quantity: 2,
    unit: 'Liters',
    category: 'Dairy',
    location: 'Refrigerator',
    expirationDate: expiration,
    dateAdded: added,
    notes: '  skim  ',
  );

  test('serializes to Firestore Timestamps and trims text', () {
    final map = item().toMap();
    expect(map['name'], 'Milk');
    expect(map['quantity'], 2);
    expect(map['unit'], 'Liters');
    expect(map['category'], 'Dairy');
    expect(map['location'], 'Refrigerator');
    expect(map['notes'], 'skim');
    expect(map['expirationDate'], isA<Timestamp>());
    expect(map['dateAdded'], isA<Timestamp>());
    expect((map['expirationDate'] as Timestamp).toDate(), expiration);
  });

  test('reads location from storageLocation when location is absent', () {
    final parsed = FoodItem.fromMap({
      'name': 'Tomato',
      'quantity': 4,
      'unit': 'Pieces',
      'category': 'Fruits',
      'storageLocation': 'Refrigerator',
      'expirationDate': Timestamp.fromDate(expiration),
    }, id: 'tomato');

    expect(parsed.location, 'Refrigerator');
    expect(parsed.storageLocation, 'Refrigerator');
    expect(parsed.dateAdded, isNull);
    expect(parsed.notes, isNull);
  });

  test('round-trips Timestamp documents', () {
    final parsed = FoodItem.fromMap(item().toMap(), id: 'abc');
    expect(parsed.id, 'abc');
    expect(parsed.name, 'Milk');
    expect(parsed.quantity, 2);
    expect(parsed.expirationDate, expiration);
    expect(parsed.dateAdded, added);
    expect(parsed.notes, 'skim');
  });

  test('rejects invalid quantities and missing names', () {
    expect(
      () => FoodItem.fromMap({
        'name': ' ',
        'quantity': 1,
        'unit': 'Pieces',
        'category': 'Other',
        'location': 'Freezer',
        'expirationDate': expiration,
      }, id: 'x'),
      throwsFormatException,
    );
    expect(
      () => FoodItem.fromMap({
        'name': 'Ice',
        'quantity': 0,
        'unit': 'Pieces',
        'category': 'Other',
        'location': 'Freezer',
        'expirationDate': expiration,
      }, id: 'x'),
      throwsFormatException,
    );
  });

  test('keeps the existing location field used by other members', () {
    final stock = FoodItem(
      id: 'egg',
      name: 'Egg',
      quantity: 6,
      unit: 'pieces',
      category: 'Protein',
      location: 'Fridge',
      expirationDate: DateTime(2026, 12, 10),
    );
    expect(stock.storageLocation, 'Fridge');
    expect(stock.dateAdded, isNull);
  });
}
