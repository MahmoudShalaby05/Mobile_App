import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/shopping_item.dart';
import '../../providers/shopping_providers.dart';
import 'shopping_repository.dart';

class AddShoppingItemDialog extends StatefulWidget {
  final FutureOr<ShoppingItem?> Function(
    String name,
    double quantity,
    String unit,
  )
  onAdd;

  final ShoppingItem? existingItem;

  const AddShoppingItemDialog({
    super.key,
    required this.onAdd,
    this.existingItem,
  });

  @override
  State<AddShoppingItemDialog> createState() => _AddShoppingItemDialogState();
}

class _AddShoppingItemDialogState extends State<AddShoppingItemDialog> {
  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _nameController;
  late final TextEditingController _quantityController;

  late String _selectedUnit;

  ShoppingItem? _duplicateItem;
  String? _errorMessage;

  bool _isSaving = false;

  bool get _isEditing => widget.existingItem != null;

  @override
  void initState() {
    super.initState();

    _nameController = TextEditingController(
      text: widget.existingItem?.name ?? '',
    );

    _quantityController = TextEditingController(
      text: widget.existingItem?.quantity.toString() ?? '',
    );

    _selectedUnit = widget.existingItem?.unit ?? 'kg';
  }

  @override
  void dispose() {
    _nameController.dispose();
    _quantityController.dispose();

    super.dispose();
  }

  void _clearFeedback() {
    if (_duplicateItem == null && _errorMessage == null) {
      return;
    }

    setState(() {
      _duplicateItem = null;
      _errorMessage = null;
    });
  }

  Future<void> _submit() async {
    if (_isSaving) {
      return;
    }

    if (!_formKey.currentState!.validate()) {
      return;
    }

    setState(() {
      _isSaving = true;
      _duplicateItem = null;
      _errorMessage = null;
    });

    try {
      final duplicate = await widget.onAdd(
        _nameController.text.trim(),
        double.parse(_quantityController.text),
        _selectedUnit,
      );

      if (!mounted || ModalRoute.of(context)?.isCurrent != true) {
        return;
      }

      if (duplicate != null) {
        setState(() {
          _duplicateItem = duplicate;
        });

        return;
      }

      Navigator.of(context).pop();
    } catch (error) {
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) {
        return;
      }

      final String message;

      if (error is StaleShoppingItemException) {
        message =
            'This item has changed since you started editing. '
            'Cancel and reopen the item to see its latest details.';
      } else if (error is ShoppingItemNotFoundException) {
        message =
            'This shopping item no longer exists. '
            'Close the dialog to return to your list.';
      } else if (error is ShoppingSessionInactiveException) {
        message =
            'Your shopping session is no longer active. '
            'Close this dialog and sign in again if needed.';
      } else if (error is ShoppingItemAlreadyExistsException) {
        message =
            'This item may have already been saved. '
            'Close the dialog and check your shopping list.';
      } else {
        message = _isEditing
            ? 'Could not save your changes. Please try again.'
            : 'Could not add the item. Please try again.';
      }

      setState(() {
        _errorMessage = message;
      });
    } finally {
      if (mounted) {
        setState(() {
          _isSaving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_isSaving,
      child: AlertDialog(
        title: Text(_isEditing ? 'Edit Shopping Item' : 'Add Shopping Item'),

        content: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: _nameController,
                  enabled: !_isSaving,
                  decoration: const InputDecoration(labelText: 'Item Name'),
                  onChanged: (_) {
                    _clearFeedback();
                  },
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return 'Enter an item name';
                    }

                    return null;
                  },
                ),

                const SizedBox(height: 16),

                TextFormField(
                  controller: _quantityController,
                  enabled: !_isSaving,
                  decoration: const InputDecoration(labelText: 'Quantity'),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  onChanged: (_) {
                    _clearFeedback();
                  },
                  validator: (value) {
                    final quantity = double.tryParse(value ?? '');

                    if (quantity == null ||
                        !quantity.isFinite ||
                        quantity <= 0) {
                      return 'Enter a valid quantity';
                    }

                    return null;
                  },
                ),

                const SizedBox(height: 16),

                DropdownButtonFormField<String>(
                  initialValue: _selectedUnit,
                  decoration: const InputDecoration(labelText: 'Unit'),
                  items: [
                    const DropdownMenuItem(
                      value: 'kg',
                      child: Text('Kilograms'),
                    ),
                    const DropdownMenuItem(value: 'g', child: Text('Grams')),
                    const DropdownMenuItem(value: 'L', child: Text('Liters')),
                    const DropdownMenuItem(
                      value: 'ml',
                      child: Text('Milliliters'),
                    ),
                    const DropdownMenuItem(value: 'pcs', child: Text('Pieces')),

                    // Support other existing item units.
                    if (widget.existingItem != null &&
                        ![
                          'kg',
                          'g',
                          'L',
                          'ml',
                          'pcs',
                        ].contains(widget.existingItem!.unit))
                      DropdownMenuItem(
                        value: widget.existingItem!.unit,
                        child: Text(widget.existingItem!.unit),
                      ),
                  ],
                  onChanged: _isSaving
                      ? null
                      : (value) {
                          if (value != null) {
                            setState(() {
                              _selectedUnit = value;
                              _duplicateItem = null;
                              _errorMessage = null;
                            });
                          }
                        },
                ),

                if (_duplicateItem != null) ...[
                  const SizedBox(height: 16),

                  Text(
                    '${_duplicateItem!.name} is already '
                    'in your shopping list '
                    '(${_duplicateItem!.quantity} '
                    '${_duplicateItem!.unit}).',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],

                if (_errorMessage != null) ...[
                  const SizedBox(height: 16),

                  Text(
                    _errorMessage!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),

        actions: [
          TextButton(
            onPressed: _isSaving
                ? null
                : () {
                    Navigator.of(context).pop();
                  },
            child: const Text('Cancel'),
          ),

          FilledButton(
            onPressed: _isSaving ? null : _submit,
            child: _isSaving
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(_isEditing ? 'Save' : 'Add'),
          ),
        ],
      ),
    );
  }
}
