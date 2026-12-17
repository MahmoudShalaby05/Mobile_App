class ShoppingItem {
  const ShoppingItem(
    this.id,
    this.name,
    this.quantity,
    this.unit, {
    this.isPurchased = false,
    this.purchaseId,
  });

  final String id;
  final String name;
  final double quantity;
  final String unit;
  final bool isPurchased;

  /// Identifies the purchase event that checked this item off, set by the
  /// shopping repository when the item is marked purchased and cleared when it
  /// is unchecked. It stays the same when that purchase's pantry transfer is
  /// retried, and is new each time the item is checked off again, so Pantry
  /// can use it to add each purchase at most once. Null while unpurchased and
  /// for items that are not saved to Firestore.
  final String? purchaseId;

  ShoppingItem toggle() =>
      ShoppingItem(id, name, quantity, unit, isPurchased: !isPurchased);
  ShoppingItem copyWith({
    String? name,
    double? quantity,
    String? unit,
    bool? isPurchased,
    String? purchaseId,
  }) {
    final purchased = isPurchased ?? this.isPurchased;
    return ShoppingItem(
      id,
      name ?? this.name,
      quantity ?? this.quantity,
      unit ?? this.unit,
      isPurchased: purchased,
      // An unpurchased item has no purchase event.
      purchaseId: purchased ? purchaseId ?? this.purchaseId : null,
    );
  }
}

String normalizeShoppingUnit(String unit) {
  final normalized = unit.trim().toLowerCase();

  switch (normalized) {
    case 'g':
    case 'gram':
    case 'grams':
      return 'g';

    case 'kg':
    case 'kilogram':
    case 'kilograms':
      return 'kg';

    case 'ml':
    case 'milliliter':
    case 'milliliters':
      return 'ml';

    case 'l':
    case 'liter':
    case 'liters':
      return 'l';

    case 'pcs':
    case 'piece':
    case 'pieces':
      return 'pieces';

    default:
      return normalized;
  }
}
