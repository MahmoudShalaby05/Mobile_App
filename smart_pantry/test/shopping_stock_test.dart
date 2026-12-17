import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:smart_pantry/features/shopping/shopping_page.dart';
import 'package:smart_pantry/features/shopping/shopping_stock.dart';
import 'package:smart_pantry/models/food_item.dart';
import 'package:smart_pantry/models/shopping_item.dart';

const shoppingItem = ShoppingItem('shopping-1', 'Milk', 2, 'L');

FoodItem createFood({
  String id = 'food-1',
  String name = 'Milk',
  double quantity = 3,
  String unit = 'L',
  int expiresInDays = 5,
}) {
  return FoodItem(
    id: id,
    name: name,
    quantity: quantity,
    unit: unit,
    category: 'Dairy',
    location: 'Refrigerator',
    expirationDate: DateTime.now().add(Duration(days: expiresInDays)),
  );
}

Widget createShoppingPage({
  required ShoppingStock stock,
  Future<ShoppingItem?> Function(ShoppingItem)? onToggle,
}) {
  return MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(
        child: ShoppingPage.withStock(
          items: const [shoppingItem],
          stock: stock,
          toggle: onToggle ?? (item) => null,
          onAddItem: (name, quantity, unit) => null,
          onEditItem: (item, name, quantity, unit) => null,
          onDeleteItem: (item) {},
        ),
      ),
    ),
  );
}

void main() {
  group('Shopping stock model', () {
    test('Loading and unavailable stock are not known stock', () {
      const loading = ShoppingStock.loading();
      const unavailable = ShoppingStock.unavailable();
      final known = ShoppingStock.known([]);

      expect(loading.isKnown, isFalse);
      expect(unavailable.isKnown, isFalse);
      expect(known.isKnown, isTrue);
    });

    test('Unknown stock displays only the requested quantity', () {
      expect(
        shoppingItemDetails(
          item: shoppingItem,
          stock: const ShoppingStock.loading(),
        ),
        '2 L',
      );

      expect(
        shoppingItemDetails(
          item: shoppingItem,
          stock: const ShoppingStock.unavailable(),
        ),
        '2 L',
      );
    });

    test('Known zero stock displays only the requested quantity', () {
      expect(
        shoppingItemDetails(item: shoppingItem, stock: ShoppingStock.known([])),
        '2 L',
      );
    });

    test('Known positive stock displays available quantity', () {
      expect(
        shoppingItemDetails(
          item: shoppingItem,
          stock: ShoppingStock.known([createFood()]),
        ),
        '2 L · 3 L in pantry',
      );
    });

    test('Stock calculation sums normalized matching items', () {
      final pantry = [
        createFood(id: 'food-1', name: ' MILK ', quantity: 3, unit: 'l'),
        createFood(id: 'food-2', name: 'milk', quantity: 2, unit: 'liters'),
        createFood(id: 'food-3', name: 'Milk', quantity: 10, expiresInDays: -5),
        createFood(id: 'food-4', name: 'Milk', quantity: 500, unit: 'ml'),
        createFood(id: 'food-5', name: 'Juice', quantity: 4),
      ];

      expect(
        calculateShoppingStockQuantity(item: shoppingItem, pantry: pantry),
        5.0,
      );
    });

    test('Known stock protects its list from external changes', () {
      final pantry = [createFood()];
      final stock = ShoppingStockKnown(pantry);

      pantry.clear();

      expect(stock.pantry, hasLength(1));

      expect(() => stock.pantry.clear(), throwsUnsupportedError);
    });
  });

  group('Shopping stock UI', () {
    testWidgets('Shopping controls remain enabled while Pantry is loading', (
      tester,
    ) async {
      await tester.pumpWidget(
        createShoppingPage(stock: const ShoppingStock.loading()),
      );

      expect(find.text('Checking pantry stock…'), findsOneWidget);

      expect(find.text('Milk'), findsOneWidget);
      expect(find.text('2 L'), findsOneWidget);

      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Add Item'))
            .onPressed,
        isNotNull,
      );

      expect(
        tester
            .widget<CheckboxListTile>(find.byType(CheckboxListTile))
            .onChanged,
        isNotNull,
      );

      expect(
        tester
            .widget<IconButton>(
              find.widgetWithIcon(IconButton, Icons.edit_outlined),
            )
            .onPressed,
        isNotNull,
      );

      expect(
        tester
            .widget<IconButton>(
              find.widgetWithIcon(IconButton, Icons.delete_outline),
            )
            .onPressed,
        isNotNull,
      );
    });

    testWidgets('Shopping controls remain enabled when Pantry is unavailable', (
      tester,
    ) async {
      await tester.pumpWidget(
        createShoppingPage(stock: const ShoppingStock.unavailable()),
      );

      expect(
        find.text(
          'Pantry stock is unavailable. '
          'You can still manage your shopping list.',
        ),
        findsOneWidget,
      );

      expect(find.text('Milk'), findsOneWidget);
      expect(find.text('2 L'), findsOneWidget);

      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Add Item'))
            .onPressed,
        isNotNull,
      );

      expect(
        tester
            .widget<CheckboxListTile>(find.byType(CheckboxListTile))
            .onChanged,
        isNotNull,
      );

      expect(
        tester
            .widget<IconButton>(
              find.widgetWithIcon(IconButton, Icons.edit_outlined),
            )
            .onPressed,
        isNotNull,
      );

      expect(
        tester
            .widget<IconButton>(
              find.widgetWithIcon(IconButton, Icons.delete_outline),
            )
            .onPressed,
        isNotNull,
      );
    });

    testWidgets('User can trigger a purchase while stock is unavailable', (
      tester,
    ) async {
      var toggleCalls = 0;

      await tester.pumpWidget(
        createShoppingPage(
          stock: const ShoppingStock.unavailable(),
          onToggle: (item) async {
            expect(item.id, shoppingItem.id);
            toggleCalls++;
            return null;
          },
        ),
      );

      await tester.tap(find.byType(CheckboxListTile));
      await tester.pumpAndSettle();

      expect(toggleCalls, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'Stock recovery updates details without replacing Shopping state',
      (tester) async {
        await tester.pumpWidget(
          createShoppingPage(stock: const ShoppingStock.unavailable()),
        );

        final originalState = tester.state(find.byType(ShoppingPage));

        expect(find.text('2 L'), findsOneWidget);

        await tester.pumpWidget(
          createShoppingPage(stock: ShoppingStock.known([createFood()])),
        );

        await tester.pumpAndSettle();

        expect(find.text('2 L · 3 L in pantry'), findsOneWidget);

        expect(
          find.textContaining('Pantry stock is unavailable'),
          findsNothing,
        );

        expect(tester.state(find.byType(ShoppingPage)), same(originalState));

        expect(tester.takeException(), isNull);
      },
    );
  });
}
