import '../../models/food_item.dart';

enum PantrySort {
  name,
  expirationDate,
}

/// Applies search, category, storage location, and sort together.
List<FoodItem> applyPantryView({
  required List<FoodItem> items,
  String query = '',
  String? category,
  String? storageLocation,
  PantrySort sort = PantrySort.expirationDate,
}) {
  final needle = normalizeName(query);
  final result = items.where((item) {
    final matchesQuery =
        needle.isEmpty || normalizeName(item.name).contains(needle);
    final matchesCategory =
        category == null || category.isEmpty || item.category == category;
    final matchesLocation =
        storageLocation == null ||
        storageLocation.isEmpty ||
        item.storageLocation == storageLocation;
    return matchesQuery && matchesCategory && matchesLocation;
  }).toList();

  result.sort(switch (sort) {
    PantrySort.name => (a, b) =>
        a.name.toLowerCase().compareTo(b.name.toLowerCase()),
    PantrySort.expirationDate => (a, b) =>
        a.expirationDate.compareTo(b.expirationDate),
  });
  return result;
}
