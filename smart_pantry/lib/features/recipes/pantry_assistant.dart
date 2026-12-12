import '../../models/food_item.dart';
import 'recipe.dart';
import 'recipe_matcher.dart';

class PantryAssistantReply {
  const PantryAssistantReply(this.text, {this.recipe});

  final String text;
  final Recipe? recipe;
}

final _recipeQuestion = RegExp(
  r'\b(cook|make|prepare|recipes?|meals?|dishes|suggest\w*|recommend\w*|breakfast|lunch|dinner)\b',
);
final _expiryQuestion = RegExp(
  r'\b(expir\w*|use first|going bad|go bad|use up)\b',
);
final _missingQuestion = RegExp(
  r'\b(missing|needed|short on|what (?:else |ingredients )?(?:do|would) i need|what should i buy)\b',
);
final _stockQuestion = RegExp(r'\b(have|stock|left|inventory|pantry)\b');

/// Answers supported pantry questions from the supplied inventory and catalog.
PantryAssistantReply answerPantryQuestion(
  String question, {
  required List<FoodItem> pantry,
  required List<Recipe> catalog,
  Recipe? previousRecipe,
  DateTime? today,
}) {
  final prompt = _words(question);
  final date = today ?? DateTime.now();
  final requestedRecipe = catalog
      .where((recipe) => _contains(prompt, _words(recipe.title)))
      .firstOrNull;

  if (requestedRecipe != null || _missingQuestion.hasMatch(prompt)) {
    final recipe = requestedRecipe ?? previousRecipe;
    if (recipe == null) {
      return const PantryAssistantReply(
        'Which recipe are you asking about? Type its name or ask me for a meal suggestion first.',
      );
    }
    return _describeRecipe(matchRecipes([recipe], pantry, today: date).single);
  }

  if (_recipeQuestion.hasMatch(prompt)) {
    return _suggestRecipe(prompt, pantry, catalog, date);
  }

  final datedStock =
      [
        for (final item in pantry)
          if (item.quantity.isFinite && item.quantity > 0)
            (item: item, days: pantryExpiryDays(item.expirationDate, date)),
      ]..sort((a, b) {
        final expiry = a.days.compareTo(b.days);
        return expiry == 0 ? a.item.name.compareTo(b.item.name) : expiry;
      });

  if (_expiryQuestion.hasMatch(prompt) || _stockQuestion.hasMatch(prompt)) {
    final expiryQuestion = _expiryQuestion.hasMatch(prompt);
    final names = _mentionedIngredients(prompt, [
      for (final entry in datedStock) entry.item.name,
      ...catalog.expand(
        (recipe) => recipe.ingredients.map((ingredient) => ingredient.name),
      ),
    ]);
    final stock = datedStock.where(
      (entry) =>
          names.isEmpty || names.contains(recipeIngredientKey(entry.item.name)),
    );
    final expired =
        _contains(prompt, 'expired') && !_contains(prompt, 'not expired');
    final tomorrow = _contains(prompt, 'tomorrow');
    final todayOnly = expiryQuestion && _contains(prompt, 'today');
    final thisWeek = _contains(prompt, 'this week');
    final weekEnd = DateTime.sunday - date.weekday;
    final soon = _contains(prompt, 'soon');

    final results = stock.where((entry) {
      if (expired) return entry.days < 0;
      if (entry.days < 0) return false;
      if (todayOnly) return entry.days == 0;
      if (tomorrow) return entry.days == 1;
      if (thisWeek) return entry.days <= weekEnd;
      return !soon || entry.days <= 3;
    }).toList();
    if (results.isEmpty) {
      return PantryAssistantReply(switch (true) {
        _ when expired =>
          'There are no matching expired items recorded in your pantry.',
        _ when todayOnly =>
          'There are no matching items recorded as expiring today.',
        _ when tomorrow =>
          'There are no matching items recorded as expiring tomorrow.',
        _ when thisWeek || soon =>
          'There are no matching items expiring in that window.',
        _ => 'I found no matching unexpired stock in your pantry.',
      });
    }
    final quantityQuestion = RegExp(r'\b(how much|how many|do i have)\b')
        .hasMatch(prompt);
    if (quantityQuestion && names.isEmpty && !expiryQuestion) {
      return const PantryAssistantReply(
        'Which pantry ingredient should I look for?',
      );
    }
    final heading = expired
        ? 'Already expired in your pantry'
        : expiryQuestion
        ? 'Earliest dates in your pantry'
        : 'Available in your pantry';
    return PantryAssistantReply(
      [
        heading,
        for (final entry in results.take(4))
          '• ${entry.item.name} · ${_amount(entry.item.quantity, entry.item.unit)} · ${_expiryLabel(entry.days)}',
        if (results.length > 4)
          'And ${results.length - 4} more matching batches.',
      ].join('\n'),
    );
  }

  return const PantryAssistantReply(
    'Ask me what to cook, what expires first, or what you still need for a recipe. Try “What can I make with spinach?”',
  );
}

