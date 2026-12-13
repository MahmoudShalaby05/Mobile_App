import '../../models/shopping_item.dart';

class Ingredient {
  const Ingredient(this.name, this.quantity, this.unit);

  final String name;
  final double quantity;
  final String unit;
}

enum RecipeCategory {
  breakfast('Breakfast'),
  mains('Mains'),
  soups('Soups'),
  sides('Sides');

  const RecipeCategory(this.label);
  final String label;
}

class Recipe {
  const Recipe(
    this.title,
    this.minutes,
    this.ingredients,
    this.instructions, {
    this.id = '',
    this.servings = 2,
    this.category = RecipeCategory.mains,
    this.imageAsset,
  });

  /// Stable ID for catalog recipes referenced by the meal planner.
  final String id;
  final String title;
  final int minutes;
  final int servings;
  final RecipeCategory category;
  final List<Ingredient> ingredients;
  final List<String> instructions;
  final String? imageAsset;
}

String recipeQuantityLabel(double quantity) {
  final fixed = quantity.toStringAsFixed(3);
  if (quantity > 0 && fixed == '0.000') return quantity.toStringAsPrecision(2);
  return fixed.replaceFirst(RegExp(r'\.?0+$'), '');
}

String recipeAmountLabel(double quantity, String unit) {
  final displayUnit = quantity == 1 && normalizeShoppingUnit(unit) == 'pieces'
      ? 'piece'
      : unit;
  return '${recipeQuantityLabel(quantity)} $displayUnit';
}
