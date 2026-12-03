import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../widgets/pantry_widgets.dart';
import '../providers/pantry_provider.dart';
import '../services/pantry_service.dart';
import '../widgets/food_item_form.dart';

class AddFoodScreen extends ConsumerWidget {
  const AddFoodScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(title: const Text('Add food')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const PageHeading(
                'Add food',
                'Save an item to your pantry inventory.',
              ),
              FoodItemForm(
                submitLabel: 'Save item',
                onSubmit: (item) async {
                  try {
                    await ref.read(pantryServiceProvider).addFoodItem(item);
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('Saved ${item.name}.')),
                    );
                    Navigator.of(context).pop(true);
                  } catch (error) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(pantryErrorMessage(error))),
                      );
                    }
                    // Tell the form the save failed so it re-enables.
                    rethrow;
                  }
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
