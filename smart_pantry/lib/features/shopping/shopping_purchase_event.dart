import 'package:cloud_firestore/cloud_firestore.dart';

import '../../models/shopping_item.dart';
import 'shopping_item_firestore.dart';

enum ShoppingPurchaseStatus { pending, retryableFailure, completed }

/// Only these codes may be persisted. Never store exception messages.
enum ShoppingPurchaseFailure { unavailable, timeout, interrupted }

/// A committed purchase snapshot, independent of subsequent Shopping edits.
/// The authenticated path supplies the UID and the stable purchase ID.
final class ShoppingPurchaseEvent {
  static const int schemaVersion = 1;

  const ShoppingPurchaseEvent._({
    required this.uid,
    required this.purchaseId,
    required this.item,
    required this.createdAt,
    required this.status,
    required this.failure,
    required this.completedAt,
    required this.pantryItemId,
  });

  final String uid;
  final String purchaseId;
  final ShoppingItem item;
  final DateTime createdAt;
  final ShoppingPurchaseStatus status;
  final ShoppingPurchaseFailure? failure;
  final DateTime? completedAt;
  final String? pantryItemId;

  static Map<String, dynamic> pendingData(ShoppingItem item) {
    final fields = ShoppingItemFirestore.toFirestore(item);
    return {
      'schemaVersion': schemaVersion,
      'shoppingItemId': item.id,
      'name': fields['name'],
      'quantity': fields['quantity'],
      'unit': fields['unit'],
      'createdAt': FieldValue.serverTimestamp(),
      'status': ShoppingPurchaseStatus.pending.name,
    };
  }

  factory ShoppingPurchaseEvent.fromFirestore({
    required String uid,
    required String purchaseId,
    required Map<String, dynamic> data,
  }) {
    final id = data['shoppingItemId'];
    final created = data['createdAt'];
    final completed = data['completedAt'];
    final batch = data['pantryItemId'];
    final status = ShoppingPurchaseStatus.values
        .where((value) => value.name == data['status'])
        .firstOrNull;
    final failure = ShoppingPurchaseFailure.values
        .where((value) => value.name == data['lastErrorCode'])
        .firstOrNull;
    if (data['schemaVersion'] is! int ||
        data['schemaVersion'] != schemaVersion ||
        id is! String ||
        [uid, purchaseId, id].any(
          (s) => s.trim().isEmpty || s.contains('/') || s == '.' || s == '..',
        ) ||
        created is! Timestamp ||
        status == null ||
        (status == ShoppingPurchaseStatus.retryableFailure
            ? failure == null
            : data.containsKey('lastErrorCode')) ||
        (status == ShoppingPurchaseStatus.completed
            ? completed is! Timestamp || batch != 'purchase_$purchaseId'
            : data.containsKey('completedAt') ||
                  data.containsKey('pantryItemId'))) {
      throw const FormatException('Invalid Shopping purchase event.');
    }
    return ShoppingPurchaseEvent._(
      uid: uid,
      purchaseId: purchaseId,
      item: ShoppingItemFirestore.fromFirestore(id, {
        ...data,
        'isPurchased': true,
        'purchaseId': purchaseId,
      }),
      createdAt: created.toDate().toUtc(),
      status: status,
      failure: failure,
      completedAt: (completed as Timestamp?)?.toDate().toUtc(),
      pantryItemId: batch as String?,
    );
  }
}
