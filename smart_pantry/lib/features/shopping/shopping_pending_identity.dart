import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../../models/food_item.dart';
import '../../models/shopping_item.dart';

/// Only pending items reserve a name/unit pair. JSON preserves the boundary
/// between the two normalized strings even when they contain delimiters.
class ShoppingPendingIdentity {
  ShoppingPendingIdentity(String name, String unit)
    : normalizedName = normalizeName(name),
      normalizedUnit = normalizeShoppingUnit(unit);

  final String normalizedName;
  final String normalizedUnit;

  late final String documentKey = sha256
      .convert(utf8.encode(jsonEncode([normalizedName, normalizedUnit])))
      .toString();

  bool matches(ShoppingItem item) =>
      !item.isPurchased &&
      normalizeName(item.name) == normalizedName &&
      normalizeShoppingUnit(item.unit) == normalizedUnit;
}
