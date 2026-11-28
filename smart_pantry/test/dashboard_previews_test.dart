import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_pantry/demo_data.dart';
import 'package:smart_pantry/features/dashboard/dashboard_page.dart';
import 'package:smart_pantry/features/recipes/recipe.dart';
import 'package:smart_pantry/features/recipes/recipe_catalog.dart';
import 'package:smart_pantry/features/recipes/recipe_matcher.dart';
import 'package:smart_pantry/features/recipes/recipe_presentation.dart';
import 'package:smart_pantry/models/food_item.dart';
import 'package:smart_pantry/theme/pantry_theme.dart';

FoodItem _item(String name, int days) {
  final now = DateTime.now();
  return FoodItem(
    id: name,
    name: name,
    quantity: 2.5,
    unit: 'kg',
    category: 'Produce',
    location: 'Refrigerator',
    expirationDate: DateTime(now.year, now.month, now.day + days),
  );
}

Future<void> _mount(
  WidgetTester tester, {
  Size size = const Size(360, 780),
  double textScale = 1,
  List<FoodItem> items = const [],
  List<RecipeMatch> matches = const [],
  ValueChanged<RecipeMatch>? onRecipe,
  ValueChanged<int>? onOpen,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: pantryTheme(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: DashboardPage(
            pantryCount: items.length,
            urgent: items,
            shoppingCount: 0,
            recommendations: matches,
            openRecipe: onRecipe ?? (_) {},
            open: onOpen ?? (_) {},
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Compact hero and ordered Use First preview keep their links', (
    tester,
  ) async {
    final opens = <int>[];
    await _mount(
      tester,
      items: [
        _item('Old spinach', -1),
        _item('Fresh peas', 1),
        _item('Tomatoes', 0),
        _item('Not included in the preview', 2),
      ],
      onOpen: opens.add,
    );
    final hero = find.ancestor(
      of: find.text('Cook what you have'),
      matching: find.byType(ClipRRect),
    );
    expect(tester.getSize(hero).height, lessThan(244));
    final expired = find.text('Expired');
    final tomorrow = find.text('Expires tomorrow');
    expect(
      tester.getTopLeft(expired).dy,
      lessThan(tester.getTopLeft(tomorrow).dy),
    );
    expect(
      tester.getTopLeft(find.text('Use first')).dy,
      lessThan(tester.getTopLeft(find.text('Cook from your pantry')).dy),
    );
    expect(find.text('2.50 kg · Refrigerator'), findsNWidgets(3));
    expect(find.text('Expires today'), findsOneWidget);
    expect(find.text('Not included in the preview'), findsNothing);
    for (final action in ['Explore recipes', 'View all', 'See recipes']) {
      final button = find.text(action);
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button);
    }
    expect(opens, [4, 2, 4]);
  });

  testWidgets('Recipe previews align, show the next card and open on tap', (
    tester,
  ) async {
    final opened = <RecipeMatch>[];
    final matches = matchRecipes(starterRecipes, demoPantry());
    await _mount(tester, matches: matches, onRecipe: opened.add);
    final cards = find.byType(Card);
    expect(cards, findsNWidgets(matches.length));
    final first = cards.first;
    final second = cards.at(1);
    expect(tester.getSize(first), tester.getSize(second));
    final photos = find.descendant(
      of: cards,
      matching: find.byType(RecipePhoto),
    );
    expect(tester.getSize(photos.first).aspectRatio, closeTo(1.65, 0.01));
    expect(tester.getSize(photos.first), tester.getSize(photos.at(1)));
    expect(find.text('Ready to cook'), findsWidgets);
    expect(find.textContaining(' expiring ingredient'), findsWidgets);
    expect(find.textContaining(' min'), findsWidgets);

    final shelf = find.byWidgetPredicate(
      (widget) =>
          widget is SingleChildScrollView &&
          widget.scrollDirection == Axis.horizontal,
    );
    await tester.ensureVisible(shelf);
    await tester.pumpAndSettle();
    final viewport = tester.getRect(shelf);
    expect(tester.getTopLeft(second).dx, lessThan(viewport.right));
    expect(tester.getTopRight(second).dx, greaterThan(viewport.right));
    final scroll = find.descendant(
      of: shelf,
      matching: find.byType(Scrollable),
    );
    final position = tester.state<ScrollableState>(scroll).position;
    expect(position.pixels, 0);
    await tester.drag(shelf, const Offset(-360, 0));
    await tester.pumpAndSettle();
    expect(position.pixels, greaterThan(0));
    final lastTitle = find.text(matches.last.recipe.title);
    await tester.ensureVisible(lastTitle);
    await tester.pumpAndSettle();
    await tester.tap(lastTitle);
    expect(opened, [matches.last]);
  });

  testWidgets('Previews fit narrow layouts with double-sized text', (
    tester,
  ) async {
    const longFood = 'Extra long name for fresh seasonal leafy greens';
    const longRecipe = 'Roasted vegetable and chickpea weeknight dinner';
    const ingredient = Ingredient('Chickpeas', 1, 'can');
    const recipe = Recipe(longRecipe, 25, [ingredient], []);
    await _mount(
      tester,
      size: const Size(320, 780),
      textScale: 2,
      items: [_item(longFood, 2)],
      matches: [
        RecipeMatch(recipe, const [ingredient], 2),
      ],
    );
    for (final label in [
      'Explore recipes',
      longFood,
      'Expires in 2 days',
      longRecipe,
      '0/1 ingredients',
      'Uses 2 expiring ingredients',
    ]) {
      final item = find.text(label);
      expect(item, findsOneWidget);
      await tester.ensureVisible(item);
      await tester.pumpAndSettle();
    }
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'Featured hero opens the first recipe directly at large text sizes',
    (tester) async {
      final matches = matchRecipes(starterRecipes, demoPantry());
      final opened = <RecipeMatch>[];
      final tabs = <int>[];
      await _mount(
        tester,
        size: const Size(320, 780),
        textScale: 2,
        matches: matches,
        onRecipe: opened.add,
        onOpen: tabs.add,
      );
      final action = find.text('View featured recipe');
      await tester.ensureVisible(action);
      await tester.pumpAndSettle();
      await tester.tap(action);
      expect(opened, [matches.first]);
      expect(tabs, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );
}
