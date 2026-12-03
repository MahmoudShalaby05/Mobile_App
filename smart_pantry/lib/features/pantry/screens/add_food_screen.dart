import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../models/food_item.dart';
import '../../../models/shopping_item.dart';
import '../../../widgets/pantry_widgets.dart';
import '../providers/pantry_provider.dart';
import '../services/pantry_service.dart';
import '../widgets/food_item_form.dart';

class AddFoodScreen extends ConsumerWidget {
  const AddFoodScreen({this.purchased, this.onSave, super.key});

  /// Shopping item to prefill the form from after it was checked off.
  final ShoppingItem? purchased;

  /// Replaces saving to the signed-in pantry, such as for the guest demo.
  final Future<void> Function(FoodItem item)? onSave;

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
              PageHeading(
                'Add food',
                purchased == null
                    ? 'Save an item to your pantry inventory.'
                    : 'You bought ${purchased!.name}. Check the category, '
                          'storage and expiration date to add it to your '
                          'pantry.',
              ),
              FoodItemForm(
                purchased: purchased,
                submitLabel: 'Save item',
                onSubmit: (item) async {
                  try {
                    if (onSave case final save?) {
                      await save(item);
                    } else {
                      await ref.read(pantryServiceProvider).addFoodItem(item);
                    }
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
