import 'dart:convert';

import 'package:firebase_ai/firebase_ai.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import '../../firebase_options.dart';
import '../../models/food_item.dart';
import 'pantry_assistant.dart';
import 'recipe.dart';
import 'recipe_matcher.dart';

typedef PantryChatTurn = ({String question, String answer});

class PantryGeminiException implements Exception {
  const PantryGeminiException(this.message);

  final String message;
}

class PantryGeminiClient {
  const PantryGeminiClient(this._generate);

  final Future<String?> Function(List<Content>) _generate;

  /// Uses the existing team Firebase project, including during emulator testing.
  static PantryGeminiClient? get configured {
    if (kIsWeb ||
        defaultTargetPlatform != TargetPlatform.android ||
        Firebase.apps.isEmpty) {
      return null;
    }
    GenerativeModel? model;
    return PantryGeminiClient((messages) async {
      model ??= FirebaseAI.googleAI(app: await _aiApp()).generativeModel(
        model: 'gemini-3.1-flash-lite',
        systemInstruction: Content.system(
          'You are Smart Pantry’s assistant. Answer general questions directly. '
          'For pantry questions, use the current inventory and recipe shortfalls. '
          'Negative daysToExpiry means expired. Never recommend using expired '
          'food. If pantryAvailable is false, explain that stock could not be '
          'verified when relevant. When recommending a catalog recipe, return '
          'its exact recipeId. Otherwise omit recipeId.',
        ),
        generationConfig: GenerationConfig(
          maxOutputTokens: 2048,
          responseMimeType: 'application/json',
          responseSchema: Schema.object(
            properties: {'text': Schema.string(), 'recipeId': Schema.string()},
            optionalProperties: ['recipeId'],
          ),
        ),
      );
      return (await model!.generateContent(messages)).text;
    });
  }

  static Future<FirebaseApp> _aiApp() async {
    const name = 'smart-pantry-ai';
    final existing = Firebase.apps.where((app) => app.name == name).firstOrNull;
    // Keep the assistant's App Check session separate from Auth and Firestore.
    final app =
        existing ??
        await Firebase.initializeApp(
          name: name,
          options: DefaultFirebaseOptions.android,
        );
    await FirebaseAppCheck.instanceFor(app: app).activate(
      providerAndroid: kDebugMode
          ? const AndroidDebugProvider()
          : const AndroidPlayIntegrityProvider(),
    );
    return app;
  }

  Future<PantryAssistantReply> answer(
    String question, {
    required List<FoodItem> pantry,
    required List<Recipe> catalog,
    required Iterable<PantryChatTurn> history,
    bool pantryAvailable = true,
    Recipe? previousRecipe,
  }) async {
    final today = DateTime.now();
    final batches = [
      for (final item in pantry)
        if (item.quantity.isFinite && item.quantity > 0)
          (item: item, days: pantryExpiryDays(item.expirationDate, today)),
    ]..sort((a, b) => a.days.compareTo(b.days));
    final matches = matchRecipes(catalog, pantry, today: today);
    final messages = [
      for (final turn in history) ...[
        Content.text(turn.question),
        Content.model([TextPart(turn.answer)]),
      ],
      Content.text(
        jsonEncode({
          'question': question,
          'previousRecipeId': previousRecipe?.id,
          'pantryAvailable': pantryAvailable,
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
                if (pantryAvailable)
                  'expiringIngredients': match.expiringIngredients,
                'ingredients': match.recipe.ingredients
                    .map(_ingredient)
                    .toList(),
                if (pantryAvailable)
                  'shortfalls': match.shortfalls.map(_ingredient).toList(),
              },
          ],
        }),
      ),
    ];
    final String? response;
    try {
      response = await _generate(messages).timeout(const Duration(seconds: 35));
    } on QuotaExceeded {
      throw const PantryGeminiException(
        'The assistant reached its usage limit. Try again later.',
      );
    } on ServiceApiNotEnabled {
      throw const PantryGeminiException(
        'Firebase AI Logic needs to be enabled for the team project.',
      );
    } on FirebaseException catch (error) {
      if (error.plugin != 'firebase_app_check') rethrow;
      throw const PantryGeminiException(
        'Firebase App Check needs to verify this Android build.',
      );
    }
    if (response == null) {
      throw const PantryGeminiException(
        'The assistant couldn’t answer that question. Try rephrasing it.',
      );
    }
    final payload = jsonDecode(response);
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
