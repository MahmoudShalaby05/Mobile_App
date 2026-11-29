String? validateFoodName(String? value) {
  if (value == null || value.trim().isEmpty) {
    return 'Enter a food name';
  }
  return null;
}

String? validateQuantity(String? value) {
  final quantity = double.tryParse(value?.trim() ?? '');
  if (quantity == null || !quantity.isFinite || quantity <= 0) {
    return 'Enter a quantity greater than zero';
  }
  return null;
}

String? validateRequiredSelection(String? value, String label) {
  if (value == null || value.trim().isEmpty) {
    return 'Select a $label';
  }
  return null;
}

String? validateExpirationDate(DateTime? value) {
  if (value == null) {
    return 'Choose an expiration date';
  }
  return null;
}
