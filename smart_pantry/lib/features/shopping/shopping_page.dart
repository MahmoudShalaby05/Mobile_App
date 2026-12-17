import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/food_item.dart';
import '../../models/shopping_item.dart';
import '../../widgets/pantry_widgets.dart';
import 'add_shopping_item_dialog.dart';
import 'shopping_stock.dart';

typedef ShoppingAddCallback = FutureOr<ShoppingItem?> Function(
  String name,
  double quantity,
  String unit,
);

class ShoppingPage extends StatefulWidget {
  const ShoppingPage({
    required this.items,
    required List<FoodItem> pantry,
    required this.toggle,
    required this.onAddItem,
    required this.onEditItem,
    required this.onDeleteItem,
    this.createAddCallback,
    super.key,
  }) : _legacyPantry = pantry,
       _stock = null;

  const ShoppingPage.withStock({
    required this.items,
    required ShoppingStock this._stock,
    required this.toggle,
    required this.onAddItem,
    required this.onEditItem,
    required this.onDeleteItem,
    this.createAddCallback,
    super.key,
  }) : _legacyPantry = null;

  final List<ShoppingItem> items;

  final List<FoodItem>? _legacyPantry;
  final ShoppingStock? _stock;

  ShoppingStock get stock => _stock ?? ShoppingStock.known(_legacyPantry!);

  List<FoodItem> get pantry {
    final currentStock = _stock;

    if (currentStock is ShoppingStockKnown) {
      return currentStock.pantry;
    }

    return _legacyPantry ?? const <FoodItem>[];
  }

  final FutureOr<ShoppingItem?> Function(ShoppingItem item) toggle;

  final ShoppingAddCallback onAddItem;

  /// Optionally creates a separate callback for each Add Item dialog.
  final ShoppingAddCallback Function()? createAddCallback;

  final FutureOr<ShoppingItem?> Function(
    ShoppingItem item,
    String name,
    double quantity,
    String unit,
  )
  onEditItem;

  final FutureOr<void> Function(ShoppingItem item) onDeleteItem;

  @override
  State<ShoppingPage> createState() => _ShoppingPageState();
}

class _ShoppingPageState extends State<ShoppingPage> {
  bool _isBusy = false;

  DialogRoute<void>? _activeDialogRoute;

  /// Opens a dialog owned by this Shopping Page.
  Future<void> _showOwnedDialog({
    required WidgetBuilder builder,
    bool barrierDismissible = false,
  }) async {
    if (!mounted) {
      return;
    }

    final navigator = Navigator.of(context, rootNavigator: true);

    final route = DialogRoute<void>(
      context: context,
      builder: builder,
      barrierDismissible: barrierDismissible,
      themes: InheritedTheme.capture(from: context, to: navigator.context),
    );

    _activeDialogRoute = route;

    try {
      await navigator.push(route);
    } finally {
      if (identical(_activeDialogRoute, route)) {
        _activeDialogRoute = null;
      }
    }
  }

