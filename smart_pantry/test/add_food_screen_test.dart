import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_pantry/features/pantry/pantry.dart';
import 'package:smart_pantry/theme/pantry_theme.dart';

import 'support/pantry_test_harness.dart';

void main() {
  testWidgets('validates the add-food form before saving', (tester) async {
    final store = MemoryPantryDocumentStore();
    final auth = FakeFirebaseAuth(FakeAuthUser('user-a'));
    final service = PantryService.fromStore(auth: auth, store: store);
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [pantryServiceProvider.overrideWithValue(service)],
        child: MaterialApp(
          theme: pantryTheme(),
          home: const AddFoodScreen(),
        ),
      ),
    );

    await tester.ensureVisible(find.text('Save item'));
    await tester.tap(find.text('Save item'));
    await tester.pump();
    expect(find.text('Enter a food name'), findsOneWidget);
    expect(find.text('Enter a quantity greater than zero'), findsOneWidget);
    expect(find.text('Choose an expiration date'), findsOneWidget);
    expect(await service.getFoodItems(), isEmpty);
  });

  testWidgets('saves a valid item through the add-food form', (tester) async {
    final store = MemoryPantryDocumentStore();
    final auth = FakeFirebaseAuth(FakeAuthUser('user-a'));
    final service = PantryService.fromStore(auth: auth, store: store);
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [pantryServiceProvider.overrideWithValue(service)],
        child: MaterialApp(
          theme: pantryTheme(),
          home: const AddFoodScreen(),
        ),
      ),
    );

    await tester.enterText(find.widgetWithText(TextFormField, 'Food name'), 'Yogurt');
    await tester.enterText(find.widgetWithText(TextFormField, 'Quantity'), '2');
    await tester.tap(find.text('Choose date'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Save item'));
    await tester.tap(find.text('Save item'));
    await tester.pumpAndSettle();

    final items = await service.getFoodItems();
    expect(items, hasLength(1));
    expect(items.single.name, 'Yogurt');
    expect(items.single.quantity, 2);
    expect(items.single.unit, 'Pieces');
    expect(items.single.category, 'Fruits');
    expect(items.single.storageLocation, 'Refrigerator');
  });
}
