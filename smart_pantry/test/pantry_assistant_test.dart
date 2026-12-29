import 'dart:async';
import 'dart:convert';

import 'package:firebase_ai/firebase_ai.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_pantry/demo_data.dart';
import 'package:smart_pantry/features/recipes/pantry_assistant.dart';
import 'package:smart_pantry/features/recipes/pantry_assistant_page.dart';
import 'package:smart_pantry/features/recipes/pantry_gemini_client.dart';
import 'package:smart_pantry/features/recipes/recipes.dart';
import 'package:smart_pantry/models/food_item.dart';

class _ControlledGemini extends PantryGeminiClient {
  _ControlledGemini() : super((_) async => null);

  final replies = <Completer<PantryAssistantReply>>[];
  final questions = <String>[];
  final inventoryAvailable = <bool>[];

  @override
  Future<PantryAssistantReply> answer(
    String question, {
    required List<FoodItem> pantry,
    required List<Recipe> catalog,
    required Iterable<PantryChatTurn> history,
    bool pantryAvailable = true,
    Recipe? previousRecipe,
  }) {
    questions.add(question);
    inventoryAvailable.add(pantryAvailable);
    final reply = Completer<PantryAssistantReply>();
    replies.add(reply);
    return reply.future;
  }
}

void main() {
  final today = DateTime(2026, 12, 12);
  FoodItem food(
    String name,
    int days, {
    double quantity = 1,
    String unit = 'pieces',
  }) => FoodItem(
    id: '$name-$days',
    name: name,
    quantity: quantity,
    unit: unit,
    category: 'Other',
    location: 'Refrigerator',
    expirationDate: mealPlanDay(today, days),
  );

  PantryAssistantReply ask(
    String question,
    List<FoodItem> pantry, {
    Recipe? previousRecipe,
  }) => answerPantryQuestion(
    question,
    pantry: pantry,
    catalog: recipeCatalog,
    previousRecipe: previousRecipe,
    today: today,
  );

  testWidgets(
    'Gemini handles general questions while pantry loads and retries',
    (tester) async {
      final client = _ControlledGemini();
      await tester.pumpWidget(
        MaterialApp(
          home: PantryAssistantPage(
            pantry: const AsyncLoading(),
            catalog: recipeCatalog,
            gemini: client,
          ),
        ),
      );
      await tester.enterText(find.byType(TextField), 'What is a leap year?');
      await tester.pump();
      await tester.tap(find.byTooltip('Send question'));
      await tester.pump();
      expect(find.text('…'), findsOneWidget);
      expect(client.inventoryAvailable, [false]);
      client.replies.single.completeError(
        const PantryGeminiException('Couldn’t get a reply. Try again.'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Couldn’t get a reply. Try again.'), findsOneWidget);
      await tester.tap(find.text('Retry reply'));
      await tester.pump();
      expect(client.questions, [
        'What is a leap year?',
        'What is a leap year?',
      ]);
      client.replies.last.complete(
        const PantryAssistantReply('It has 366 days.'),
      );
      await tester.pumpAndSettle();
      expect(find.text('It has 366 days.'), findsOneWidget);
      expect(find.text('What is a leap year?'), findsOneWidget);
    },
  );

  test(
    'Gemini client sends recent chat and current recipe shortfalls',
    () async {
      final recipe = starterRecipes.first;
      final client = PantryGeminiClient((messages) async {
        expect(messages.map((message) => message.role), [
          'user',
          'model',
          'user',
        ]);
        expect((messages[1].parts.single as TextPart).text, 'Try an omelette.');
        final body = jsonDecode((messages.last.parts.single as TextPart).text);
        expect(body['previousRecipeId'], recipe.id);
        expect(body['recipes'][0]['shortfalls'][0]['quantity'], 1);
        return jsonEncode({
          'text': 'You need one more egg.',
          'recipeId': recipe.id,
        });
      });
      final reply = await client.answer(
        'What am I missing?',
        pantry: [
          food('Egg', 1).copyWith(
            expirationDate: DateTime.now().add(const Duration(days: 2)),
          ),
        ],
        catalog: [recipe],
        history: [(question: 'What can I cook?', answer: 'Try an omelette.')],
        previousRecipe: recipe,
      );
      expect(reply.text, 'You need one more egg.');
      expect(reply.recipe, recipe);
    },
  );

  test(
    'Expiry questions sort batches and distinguish upcoming and expired stock',
    () {
      final pantry = [
        food('Milk', 3),
        food('Spinach', -1),
        food('Tomato', 1),
        food('Egg', 0),
      ];
      final upcoming = ask('What will expire first?', pantry).text;
      expect(upcoming.indexOf('Egg'), lessThan(upcoming.indexOf('Tomato')));
      expect(upcoming, isNot(contains('Spinach')));
      expect(
        ask('What expires today?', pantry).text,
        contains('Egg · 1 piece · expires today'),
      );
      expect(
        ask('What expires tomorrow?', pantry).text,
        isNot(contains('Milk')),
      );
      expect(ask('What is already expired?', pantry).text, contains('Spinach'));
      expect(
        ask('How much cheese do I have?', pantry).text,
        contains('no matching'),
      );
    },
  );

  test(
    'Recipe responses respect ingredient aliases and use real shortfalls',
    () {
      final pantry = [
        food('Tomatoes', 1, quantity: 4),
        food('Eggs', 7, quantity: 2),
        food('Cheese', 8, quantity: 20, unit: 'Grams'),
      ];
      final reply = ask(
        'What can I make with tomatoes and eggs in 15 minutes?',
        pantry,
      );
      expect(reply.recipe?.title, 'Tomato & cheese omelette');
      expect(reply.text, contains('Cheese · 10 g'));
      expect(reply.text, contains('1 ingredient expiring soon'));
      expect(
        ask('What am I missing?', pantry, previousRecipe: reply.recipe).text,
        contains('Cheese · 10 g'),
      );
      expect(ask('What can I make with lobster?', pantry).recipe, isNull);
    },
  );

  test('Conversation uses the latest pantry and only recommends expiring stock when asked', () {
    final pantry = [
      food('Tomato', 7, quantity: 3),
      food('Egg', 8, quantity: 6),
      food('Cheese', 8, quantity: 30, unit: 'g'),
    ];
    expect(
      ask('What can I cook?', pantry).text,
      contains('all the listed ingredients'),
    );
    expect(ask('I need a quick recipe', pantry).recipe?.minutes, 15);
    expect(
      ask('Suggest a recipe using expiring ingredients', pantry).recipe,
      isNull,
    );
    final replacement = pantry.first.copyWith(expirationDate: today);
    expect(
      ask('Suggest a recipe using expiring ingredients', [
        replacement,
        ...pantry.skip(1),
      ]).recipe,
      isNotNull,
    );
    expect(ask('Tell me a joke', pantry).recipe, isNull);
  });

  testWidgets('Guest can ask about expiry, request a recipe and open it', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final planner = MemoryMealPlanRepository();
    addTearDown(planner.dispose);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: RecipesFeature.guest(
                pantry: demoPantry(),
                mealPlanner: planner,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Ask Pantry Assistant'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('What expires first?'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Tomato · 4 pieces · expires tomorrow'),
      findsOneWidget,
    );

    await tester.enterText(
      find.byType(TextField),
      'What can I make with spinach?',
    );
    await tester.pump();
    await tester.tap(find.byTooltip('Send question'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Try Cheesy spinach scramble'), findsOneWidget);

    await tester.tap(find.text('View recipe'));
    await tester.pumpAndSettle();
    expect(find.text('Cheesy spinach scramble'), findsOneWidget);
    expect(find.text('Ingredients'), findsOneWidget);
  });
}
