import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/pantry_provider.dart';

/// Search field bound to [pantrySearchQueryProvider].
///
/// The text starts from the provider's current query, so reopening the screen
/// shows the search that is still filtering the list.
class FoodSearchBar extends ConsumerStatefulWidget {
  const FoodSearchBar({super.key});

  @override
  ConsumerState<FoodSearchBar> createState() => _FoodSearchBarState();
}

class _FoodSearchBarState extends ConsumerState<FoodSearchBar> {
  late final TextEditingController _controller = TextEditingController(
    text: ref.read(pantrySearchQueryProvider),
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Follow resets made elsewhere, such as an account switch.
    ref.listen(pantrySearchQueryProvider, (_, query) {
      if (_controller.text != query) _controller.text = query;
    });
    final hasQuery = ref.watch(
      pantrySearchQueryProvider.select((query) => query.isNotEmpty),
    );
    return TextField(
      controller: _controller,
      onChanged: (value) =>
          ref.read(pantrySearchQueryProvider.notifier).setQuery(value),
      decoration: InputDecoration(
        labelText: 'Search ingredients',
        prefixIcon: const Icon(Icons.search),
        suffixIcon: hasQuery
            ? IconButton(
                tooltip: 'Clear search',
                icon: const Icon(Icons.close),
                onPressed: () =>
                    ref.read(pantrySearchQueryProvider.notifier).clear(),
              )
            : null,
      ),
    );
  }
}
