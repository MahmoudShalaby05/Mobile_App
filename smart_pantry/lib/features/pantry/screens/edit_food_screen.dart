import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../models/food_item.dart';
import '../../../widgets/pantry_widgets.dart';
import '../providers/pantry_provider.dart';
import '../services/pantry_service.dart';
import '../widgets/food_item_form.dart';

class EditFoodScreen extends ConsumerWidget {
  const EditFoodScreen({required this.item, super.key});

  final FoodItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(title: Text('Edit ${item.name}')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeading(
                'Edit food',
                'Update the details for ${item.name}.',
              ),
              FoodItemForm(
                initial: item,
                submitLabel: 'Save changes',
                onSubmit: (updated) async {
                  try {
                    await ref
                        .read(pantryServiceProvider)
                        .updateFoodItem(updated);
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('Updated ${updated.name}.')),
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
