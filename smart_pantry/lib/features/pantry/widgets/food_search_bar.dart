import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/pantry_provider.dart';

class FoodSearchBar extends ConsumerWidget {
  const FoodSearchBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return TextField(
      onChanged: (value) =>
          ref.read(pantrySearchQueryProvider.notifier).setQuery(value),
      decoration: const InputDecoration(
        labelText: 'Search ingredients',
        prefixIcon: Icon(Icons.search),
      ),
    );
  }
}
