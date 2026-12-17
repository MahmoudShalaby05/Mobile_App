import 'package:flutter/material.dart';

import '../../../models/food_item.dart';
import '../food_item_validators.dart';
import '../pantry_options.dart';

class FoodItemForm extends StatefulWidget {
  const FoodItemForm({
    required this.onSubmit,
    this.initial,
    this.submitLabel = 'Save',
    super.key,
  });

  final FoodItem? initial;

  /// Persists the item. Throw to signal failure: the form then re-enables so
  /// the user can retry. The caller is responsible for showing feedback.
  final Future<void> Function(FoodItem item) onSubmit;
  final String submitLabel;

  @override
  State<FoodItemForm> createState() => _FoodItemFormState();
}

class _FoodItemFormState extends State<FoodItemForm> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _quantity;
  late final TextEditingController _notes;
  late String _unit;
  late String _category;
  late String _location;
  DateTime? _expirationDate;
  bool _saving = false;
  String? _expirationError;

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    final quantity = initial?.quantity;
    _name = TextEditingController(text: initial?.name ?? '');
    _quantity = TextEditingController(
      // Keep every decimal: saving must not round the stored quantity.
      text: switch (quantity) {
        null => '',
        final value when value == value.roundToDouble() => quantityLabel(value),
        final value => '$value',
      },
    );
    _notes = TextEditingController(text: initial?.notes ?? '');
    _unit = initial?.unit ?? pantryUnits.first;
    _category = initial?.category ?? pantryCategories.first;
    _location = initial?.storageLocation ?? pantryStorageLocations.first;
    _expirationDate = initial?.expirationDate;
  }

  @override
  void dispose() {
    _name.dispose();
    _quantity.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _expirationError = validateExpirationDate(_expirationDate));
    if (!_formKey.currentState!.validate() || _expirationError != null) {
      return;
    }

    setState(() => _saving = true);
    final item = FoodItem(
      id: widget.initial?.id ?? '',
      name: _name.text.trim(),
      quantity: double.parse(_quantity.text.trim()),
      unit: _unit,
      category: _category,
      location: _location,
      expirationDate: _expirationDate!,
      dateAdded: widget.initial?.dateAdded ?? DateTime.now(),
      notes: _notes.text.trim().isEmpty ? null : _notes.text.trim(),
    );

    try {
      await widget.onSubmit(item);
    } catch (_) {
      // The failure was already reported by onSubmit; allow another attempt.
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final initial = _expirationDate ?? now;
    // Keep an existing (possibly long-expired or far-future) date selectable.
    var firstDate = DateTime(now.year - 1);
    var lastDate = DateTime(now.year + 10);
    if (initial.isBefore(firstDate)) firstDate = initial;
    if (initial.isAfter(lastDate)) lastDate = initial;
    final selected = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: firstDate,
      lastDate: lastDate,
    );
    if (selected != null) {
      setState(() {
        _expirationDate = selected;
        _expirationError = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextFormField(
            controller: _name,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(labelText: 'Food name'),
            validator: validateFoodName,
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _quantity,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Quantity'),
            validator: validateQuantity,
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: _unit,
            decoration: const InputDecoration(labelText: 'Unit'),
            items: [
              for (final unit in dropdownValues(pantryUnits, _unit))
                DropdownMenuItem(value: unit, child: _OptionLabel(unit)),
            ],
            onChanged: _saving
                ? null
                : (value) {
                    if (value != null) setState(() => _unit = value);
                  },
            validator: (value) => validateRequiredSelection(value, 'unit'),
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: _category,
            decoration: const InputDecoration(labelText: 'Category'),
            items: [
              for (final category in dropdownValues(
                pantryCategories,
                _category,
              ))
                DropdownMenuItem(
                  value: category,
                  child: _OptionLabel(category),
                ),
            ],
            onChanged: _saving
                ? null
                : (value) {
                    if (value != null) setState(() => _category = value);
                  },
            validator: (value) => validateRequiredSelection(value, 'category'),
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: _location,
            decoration: const InputDecoration(labelText: 'Storage location'),
            items: [
              for (final location in dropdownValues(
                pantryStorageLocations,
                _location,
              ))
                DropdownMenuItem(
                  value: location,
                  child: _OptionLabel(location),
                ),
            ],
            onChanged: _saving
                ? null
                : (value) {
                    if (value != null) setState(() => _location = value);
                  },
            validator: (value) =>
                validateRequiredSelection(value, 'storage location'),
          ),
          const SizedBox(height: 16),
          InputDecorator(
            decoration: InputDecoration(
              labelText: 'Expiration date',
              errorText: _expirationError,
            ),
            // Wraps the button under the date when both do not fit on one
            // line (narrow screens, large text).
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                Text(
                  _expirationDate == null
                      ? 'No date selected'
                      : formatFoodDate(_expirationDate!),
                ),
                TextButton(
                  onPressed: _saving ? null : _pickDate,
                  child: const Text('Choose date'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _notes,
            minLines: 2,
            maxLines: 4,
            decoration: const InputDecoration(labelText: 'Notes (optional)'),
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: Text(_saving ? 'Saving…' : widget.submitLabel),
          ),
        ],
      ),
    );
  }
}

/// A dropdown option that stays on one line, ellipsized when the field is
/// narrower than the label.
class _OptionLabel extends StatelessWidget {
  const _OptionLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => Text(
    label,
    maxLines: 1,
    softWrap: false,
    overflow: TextOverflow.ellipsis,
  );
}
