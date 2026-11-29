import 'package:flutter_test/flutter_test.dart';
import 'package:smart_pantry/features/pantry/food_item_validators.dart';

void main() {
  test('requires a food name', () {
    expect(validateFoodName(''), 'Enter a food name');
    expect(validateFoodName('  '), 'Enter a food name');
    expect(validateFoodName('Milk'), isNull);
  });

  test('requires a numeric quantity greater than zero', () {
    expect(validateQuantity('abc'), 'Enter a quantity greater than zero');
    expect(validateQuantity('0'), 'Enter a quantity greater than zero');
    expect(validateQuantity('-2'), 'Enter a quantity greater than zero');
    expect(validateQuantity('1.5'), isNull);
  });

  test('requires dropdown selections and an expiration date', () {
    expect(validateRequiredSelection(null, 'unit'), 'Select a unit');
    expect(validateRequiredSelection('Liters', 'unit'), isNull);
    expect(validateExpirationDate(null), 'Choose an expiration date');
    expect(validateExpirationDate(DateTime(2026, 12, 1)), isNull);
  });
}
