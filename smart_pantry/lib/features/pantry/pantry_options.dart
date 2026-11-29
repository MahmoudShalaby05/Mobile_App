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

List<String> dropdownValues(List<String> canonical, String? current) {
  if (current == null || current.trim().isEmpty || canonical.contains(current)) {
    return canonical;
  }
  return [...canonical, current];
}
