import '../../models/shopping_item.dart';

class ShoppingItemFirestore {
  static Map<String, dynamic> toFirestore(ShoppingItem item) {
    return {
      'name': _validateString(item.name, 'name'),
      'quantity': _validateQuantity(item.quantity),
      'unit': _validateString(item.unit, 'unit'),
      'isPurchased': item.isPurchased,
      if (item.isPurchased && item.purchaseId != null)
        'purchaseId': _validateString(item.purchaseId, 'purchase ID'),
    };
  }

  /// Converts Firestore document data into a ShoppingItem.
  ///
  /// The documentId must come from a Firestore document snapshot.
  /// Caller-supplied IDs must be validated by the repository
  /// before constructing Firestore document references.
  static ShoppingItem fromFirestore(
    String documentId,
    Map<String, dynamic> data,
  ) {
    _validateDocumentId(documentId);

    final isPurchased = _validatePurchaseState(data['isPurchased']);

    return ShoppingItem(
      documentId,
      _validateString(data['name'], 'name'),
      _validateQuantity(data['quantity']),
      _validateString(data['unit'], 'unit'),
      isPurchased: isPurchased,
      purchaseId: isPurchased ? _readPurchaseId(data['purchaseId']) : null,
    );
  }

  /// Items purchased before purchase IDs existed have none, so a missing or
  /// unusable ID is read as absent rather than hiding the item.
  static String? _readPurchaseId(dynamic value) {
    if (value is! String || value.trim().isEmpty || value.contains('/')) {
      return null;
    }

    return value;
  }

  static void _validateDocumentId(String documentId) {
    if (documentId.trim().isEmpty) {
      throw const FormatException('Shopping item document ID cannot be empty.');
    }
  }

  static String _validateString(dynamic value, String fieldName) {
    if (value is! String || value.trim().isEmpty) {
      throw FormatException(
        'Shopping item $fieldName must be a nonempty string.',
      );
    }

    return value;
  }

  static double _validateQuantity(dynamic value) {
    if (value is! num) {
      throw const FormatException('Shopping item quantity must be a number.');
    }

    final quantity = value.toDouble();

    if (!quantity.isFinite || quantity <= 0) {
      throw const FormatException(
        'Shopping item quantity must be finite and greater than zero.',
      );
    }

    return quantity;
  }

  static bool _validatePurchaseState(dynamic value) {
    if (value is! bool) {
      throw const FormatException(
        'Shopping item purchase state must be a boolean.',
      );
    }

    return value;
  }
}
