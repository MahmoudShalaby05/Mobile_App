import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../models/food_item.dart';
import '../../../widgets/pantry_widgets.dart';
import '../pantry_query.dart';
import '../providers/pantry_provider.dart';
import '../services/pantry_service.dart';
import '../widgets/category_filter.dart';
import '../widgets/empty_pantry_state.dart';
import '../widgets/food_item_card.dart';
import '../widgets/food_search_bar.dart';
import '../widgets/storage_location_filter.dart';
import 'add_food_screen.dart';
import 'edit_food_screen.dart';

const _sortLabels = {
  PantrySort.name: 'Name A–Z',
  PantrySort.expirationDate: 'Expiration date (earliest first)',
};

class PantryScreen extends ConsumerWidget {
  const PantryScreen({super.key});

  Future<void> _openAdd(BuildContext context) {
    return Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const AddFoodScreen()));
  }

  Future<void> _openEdit(BuildContext context, FoodItem item) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => EditFoodScreen(item: item)),
    );
  }

  Future<void> _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    FoodItem item,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Delete ${item.name}?'),
        content: const Text(
          'This removes the item from your pantry. This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      final deleted = await ref
          .read(pantryPendingDeletesProvider.notifier)
          .delete(item);
      if (!deleted || !context.mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Deleted ${item.name}.')));
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(pantryErrorMessage(error))));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pantry = ref.watch(pantryItemsProvider);
    final visible = ref.watch(filteredPantryItemsProvider);
    final sort = ref.watch(pantrySortProvider);
    final deleting = ref.watch(pantryPendingDeletesProvider);
    // Adding needs a working pantry; signed-out and unconfigured sessions
    // see the reason in the error state instead.
    final canAdd = !pantry.hasError;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const PageHeading(
          'My pantry',
          'Keep track of what’s in your kitchen.',
        ),
        FilledButton.icon(
          onPressed: canAdd ? () => _openAdd(context) : null,
          icon: const Icon(Icons.add),
          label: const Text('Add food'),
        ),
        const SizedBox(height: 16),
        const FoodSearchBar(),
        const SizedBox(height: 16),
        pantry.when(
          skipLoadingOnReload: pantry.retrying,
          // Errors always replace the list: a retained value may belong to the
          // previously signed-in account.
          loading: () => const Padding(
            padding: EdgeInsets.symmetric(vertical: 48),
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (error, _) => _PantryError(
            message: pantryErrorMessage(error),
            onRetry: () => ref.invalidate(pantryItemsProvider),
          ),
          data: (allItems) {
            final items = visible.value ?? allItems;
            if (allItems.isEmpty) {
              return const EmptyPantryState();
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                CategoryFilter(
                  extraValues: allItems.map((item) => item.category),
                ),
                const SizedBox(height: 12),
                StorageLocationFilter(
                  extraValues: allItems.map((item) => item.storageLocation),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<PantrySort>(
                  // Fit the field to the screen instead of the longest label.
                  // The closed field shortens a long label; the menu wraps it.
                  isExpanded: true,
                  itemHeight: null,
                  initialValue: sort,
                  decoration: const InputDecoration(labelText: 'Sort by'),
                  selectedItemBuilder: (_) => [
                    for (final label in _sortLabels.values)
                      Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
                  ],
                  items: [
                    for (final MapEntry(:key, :value) in _sortLabels.entries)
                      DropdownMenuItem(value: key, child: Text(value)),
                  ],
                  onChanged: (value) {
                    if (value != null) {
                      ref.read(pantrySortProvider.notifier).select(value);
                    }
                  },
                ),
                const SizedBox(height: 16),
                if (items.isEmpty)
                  const EmptyPantryState(
                    title: 'No matching items.',
                    description:
                        'Try a different search, or clear the category and storage filters.',
                  )
                else
                  for (final item in items)
                    FoodItemCard(
                      key: ValueKey(item.id),
                      item: item,
                      deleting: deleting.contains(item.id),
                      onEdit: () => _openEdit(context, item),
                      onDelete: () => _confirmDelete(context, ref, item),
                    ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _PantryError extends StatelessWidget {
  const _PantryError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 32),
      child: Column(
        children: [
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          TextButton(onPressed: onRetry, child: const Text('Try again')),
        ],
      ),
    );
  }
}