PantryAssistantReply _suggestRecipe(
  String prompt,
  List<FoodItem> pantry,
  List<Recipe> catalog,
  DateTime today,
) {
  final words = prompt.split(' ');
  final withoutIndex = words.indexOf('without');
  final includedPrompt = withoutIndex == -1
      ? prompt
      : words.take(withoutIndex).join(' ');
  final excludedPrompt = withoutIndex == -1
      ? ''
      : words.skip(withoutIndex + 1).join(' ');
  final names = catalog.expand(
    (recipe) => recipe.ingredients.map((item) => item.name),
  );
  final include = _mentionedIngredients(includedPrompt, names);
  final exclude = _mentionedIngredients(excludedPrompt, names);
  final withPhrase = RegExp(r'\bwith (.+)$')
      .firstMatch(includedPrompt)
      ?.group(1);
  if (withPhrase != null &&
      include.isEmpty &&
      !RegExp(
        r'\b(pantry|fridge|ingredients|what i have|expir\w*|leftovers?)\b',
      ).hasMatch(withPhrase)) {
    return const PantryAssistantReply(
      'I couldn’t find a recipe with that ingredient in the catalog. Try a pantry ingredient like eggs, tomatoes, or spinach.',
    );
  }

  final limit =
      int.tryParse(
        RegExp(r'\b(\d+)\s*(?:min\w*)\b').firstMatch(prompt)?.group(1) ?? '',
      ) ??
      (_contains(prompt, 'quick') ? 20 : null);
  final category = RecipeCategory.values
      .where((category) => _contains(prompt, _words(category.label)))
      .firstOrNull;
  final candidates = matchRecipes(
    catalog.where((recipe) {
      final ingredients = recipe.ingredients
          .map((item) => recipeIngredientKey(item.name))
          .toSet();
      return ingredients.containsAll(include) &&
          !ingredients.any(exclude.contains) &&
          (limit == null || recipe.minutes <= limit) &&
          (category == null || recipe.category == category);
    }).toList(),
    pantry,
    today: today,
  );
  final useExpiring = _expiryQuestion.hasMatch(prompt);
  final useExpiringCandidates = candidates.where(
    (match) => match.expiringIngredients > 0,
  );
  final preferred = useExpiring
      ? useExpiringCandidates.firstOrNull
      : candidates.firstOrNull;
  if (preferred == null) {
    return PantryAssistantReply(
      useExpiring && candidates.isNotEmpty
          ? 'I found no matching recipes that use pantry items expiring in the next three days.'
          : 'I couldn’t find a recipe that matches those preferences. Try a different ingredient or more cooking time.',
    );
  }
  return _describeRecipe(preferred);
}

PantryAssistantReply _describeRecipe(RecipeMatch match) {
  final recipe = match.recipe;
  final heading = match.ready
      ? 'Try ${recipe.title}. You have all the listed ingredients.'
      : 'You could make ${recipe.title} after getting these ingredients:';
  return PantryAssistantReply(
    [
      heading,
      for (final ingredient in match.shortfalls)
        '• ${ingredient.name} · ${_amount(ingredient.quantity, ingredient.unit)}',
      '${recipe.minutes} min · ${recipe.servings} ${recipe.servings == 1 ? 'serving' : 'servings'}.',
      if (match.expiringIngredients > 0)
        'Uses ${match.expiringIngredients} ${match.expiringIngredients == 1 ? 'ingredient' : 'ingredients'} expiring soon.',
    ].join('\n'),
    recipe: recipe,
  );
}

Set<String> _mentionedIngredients(String prompt, Iterable<String> names) {
  final keys = names.map(recipeIngredientKey).toSet();
  final words = prompt.split(' ');
  final found = <String>{};
  for (var start = 0; start < words.length; start++) {
    final longest = (start + 4).clamp(0, words.length);
    for (var end = longest; end > start; end--) {
      final key = recipeIngredientKey(words.sublist(start, end).join(' '));
      if (!keys.contains(key)) continue;
      found.add(key);
      start = end - 1;
      break;
    }
  }
  return found;
}

String _words(String value) => normalizeName(
  value
      .toLowerCase()
      .replaceAll('&', ' and ')
      .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' '),
);

bool _contains(String prompt, String phrase) =>
    ' $prompt '.contains(' $phrase ');

String _amount(double quantity, String unit) {
  final label = quantity == 1 && unit.toLowerCase() == 'pieces'
      ? 'piece'
      : unit;
  return '${recipeQuantityLabel(quantity)} $label';
}

String _expiryLabel(int days) => switch (days) {
  < 0 => 'expired',
  0 => 'expires today',
  1 => 'expires tomorrow',
  _ => 'expires in $days days',
};
