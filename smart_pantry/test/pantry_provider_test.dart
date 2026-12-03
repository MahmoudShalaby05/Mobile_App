import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_pantry/features/pantry/pantry.dart';

import 'support/pantry_test_harness.dart';

void main() {
  test('filtered pantry provider combines search, filters and sort', () async {
    final milk = testFoodItem(id: '1', name: 'Milk', category: 'Dairy', days: 5);
    final tomato = testFoodItem(
      id: '2',
      name: 'Tomato',
      category: 'Fruits',
      location: 'Freezer',
      days: 1,
    );
    final container = ProviderContainer(
      overrides: [
        pantryItemsProvider.overrideWith(
          (ref) => Stream.value([milk, tomato]),
        ),
      ],
    );
    addTearDown(container.dispose);

    final subscription = container.listen(pantryItemsProvider, (_, _) {});
    addTearDown(subscription.close);
    // The raw stream keeps Firestore order; only the filtered view sorts.
    expect(
      (await container.read(pantryItemsProvider.future)).map((item) => item.name),
      ['Milk', 'Tomato'],
    );
    expect(
      container.read(filteredPantryItemsProvider).value?.map((item) => item.name),
      ['Tomato', 'Milk'],
    );

    container.read(pantrySearchQueryProvider.notifier).setQuery('tom');
    expect(
      container.read(filteredPantryItemsProvider).value?.map((item) => item.name),
      ['Tomato'],
    );

    container.read(pantrySearchQueryProvider.notifier).clear();
    container.read(selectedCategoryProvider.notifier).select('Dairy');
    expect(
      container.read(filteredPantryItemsProvider).value?.map((item) => item.name),
      ['Milk'],
    );
  });
}
