import 'dart:math' as math;

import '../../models/food_item.dart';
import '../../models/shopping_item.dart';
import 'recipe.dart';

class RecipeMatch {
  const RecipeMatch(
    this.recipe,
    this.shortfalls,
    this.expiringIngredients, {
    this.earliestExpiryDays,
  });

  final Recipe recipe;
  final List<Ingredient> shortfalls;
  final int expiringIngredients;
  final int? earliestExpiryDays;

  int get available => recipe.ingredients.length - shortfalls.length;
  bool get ready => shortfalls.isEmpty;
}

/// Match explicit food aliases without merging different ingredients or forms.
String recipeIngredientKey(String name) {
  final normalized = normalizeName(name);
  return switch (normalized) {
    'eggs' => 'egg',
    'tomatoes' => 'tomato',
    'potatoes' => 'potato',
    'sweet potatoes' => 'sweet potato',
    'onions' => 'onion',
    'carrots' => 'carrot',
    'lemons' => 'lemon',
    'bananas' => 'banana',
    'apples' => 'apple',
    'cucumbers' => 'cucumber',
    'bell peppers' => 'bell pepper',
    'mushrooms' => 'mushroom',
    'chickpea' || 'garbanzo beans' => 'chickpeas',
    'zucchinis' || 'courgette' || 'courgettes' => 'zucchini',
    'yoghurt' => 'yogurt',
    _ => normalized,
  };
}

List<RecipeMatch> matchRecipes(
  List<Recipe> recipes,
  List<FoodItem> pantry, {
  DateTime? today,
  int expiryWindowDays = 3,
}) {
  final now = today ?? DateTime.now();
  final batches = <String, List<(FoodItem, int)>>{};
  for (final item in pantry) {
    final days = pantryExpiryDays(item.expirationDate, now);
    if (days < 0 || !item.quantity.isFinite || item.quantity <= 0) continue;
    (batches[recipeIngredientKey(item.name)] ??= []).add((item, days));
  }
  for (final inStock in batches.values) {
    inStock.sort((a, b) => a.$2.compareTo(b.$2));
  }

  final matches =
      [
        for (final recipe in recipes)
          _matchRecipe(recipe, batches, expiryWindowDays),
      ]..sort((a, b) {
        final ready = (b.ready ? 1 : 0).compareTo(a.ready ? 1 : 0);
        if (ready != 0) return ready;
        final expiring = b.expiringIngredients.compareTo(a.expiringIngredients);
        if (expiring != 0) return expiring;
        final urgency = (a.earliestExpiryDays ?? expiryWindowDays + 1)
            .compareTo(b.earliestExpiryDays ?? expiryWindowDays + 1);
        if (urgency != 0) return urgency;
        final coverage = (b.available * a.recipe.ingredients.length).compareTo(
          a.available * b.recipe.ingredients.length,
        );
        if (coverage != 0) return coverage;
        return a.recipe.title.compareTo(b.recipe.title);
      });
  return List.unmodifiable(matches);
}

int pantryExpiryDays(DateTime expiry, DateTime today) => DateTime.utc(
  expiry.year,
  expiry.month,
  expiry.day,
).difference(DateTime.utc(today.year, today.month, today.day)).inDays;

RecipeMatch _matchRecipe(
  Recipe recipe,
  Map<String, List<(FoodItem, int)>> batches,
  int expiryWindowDays,
) {
  final remainingByBatch = <FoodItem, double>{};
  final shortfalls = <Ingredient>[];
  final expiring = <String>{};
  int? earliestExpiry;

  for (final ingredient in recipe.ingredients) {
    final key = recipeIngredientKey(ingredient.name);
    var remaining = ingredient.quantity;
    for (final (item, days) in batches[key] ?? const <(FoodItem, int)>[]) {
      final factor = _conversion(item.unit, ingredient.unit);
      final stock = remainingByBatch[item] ?? item.quantity;
      if (factor == null || stock <= 0) continue;

      final used = math.min(stock, remaining / factor);
      remainingByBatch[item] = stock - used;
      remaining -= used * factor;
      if (used > 0 && days <= expiryWindowDays) {
        expiring.add(key);
        earliestExpiry = math.min(earliestExpiry ?? days, days);
      }
      if (remaining <= _quantityTolerance(ingredient.quantity)) break;
    }
    if (remaining > _quantityTolerance(ingredient.quantity)) {
      shortfalls.add(Ingredient(ingredient.name, remaining, ingredient.unit));
    }
  }
  return RecipeMatch(
    recipe,
    List.unmodifiable(shortfalls),
    expiring.length,
    earliestExpiryDays: earliestExpiry,
  );
}

// Allow for floating-point residue when converting between units.
double _quantityTolerance(double quantity) => quantity.abs() * 1e-12;

double? _conversion(String from, String to) {
  return switch ((normalizeShoppingUnit(from), normalizeShoppingUnit(to))) {
    (final a, final b) when a == b => 1,
    ('kg', 'g') || ('l', 'ml') => 1000,
    ('g', 'kg') || ('ml', 'l') => 0.001,
    _ => null,
  };
}
