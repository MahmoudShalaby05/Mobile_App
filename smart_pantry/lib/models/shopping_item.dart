class ShoppingItem {
  const ShoppingItem(
    this.id,
    this.name,
    this.quantity,
    this.unit, {
    this.isPurchased = false,
  });

  final String id;
  final String name;
  final double quantity;
  final String unit;
  final bool isPurchased;

  ShoppingItem toggle() =>
      ShoppingItem(id, name, quantity, unit, isPurchased: !isPurchased);
  ShoppingItem copyWith({
    String? name,
    double? quantity,
    String? unit,
    bool? isPurchased,
  }) {
    return ShoppingItem(
      id,
      name ?? this.name,
      quantity ?? this.quantity,
      unit ?? this.unit,
      isPurchased: isPurchased ?? this.isPurchased,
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
