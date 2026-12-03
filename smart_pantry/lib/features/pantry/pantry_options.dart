import '../../models/shopping_item.dart';

/// Canonical form options for Member 2 pantry item entry.
const pantryCategories = <String>[
  'Fruits',
  'Vegetables',
  'Dairy',
  'Meat',
  'Seafood',
  'Grains',
  'Beverages',
  'Snacks',
  'Other',
];

const pantryUnits = <String>[
  'Pieces',
  'Grams',
  'Kilograms',
  'Milliliters',
  'Liters',
  'Packs',
  'Bottles',
  'Cans',
];

const pantryStorageLocations = <String>[
  'Refrigerator',
  'Freezer',
  'Pantry/Cupboard',
];

/// The pantry form unit for a shopping unit such as `g`, `L` or `pcs`.
/// Units the form does not know are kept as they are.
String pantryUnitFor(String unit) {
  final normalized = normalizeShoppingUnit(unit);
  for (final option in pantryUnits) {
    if (normalizeShoppingUnit(option) == normalized) return option;
  }
  return normalized.isEmpty ? pantryUnits.first : unit.trim();
}

List<String> dropdownValues(List<String> canonical, String? current) {
  if (current == null || current.trim().isEmpty || canonical.contains(current)) {
    return canonical;
  }
  return [...canonical, current];
}