  @override
  void dispose() {
    final route = _activeDialogRoute;
    _activeDialogRoute = null;

    if (route != null) {
      final navigator = route.navigator;

      // Remove only the dialog owned by this page.
      // Wait until the current widget update has finished.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (navigator != null &&
            navigator.mounted &&
            identical(route.navigator, navigator) &&
            route.isActive) {
          navigator.removeRoute(route);
        }
      });
    }

    super.dispose();
  }

  Future<void> _openAddDialog() async {
    if (_isBusy) {
      return;
    }

    setState(() {
      _isBusy = true;
    });

    try {
      final onAdd = widget.createAddCallback?.call() ?? widget.onAddItem;

      await _showOwnedDialog(
        builder: (context) {
          return AddShoppingItemDialog(onAdd: onAdd);
        },
      );
    } catch (_) {
      if (mounted) {
        _showOperationError(
          'Could not open the Add Item dialog. '
          'Please try again.',
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isBusy = false;
        });
      }
    }
  }

  Future<void> _openEditDialog(ShoppingItem item) async {
    if (_isBusy) {
      return;
    }

    setState(() {
      _isBusy = true;
    });

    final onEdit = widget.onEditItem;

    try {
      await _showOwnedDialog(
        builder: (context) {
          return AddShoppingItemDialog(
            existingItem: item,
            onAdd: (name, quantity, unit) {
              return onEdit(item, name, quantity, unit);
            },
          );
        },
      );
    } finally {
      if (mounted) {
        setState(() {
          _isBusy = false;
        });
      }
    }
  }

  Future<void> _toggleItem(ShoppingItem item) async {
    if (_isBusy) {
      return;
    }

    setState(() {
      _isBusy = true;
    });

    try {
      final duplicate = await widget.toggle(item);

      if (!mounted) {
        return;
      }

      if (duplicate != null) {
        await _showDuplicateWarning(duplicate);
      }
    } catch (_) {
      if (!mounted) {
        return;
      }

      _showOperationError(
        'Could not update the shopping item. '
        'Please try again.',
      );
    } finally {
      if (mounted) {
        setState(() {
          _isBusy = false;
        });
      }
    }
  }

  Future<void> _confirmDelete(ShoppingItem item) async {
    if (_isBusy) {
      return;
    }

    setState(() {
      _isBusy = true;
    });

    final onDelete = widget.onDeleteItem;

    try {
      await _showOwnedDialog(
        builder: (context) {
          return _DeleteShoppingItemDialog(
            item: item,
            onDelete: () => onDelete(item),
          );
        },
      );
    } finally {
      if (mounted) {
        setState(() {
          _isBusy = false;
        });
      }
    }
  }

  void _showOperationError(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _showDuplicateWarning(ShoppingItem duplicate) {
    return _showOwnedDialog(
      barrierDismissible: true,
      builder: (context) {
        return AlertDialog(
          title: const Text('Cannot Uncheck Item'),
          content: Text(
            '${duplicate.name} is already in your shopping list '
            'as an unpurchased item '
            '(${duplicate.quantity} ${duplicate.unit}).',
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(context);
              },
              child: const Text('OK'),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final stock = widget.stock;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const PageHeading('Shopping list', 'Check off groceries as you shop.'),

        if (stock is ShoppingStockLoading) ...[
          const SizedBox(height: 8),
          Text(
            'Checking pantry stock…',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],

        if (stock is ShoppingStockUnavailable) ...[
          const SizedBox(height: 8),
          Text(
            'Pantry stock is unavailable. '
            'You can still manage your shopping list.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],

        const SizedBox(height: 12),

        FilledButton.icon(
          onPressed: _isBusy ? null : _openAddDialog,
          icon: const Icon(Icons.add),
          label: const Text('Add Item'),
        ),

        const SizedBox(height: 12),

        if (widget.items.isEmpty) const Text('Your shopping list is empty.'),

        for (final item in widget.items)
          Card(
            key: ValueKey(item.id),
            color: Colors.white,
            elevation: 0,
            child: Row(
              children: [
                Expanded(
                  child: CheckboxListTile(
                    value: item.isPurchased,
                    onChanged: _isBusy ? null : (_) => _toggleItem(item),
                    title: Text(item.name),
                    subtitle: Text(
                      shoppingItemDetails(item: item, stock: stock),
                    ),
                  ),
                ),

                IconButton(
                  tooltip: 'Edit Item',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: _isBusy ? null : () => _openEditDialog(item),
                ),

                IconButton(
                  tooltip: 'Delete Item',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: _isBusy ? null : () => _confirmDelete(item),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _DeleteShoppingItemDialog extends StatefulWidget {
  const _DeleteShoppingItemDialog({required this.item, required this.onDelete});

  final ShoppingItem item;
  final FutureOr<void> Function() onDelete;

  @override
  State<_DeleteShoppingItemDialog> createState() =>
      _DeleteShoppingItemDialogState();
}

class _DeleteShoppingItemDialogState extends State<_DeleteShoppingItemDialog> {
  bool _isDeleting = false;
  String? _errorMessage;

  Future<void> _delete() async {
    if (_isDeleting) {
      return;
    }

    setState(() {
      _isDeleting = true;
      _errorMessage = null;
    });

    try {
      await widget.onDelete();

      if (!mounted || ModalRoute.of(context)?.isCurrent != true) {
        return;
      }

      Navigator.of(context).pop();
    } catch (_) {
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) {
        return;
      }

      setState(() {
        _errorMessage =
            'Could not delete the shopping item. '
            'Please try again.';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isDeleting = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_isDeleting,
      child: AlertDialog(
        title: const Text('Delete Shopping Item'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Are you sure you want to delete '
              '${widget.item.name}?',
            ),

            if (_errorMessage != null) ...[
              const SizedBox(height: 16),

              Text(
                _errorMessage!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ],
        ),

        actions: [
          TextButton(
            onPressed: _isDeleting
                ? null
                : () {
                    Navigator.of(context).pop();
                  },
            child: const Text('Cancel'),
          ),

          FilledButton(
            onPressed: _isDeleting ? null : _delete,
            child: _isDeleting
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Delete'),
          ),
        ],
      ),
    );
  }
}
