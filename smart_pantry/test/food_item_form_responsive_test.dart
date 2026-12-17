import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_pantry/features/pantry/pantry.dart';
import 'package:smart_pantry/theme/pantry_theme.dart';

import 'support/pantry_test_harness.dart';

Future<void> _pumpAt(
  WidgetTester tester, {
  required double width,
  required double textScale,
  FoodItem? item,
}) async {
  final service = PantryService.fromStore(
    auth: FakeFirebaseAuth(FakeAuthUser('user-a')),
    store: MemoryPantryDocumentStore(),
  );
  tester.view.physicalSize = Size(width, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [pantryServiceProvider.overrideWithValue(service)],
      child: MaterialApp(
        theme: pantryTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: item == null ? const AddFoodScreen() : EditFoodScreen(item: item),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  // The longest canonical option in each dropdown, plus a dated item, so the
  // date row shows a full date next to its button.
  final longest = FoodItem(
    id: 'long',
    name: 'Sparkling water',
    quantity: 12,
    unit: 'Milliliters',
    category: 'Vegetables',
    location: 'Pantry/Cupboard',
    expirationDate: DateTime(2026, 12, 31),
    dateAdded: DateTime(2026, 12, 1),
  );

  for (final textScale in [1.0, 2.0]) {
    testWidgets('add-food form fits 320px at ${textScale}x text', (
      tester,
    ) async {
      await _pumpAt(tester, width: 320, textScale: textScale);
      expect(tester.takeException(), isNull);
    });

    testWidgets('edit form with longest options fits 320px at '
        '${textScale}x text', (tester) async {
      await _pumpAt(tester, width: 320, textScale: textScale, item: longest);
      expect(tester.takeException(), isNull);
      expect(find.text('Choose date'), findsOneWidget);
    });
  }

  testWidgets('choose date stays usable at 320px and 2x text', (tester) async {
    await _pumpAt(tester, width: 320, textScale: 2, item: longest);
    await tester.ensureVisible(find.text('Choose date'));
    await tester.tap(find.text('Choose date'));
    await tester.pumpAndSettle();
    expect(find.byType(DatePickerDialog), findsOneWidget);
  });
}
