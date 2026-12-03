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

  int byName(FoodItem a, FoodItem b) =>
      a.name.toLowerCase().compareTo(b.name.toLowerCase());
  int byExpiration(FoodItem a, FoodItem b) =>
      a.expirationDate.compareTo(b.expirationDate);

  // Ties fall back to the other key, then the ID, so live updates never
  // reshuffle items that compare equal.
  result.sort((a, b) {
    final primary = sort == PantrySort.name ? byName(a, b) : byExpiration(a, b);
    if (primary != 0) return primary;
    final secondary = sort == PantrySort.name
        ? byExpiration(a, b)
        : byName(a, b);
    return secondary != 0 ? secondary : a.id.compareTo(b.id);
  });
  return result;
}
