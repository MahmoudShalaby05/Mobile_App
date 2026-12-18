import '../../models/food_item.dart';
import '../../models/shopping_item.dart';
import 'pantry_options.dart';

/// Shelf life used when the pantry has no earlier batch of the same food.
const defaultPurchaseShelfLife = Duration(days: 7);

/// Category and storage used when the pantry has no earlier batch.
const defaultPurchaseCategory = 'Other';
const defaultPurchaseStorageLocation = 'Refrigerator';

/// Builds the pantry item for a shopping item that was just bought.
///
/// A shopping item has no category, storage place or expiration date. When
/// [pantry] already holds the same food (same name, ignoring case and spacing),
/// the most recently added batch supplies the category, storage place and
/// shelf life. Otherwise the defaults above are used. The user can edit the
/// result later. The returned item has an empty ID, so saving creates a new
/// document instead of merging into an existing batch.
FoodItem pantryItemForPurchase(
  ShoppingItem purchase, {
  required List<FoodItem> pantry,
  DateTime? now,
}) {
  final today = now ?? DateTime.now();
  final previous = latestBatchOf(purchase.name, pantry);

  var shelfLifeDays = defaultPurchaseShelfLife.inDays;
  final added = previous?.dateAdded;
  if (previous != null && added != null) {
    final days = _dateOnly(previous.expirationDate)
        .difference(_dateOnly(added))
        .inDays;
    if (days > 0) shelfLifeDays = days;
  }

  return FoodItem(
    id: '',
    name: purchase.name.trim(),
    quantity: purchase.quantity,
    unit: pantryUnitFor(purchase.unit),
    category: previous?.category ?? defaultPurchaseCategory,
    location: previous?.storageLocation ?? defaultPurchaseStorageLocation,
    expirationDate: DateTime(
      today.year,
      today.month,
      today.day + shelfLifeDays,
    ),
    dateAdded: today,
  );
}

/// The most recently added batch of the food called [foodName], or null.
FoodItem? latestBatchOf(String foodName, List<FoodItem> pantry) {
  final name = normalizeName(foodName);
  FoodItem? latest;
  for (final item in pantry) {
    if (normalizeName(item.name) != name) continue;
    if (latest == null ||
        (item.dateAdded ?? DateTime(0)).isAfter(
          latest.dateAdded ?? DateTime(0),
        )) {
      latest = item;
    }
  }
  return latest;
}

DateTime _dateOnly(DateTime date) =>
    DateTime.utc(date.year, date.month, date.day);
