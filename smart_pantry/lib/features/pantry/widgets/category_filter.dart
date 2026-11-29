import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../pantry_options.dart';
import '../providers/pantry_provider.dart';

class CategoryFilter extends ConsumerWidget {
  const CategoryFilter({this.extraValues = const [], super.key});

  final Iterable<String> extraValues;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(selectedCategoryProvider);
    final values = {...pantryCategories, ...extraValues}.toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text('Category', style: Theme.of(context).textTheme.labelLarge),
            const Spacer(),
            if (selected != null)
              TextButton(
                onPressed: () =>
                    ref.read(selectedCategoryProvider.notifier).clear(),
                child: const Text('Clear'),
              ),
          ],
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final category in values)
              FilterChip(
                label: Text(category),
                selected: selected == category,
                onSelected: (isSelected) {
                  ref
                      .read(selectedCategoryProvider.notifier)
                      .select(isSelected ? category : null);
                },
              ),
          ],
        ),
      ],
    );
  }
}
