import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_pantry/demo_data.dart';
import 'package:smart_pantry/features/recipes/recipes.dart';
import 'package:smart_pantry/models/food_item.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Every recipe has a bundled photo', () async {
    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    for (final recipe in recipeCatalog) {
      final photo = recipe.imageAsset;
      expect(photo, isNotNull, reason: recipe.title);
      expect(manifest.listAssets(), contains(photo));
      expect((await rootBundle.load(photo!)).lengthInBytes, isPositive);
    }
  });

  test('Catalog has 24 unique stable IDs and complete recipe records', () {
    expect(recipeCatalog, hasLength(24));
    expect(recipeCatalog.map((recipe) => recipe.id).toSet(), hasLength(24));
    for (final recipe in recipeCatalog) {
      expect(recipe.id, matches(RegExp(r'^[a-z]+(?:-[a-z]+)*$')));
      expect(recipe.title, isNotEmpty);
      expect(recipe.minutes, isPositive);
      expect(recipe.servings, isPositive);
      expect(recipe.instructions, isNotEmpty);
      expect(recipe.ingredients.length, greaterThanOrEqualTo(3));
      expect(
        recipe.ingredients
            .map((ingredient) => recipeIngredientKey(ingredient.name))
            .toSet(),
        hasLength(recipe.ingredients.length),
      );
      for (final ingredient in recipe.ingredients) {
        expect(ingredient.quantity, isPositive);
        expect(['pieces', 'g', 'ml', 'cans'], contains(ingredient.unit));
      }
    }
  });

  test('Uses oldest compatible stock and ranks by calendar urgency', () {
    final today = DateTime(2026, 12, 12);
    FoodItem item(String name, double quantity, String unit, int days) =>
        FoodItem(
          id: '$name-$days',
          name: name,
          quantity: quantity,
          unit: unit,
          category: 'Other',
          location: 'Fridge',
          expirationDate: mealPlanDay(today, days),
        );
    const tomatoes = Recipe('Tomato plate', 5, [
      Ingredient('Tomato', 2, 'pieces'),
    ], []);
    const eggs = Recipe('Egg plate', 5, [Ingredient('Egg', 1, 'pieces')], []);
    const milk = Recipe('Milk', 5, [Ingredient('Milk', 400, 'ml')], []);
    final matches = matchRecipes(
      [eggs, tomatoes, milk],
      [
        item(' Tomatoes ', 1, 'Pieces', 0),
        item('Tomato', 1, 'pcs', 9),
        item('Eggs', 2, 'pieces', 2),
        item('Milk', 0.25, 'Liters', 3),
        item('Milk', 4, 'L', -1),
        item('Milk', 4, 'Bottles', 1),
      ],
      today: today,
    );
    expect(matches.map((match) => match.recipe), [tomatoes, eggs, milk]);
    expect(matches.first.earliestExpiryDays, 0);
    expect(matches.last.shortfalls.single.quantity, 150);
  });

  test('Does not count a pantry batch twice for repeated ingredients', () {
    const recipe = Recipe('Egg bake', 15, [
      Ingredient('Egg', 2, 'pieces'),
      Ingredient('Eggs', 2, 'Pieces'),
    ], []);
    final stock = demoPantry().firstWhere((item) => item.name == 'Egg');
    final match = matchRecipes([recipe], [stock.copyWith(quantity: 3)]).single;
    expect(match.shortfalls.single.quantity, 1);
  });

  test('Meal plan week boundaries and document date keys', () async {
    final monday = DateTime(2026, 12, 28);
    final sunday = DateTime(2027, 1, 3, 20);
    expect(mealPlanWeekStart(sunday), monday);
    expect(mealPlanDateKey(sunday), '2027-01-03');
    expect(
      PlannedMeal.fromDocument('2027-01-03', {
        'date': '2027-01-03',
        'recipeId': 'omelette',
      }).day,
      DateTime(2027, 1, 3),
    );
    expect(
      () => PlannedMeal.fromDocument('2027-02-31', {
        'date': '2027-02-31',
        'recipeId': 'omelette',
      }),
      throwsFormatException,
    );

    final repository = MemoryMealPlanRepository();
    addTearDown(repository.dispose);
    await repository.save(sunday, 'omelette');
    await repository.save(sunday, 'pasta');
    await repository.save(mealPlanDay(monday, 7), 'soup');
    expect((await repository.watchWeek(monday).first).single.recipeId, 'pasta');
    expect(
      (await repository.watchWeek(mealPlanDay(monday, 7)).first)
          .single
          .recipeId,
      'soup',
    );
    await repository.remove(sunday);
    expect(await repository.watchWeek(monday).first, isEmpty);
  });

  testWidgets('Guest can plan, replace, remove and switch weeks', (
    tester,
  ) async {
    final repository = MemoryMealPlanRepository();
    addTearDown(repository.dispose);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: WeeklyMealPlannerPage(
            repository: repository,
            matches: matchRecipes(recipeCatalog, demoPantry()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Future<void> choose(String recipe) async {
      await tester.enterText(find.byType(TextField), recipe);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, recipe));
      await tester.pumpAndSettle();
    }

    await tester.tap(find.text('Add a meal').first);
    await tester.pumpAndSettle();
    await choose('Banana oat porridge');
    expect(find.text('Banana oat porridge'), findsOneWidget);
    await tester.tap(find.text('Banana oat porridge'));
    await tester.pumpAndSettle();
    await choose('Tomato & cheese omelette');
    expect(find.text('Tomato & cheese omelette'), findsOneWidget);
    await tester.tap(find.byTooltip('Next week'));
    await tester.pumpAndSettle();
    expect(find.text('Tomato & cheese omelette'), findsNothing);
    await tester.tap(find.byTooltip('Previous week'));
    await tester.pumpAndSettle();
    expect(find.text('Tomato & cheese omelette'), findsOneWidget);
    await tester.tap(find.byTooltip(RegExp('Remove meal for')));
    await tester.pumpAndSettle();
    expect(find.text('Tomato & cheese omelette'), findsNothing);
  });

  testWidgets(
    'Failed shopping handoff keeps shortfalls visible and allows retry',
    (tester) async {
      final repository = MemoryMealPlanRepository();
      addTearDown(repository.dispose);
      var attempts = 0;
      List<Ingredient>? submitted;
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: RecipesFeature.guest(
                  pantry: demoPantry(),
                  mealPlanner: repository,
                  addMissing: (missing) async {
                    if (attempts++ == 0) throw StateError('Offline');
                    submitted = missing;
                  },
                ),
              ),
            ),
          ),
        ),
      );
      await tester.enterText(find.byType(TextField), 'rice bowl');
      await tester.pumpAndSettle();
      final bowl = find.text('Spinach & chickpea rice bowl');
      await tester.ensureVisible(bowl);
      await tester.pumpAndSettle();
      await tester.tap(bowl);
      await tester.pumpAndSettle();

      final add = find.text('Add missing to shopping list');
      await tester.ensureVisible(add);
      await tester.pumpAndSettle();
      await tester.tap(add);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Could not add the ingredients'),
        findsOneWidget,
      );
      await tester.ensureVisible(add);
      await tester.pumpAndSettle();
      await tester.tap(add);
      await tester.pumpAndSettle();

      expect(submitted?.map((ingredient) => ingredient.name), [
        'Chickpeas',
        'Lemon',
      ]);
      expect(find.text('Weekly meal planner'), findsOneWidget);
    },
  );
}
