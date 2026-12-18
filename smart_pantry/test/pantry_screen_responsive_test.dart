import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_pantry/features/pantry/pantry.dart';
import 'package:smart_pantry/theme/pantry_theme.dart';

import 'support/pantry_test_harness.dart';

Future<void> _pumpPantry(WidgetTester tester, double textScale) async {
  tester.view.physicalSize = const Size(320, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        pantryItemsProvider.overrideWith(
          (ref) => Stream.value([testFoodItem(id: '1')]),
        ),
      ],
      child: MaterialApp(
        theme: pantryTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        // The same 16px side padding the shell uses around this screen.
        home: const Scaffold(
          body: SingleChildScrollView(
            padding: EdgeInsets.all(16),
            child: PantryScreen(),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  final dropdown = find.byType(DropdownButtonFormField<PantrySort>);

  for (final textScale in [1.0, 2.0]) {
    testWidgets('sort dropdown fits 320px at ${textScale}x text', (
      tester,
    ) async {
      await _pumpPantry(tester, textScale);
      expect(dropdown, findsOneWidget);
      expect(tester.takeException(), isNull);

      // The menu must fit and stay usable too, not just the closed field.
      await tester.ensureVisible(dropdown);
      await tester.tap(dropdown);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Name A–Z').last);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final container = ProviderScope.containerOf(tester.element(dropdown));
      expect(container.read(pantrySortProvider), PantrySort.name);
    });
  }
}
