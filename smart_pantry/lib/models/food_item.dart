import 'package:cloud_firestore/cloud_firestore.dart';

/// Shared pantry item contract used by Members 2–5.
///
/// Canonical field names (do not rename):
/// - [id], [name], [quantity], [unit], [category], [location], [expirationDate]
///
/// Member 2 additions (optional so existing call sites stay valid):
/// - [dateAdded], [notes]
///
/// [storageLocation] is an alias of [location]. Firestore documents store
/// `location` and also accept `storageLocation` when reading.
class FoodItem {
  const FoodItem({
    required this.id,
    required this.name,
    required this.quantity,
    required this.unit,
    required this.category,
    required this.location,
    required this.expirationDate,
    this.dateAdded,
    this.notes,
  });

  final String id;
  final String name;
  final double quantity;
  final String unit;
  final String category;

  /// Storage place (Refrigerator, Freezer, Pantry/Cupboard, Fridge, …).
  final String location;
  final DateTime expirationDate;

  /// Set when the item is saved to Firestore. Null for legacy in-memory items.
  final DateTime? dateAdded;
  final String? notes;

  /// Assignment / Member 2 name for [location].
  String get storageLocation => location;

  int get daysRemaining {
    final now = DateTime.now();
    return DateTime.utc(
      expirationDate.year,
      expirationDate.month,
      expirationDate.day,
    ).difference(DateTime.utc(now.year, now.month, now.day)).inDays;
  }

  bool get isExpiringSoon => daysRemaining >= 0 && daysRemaining <= 3;

  FoodItem copyWith({
    String? id,
    String? name,
    double? quantity,
    String? unit,
    String? category,
    String? location,
    String? storageLocation,
    DateTime? expirationDate,
    DateTime? dateAdded,
    String? notes,
    bool clearNotes = false,
  }) {
    return FoodItem(
      id: id ?? this.id,
      name: name ?? this.name,
      quantity: quantity ?? this.quantity,
      unit: unit ?? this.unit,
      category: category ?? this.category,
      location: storageLocation ?? location ?? this.location,
      expirationDate: expirationDate ?? this.expirationDate,
      dateAdded: dateAdded ?? this.dateAdded,
      notes: clearNotes ? null : (notes ?? this.notes),
    );
  }

  /// Builds a [FoodItem] from a Firestore document map.
  ///
  /// [id] is the document ID. Dates may be [Timestamp], [DateTime], or ISO-8601
  /// strings.
  factory FoodItem.fromMap(Map<String, dynamic> map, {required String id}) {
    if (id.trim().isEmpty) {
      throw const FormatException('Food item is missing an id.');
    }

    final name = _requiredString(map, 'name');
    final quantity = _requiredQuantity(map['quantity']);
    final unit = _requiredString(map, 'unit');
    final category = _requiredString(map, 'category');
    final location = _locationFrom(map);
    final expirationDate = _requiredDate(map, 'expirationDate');
    final dateAdded = _optionalDate(map, 'dateAdded');
    final notes = _optionalNotes(map['notes']);

    return FoodItem(
      id: id,
      name: name,
      quantity: quantity,
      unit: unit,
      category: category,
      location: location,
      expirationDate: expirationDate,
      dateAdded: dateAdded,
      notes: notes,
    );
  }

  /// Firestore payload. Document ID is stored separately from this map.
  Map<String, dynamic> toMap() {
    if (name.trim().isEmpty) {
      throw const FormatException('Food name is required.');
    }
    if (!quantity.isFinite || quantity <= 0) {
      throw const FormatException('Quantity must be greater than zero.');
    }
    if (unit.trim().isEmpty) {
      throw const FormatException('Unit is required.');
    }
    if (category.trim().isEmpty) {
      throw const FormatException('Category is required.');
    }
    if (location.trim().isEmpty) {
      throw const FormatException('Storage location is required.');
    }

    return {
      'name': name.trim(),
      'quantity': quantity,
      'unit': unit.trim(),
      'category': category.trim(),
      'location': location.trim(),
      'expirationDate': Timestamp.fromDate(expirationDate),
      if (dateAdded != null) 'dateAdded': Timestamp.fromDate(dateAdded!),
      if (notes != null && notes!.trim().isNotEmpty) 'notes': notes!.trim(),
    };
  }

  static String _requiredString(Map<String, dynamic> map, String field) {
    final value = map[field];
    if (value is! String || value.trim().isEmpty) {
      throw FormatException('Food item is missing $field.');
    }
    return value.trim();
  }

  static String _locationFrom(Map<String, dynamic> map) {
    final location = map['location'];
    if (location is String && location.trim().isNotEmpty) {
      return location.trim();
    }
    final storageLocation = map['storageLocation'];
    if (storageLocation is String && storageLocation.trim().isNotEmpty) {
      return storageLocation.trim();
    }
    throw const FormatException('Food item is missing location.');
  }

  static double _requiredQuantity(dynamic value) {
    if (value is int) {
      if (value <= 0) {
        throw const FormatException('Quantity must be greater than zero.');
      }
      return value.toDouble();
    }
    if (value is double && value.isFinite && value > 0) {
      return value;
    }
    throw const FormatException('Quantity must be a number greater than zero.');
  }

  static DateTime _requiredDate(Map<String, dynamic> map, String field) {
    final parsed = _parseDate(map[field]);
    if (parsed == null) {
      throw FormatException('Food item is missing $field.');
    }
    return parsed;
  }

  static DateTime? _optionalDate(Map<String, dynamic> map, String field) {
    if (!map.containsKey(field) || map[field] == null) return null;
    final parsed = _parseDate(map[field]);
    if (parsed == null) {
      throw FormatException('Food item has an invalid $field.');
    }
    return parsed;
  }

  static DateTime? _parseDate(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    if (value is String) return DateTime.tryParse(value);
    return null;
  }

  static String? _optionalNotes(dynamic value) {
    if (value == null) return null;
    if (value is! String) {
      throw const FormatException('Notes must be text.');
    }
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }
}

String quantityLabel(double quantity) =>
    quantity.toStringAsFixed(quantity == quantity.roundToDouble() ? 0 : 2);

String normalizeName(String name) =>
    name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

String formatFoodDate(DateTime date) {
  final month = date.month.toString().padLeft(2, '0');
  final day = date.day.toString().padLeft(2, '0');
  return '${date.year}-$month-$day';
}
