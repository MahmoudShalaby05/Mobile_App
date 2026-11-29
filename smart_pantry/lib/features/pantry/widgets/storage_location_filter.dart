import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../pantry_options.dart';
import '../providers/pantry_provider.dart';

class StorageLocationFilter extends ConsumerWidget {
  const StorageLocationFilter({this.extraValues = const [], super.key});

  final Iterable<String> extraValues;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(selectedStorageLocationProvider);
    final values = {...pantryStorageLocations, ...extraValues}.toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              'Storage',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            const Spacer(),
            if (selected != null)
              TextButton(
                onPressed: () => ref
                    .read(selectedStorageLocationProvider.notifier)
                    .clear(),
                child: const Text('Clear'),
              ),
          ],
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final location in values)
              FilterChip(
                label: Text(location),
                selected: selected == location,
                onSelected: (isSelected) {
                  ref
                      .read(selectedStorageLocationProvider.notifier)
                      .select(isSelected ? location : null);
                },
              ),
          ],
        ),
      ],
    );
  }
}
