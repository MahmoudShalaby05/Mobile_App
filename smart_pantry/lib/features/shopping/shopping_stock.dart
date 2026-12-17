import '../../models/food_item.dart';
import '../../models/shopping_item.dart';

/// Represents the availability of optional Pantry stock information.
///
/// Shopping operations must remain independent of this state.
sealed class ShoppingStock {
  const ShoppingStock();

  const factory ShoppingStock.loading() = ShoppingStockLoading;

  const factory ShoppingStock.unavailable() = ShoppingStockUnavailable;

  factory ShoppingStock.known(List<FoodItem> pantry) = ShoppingStockKnown;

  bool get isKnown => this is ShoppingStockKnown;
}

/// Pantry stock information is currently loading.
final class ShoppingStockLoading extends ShoppingStock {
  const ShoppingStockLoading();
}

/// Pantry stock information is currently unavailable.
final class ShoppingStockUnavailable extends ShoppingStock {
  const ShoppingStockUnavailable();
}

/// Successfully loaded Pantry stock information.
final class ShoppingStockKnown extends ShoppingStock {
  ShoppingStockKnown(List<FoodItem> pantry)
    : pantry = List<FoodItem>.unmodifiable(pantry);

  final List<FoodItem> pantry;
}

/// Calculates matching, non-expired Pantry stock.
double calculateShoppingStockQuantity({
  required ShoppingItem item,
  required List<FoodItem> pantry,
}) {
  return pantry
      .where(
        (food) =>
            food.daysRemaining >= 0 &&
            normalizeName(food.name) == normalizeName(item.name) &&
            normalizeShoppingUnit(food.unit) ==
                normalizeShoppingUnit(item.unit),
      )
      .fold(0.0, (total, food) => total + food.quantity);
}

/// Displays the requested quantity and optional stock information.
///
/// Unknown or zero stock does not clutter the Shopping item.
String shoppingItemDetails({
  required ShoppingItem item,
  required ShoppingStock stock,
}) {
  final requested = '${quantityLabel(item.quantity)} ${item.unit}';

  if (stock is! ShoppingStockKnown) {
    return requested;
  }

  final available = calculateShoppingStockQuantity(
    item: item,
    pantry: stock.pantry,
  );

  if (available <= 0) {
    return requested;
  }

  return '$requested · '
      '${quantityLabel(available)} ${item.unit} in pantry';
}
