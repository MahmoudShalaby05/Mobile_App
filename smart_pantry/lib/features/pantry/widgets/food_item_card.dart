import 'package:flutter/material.dart';

import '../../../models/food_item.dart';
import '../../../theme/pantry_theme.dart';

class FoodItemCard extends StatelessWidget {
  const FoodItemCard({
    required this.item,
    this.onEdit,
    this.onDelete,
    this.deleting = false,
    super.key,
  });

  final FoodItem item;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  /// True while a delete request for this item is running. The delete action
  /// is replaced by a progress indicator so it cannot be sent twice.
  final bool deleting;

  @override
  Widget build(BuildContext context) {
    final days = item.daysRemaining;
    final status = switch (days) {
      < 0 => 'Expired',
      0 => 'Expires today',
      1 => 'Expires tomorrow',
      _ => 'Expires in $days days',
    };
    return Card(
      color: Colors.white,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
        child: ListTile(
          leading: CircleAvatar(
            backgroundColor: lime,
            foregroundColor: pine,
            child: const Icon(Icons.inventory_2_outlined),
          ),
          title: Text(
            item.name,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          subtitle: Text(
            '${quantityLabel(item.quantity)} ${item.unit} · ${item.category}\n'
            '${item.storageLocation} · ${formatFoodDate(item.expirationDate)}\n'
            '$status',
          ),
          isThreeLine: true,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (onEdit != null)
                IconButton(
                  tooltip: 'Edit ${item.name}',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: deleting ? null : onEdit,
                ),
              if (deleting)
                Tooltip(
                  message: 'Deleting ${item.name}',
                  child: const Padding(
                    padding: EdgeInsets.all(12),
                    child: SizedBox.square(
                      dimension: 24,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                )
              else if (onDelete != null)
                IconButton(
                  tooltip: 'Delete ${item.name}',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: onDelete,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
