import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../models/food_item.dart';
import 'pantry_assistant.dart';
import 'recipe.dart';
import 'recipe_matcher.dart';

typedef PantryChatTurn = ({String question, String answer});

class PantryGeminiClient {
  const PantryGeminiClient(this.endpoint);

  final Uri endpoint;

  /// Debug Android can reach a server on the host over the emulator loopback.
  static PantryGeminiClient? get configured {
    const configuredUrl = String.fromEnvironment('PANTRY_ASSISTANT_URL');
    const localFirebase = bool.fromEnvironment('USE_FIREBASE_EMULATORS');
    final url = configuredUrl.isNotEmpty
        ? configuredUrl
        : kDebugMode &&
              !kIsWeb &&
              defaultTargetPlatform == TargetPlatform.android &&
              localFirebase
        ? 'http://10.0.2.2:8787/assistant'
        : '';
    final endpoint = Uri.tryParse(url);
    if (endpoint == null ||
        !endpoint.hasAuthority ||
        (endpoint.scheme != 'https' &&
            !(kDebugMode && endpoint.scheme == 'http'))) {
      return null;
    }
    return PantryGeminiClient(endpoint);
  }

  Future<PantryAssistantReply> answer(
    String question, {
    required List<FoodItem> pantry,
    required List<Recipe> catalog,
    required Iterable<PantryChatTurn> history,
    Recipe? previousRecipe,
  }) async {
    final today = DateTime.now();
    final batches = [
      for (final item in pantry)
        if (item.quantity.isFinite && item.quantity > 0)
          (item: item, days: pantryExpiryDays(item.expirationDate, today)),
    ]..sort((a, b) => a.days.compareTo(b.days));
    final matches = matchRecipes(catalog, pantry, today: today);
    final response = await http
        .post(
          endpoint,
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'question': question,
            'history': [
              for (final turn in history)
                {'question': turn.question, 'answer': turn.answer},
            ],
            'previousRecipeId': previousRecipe?.id,
            'pantry': [
              for (final batch in batches.take(50))
                {
                  'name': batch.item.name,
                  'quantity': batch.item.quantity,
                  'unit': batch.item.unit,
                  'daysToExpiry': batch.days,
                },
            ],
            'recipes': [
              for (final match in matches)
                {
                  'id': match.recipe.id,
                  'title': match.recipe.title,
                  'minutes': match.recipe.minutes,
                  'category': match.recipe.category.label,
                  'expiringIngredients': match.expiringIngredients,
                  'ingredients': match.recipe.ingredients
                      .map(_ingredient)
                      .toList(),
                  'shortfalls': match.shortfalls.map(_ingredient).toList(),
                },
            ],
          }),
        )
        .timeout(const Duration(seconds: 25));
    if (response.statusCode != 200) {
      throw StateError(
        'Gemini assistant returned HTTP ${response.statusCode}.',
      );
    }
    final payload = jsonDecode(utf8.decode(response.bodyBytes));
    if (payload is! Map<String, dynamic> || payload['text'] is! String) {
      throw const FormatException('Invalid assistant reply.');
    }
    final text = (payload['text'] as String).trim();
    if (text.isEmpty) throw const FormatException('Empty assistant reply.');
    return PantryAssistantReply(
      text,
      recipe: catalog
          .where((recipe) => recipe.id == payload['recipeId'])
          .firstOrNull,
    );
  }

  static Map<String, Object> _ingredient(Ingredient ingredient) => {
    'name': ingredient.name,
    'quantity': ingredient.quantity,
    'unit': ingredient.unit,
  };
}
