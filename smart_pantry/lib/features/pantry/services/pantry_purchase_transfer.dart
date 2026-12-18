import 'package:cloud_firestore/cloud_firestore.dart';

import '../../../models/food_item.dart';
import '../../../providers/shopping_providers.dart';
import '../../shopping/shopping_purchase_event.dart';
import '../purchase_to_pantry.dart';
import 'pantry_service.dart';

enum PantryPurchaseOutcome {
  /// The batch was created and the purchase event completed.
  added,

  /// The batch was already in the pantry. It was left as it is, including any
  /// edits, and the purchase event was completed.
  confirmed,

  /// The purchase was completed earlier. Nothing was written, even if the
  /// user has deleted the batch since.
  alreadyCompleted,

  /// The purchase is still open, its batch is missing, and the caller did not
  /// allow creating it. Nothing was written.
  needsReview,
}

class PantryPurchaseResult {
  const PantryPurchaseResult(this.outcome, {this.item});

  final PantryPurchaseOutcome outcome;

  /// The stored batch when [outcome] is added or confirmed. Null otherwise,
  /// and for a confirmed batch whose document cannot be read.
  final FoodItem? item;
}

/// Pantry's half of the durable purchase contract (docs/member4_shopping.md,
/// section 18).
///
/// The batch at `pantryItems/purchase_<purchaseId>` and the completion of
/// `shoppingPurchaseEvents/<purchaseId>` commit in one Firestore transaction.
/// An interrupted transfer therefore leaves the event open with no batch, and
/// calling [transfer] again with the same ID, after a restart or on another
/// device, adds the batch at most once.
class PantryPurchaseTransfer {
  const PantryPurchaseTransfer({
    required this._firestore,
    required this._pantry,
  });

  final FirebaseFirestore _firestore;
  final PantryService _pantry;

  /// Transfers or reconciles one recorded purchase.
  ///
  /// [purchases] is the controller of the active Shopping session. Keep it
  /// listened to until the returned future completes.
  ///
  /// Set [createIfMissing] only when the purchase is known not to have reached
  /// the pantry before: this client just recorded it, it was recorded after
  /// every older app version was retired, or the user confirmed it. Older
  /// versions added batches without completing the event, so an open event may
  /// belong to a batch that was added and then used up, and creating it would
  /// bring the food back. With false, an
  /// existing batch is still confirmed and completed.
  ///
  /// Throws a [PantryException] when the purchase has no event, its data is
  /// invalid or Firestore fails. Session errors from [purchases] are rethrown.
  /// Nothing is written when this throws, except that a lost acknowledgement
  /// can hide a commit; calling again with the same ID resolves that.
  Future<PantryPurchaseResult> transfer({
    required ShoppingMutationController purchases,
    required String purchaseId,
    required bool createIfMissing,
  }) async {
    try {
      final recorded = await purchases.getPurchase(purchaseId: purchaseId);
      if (recorded == null) {
        throw const PantryException(
          'This purchase has no transfer record. Check your pantry before '
          'adding the item.',
        );
      }
      if (recorded.status == ShoppingPurchaseStatus.completed) {
        return const PantryPurchaseResult(
          PantryPurchaseOutcome.alreadyCompleted,
        );
      }

      // Transactions cannot run queries, so find the earlier batch here.
      final previous = createIfMissing
          ? latestBatchOf(recorded.item.name, await _pantry.getFoodItems())
          : null;

      return await _firestore.runTransaction(
        (transaction) => stage(
          transaction: transaction,
          purchases: purchases,
          purchase: recorded,
          createIfMissing: createIfMissing,
          previous: previous,
        ),
      );
    } on FirebaseException catch (error) {
      throw PantryException.fromFirebase(error);
    } on FormatException catch (error) {
      throw PantryException(
        'This purchase record cannot be read.',
        cause: error,
      );
    }
  }

  /// Stages one purchase in the caller's [transaction], without starting or
  /// committing one. [transfer] is this in a transaction of its own.
  ///
  /// The batch and the completion of the event are staged together, so they
  /// commit or abort with everything else in [transaction]. Firestore needs
  /// all reads before any write: do the caller's own reads before this call
  /// and its writes after it, and stage one purchase per transaction. The
  /// transaction must come from the same Firestore instance as this object.
  ///
  /// [purchase] only identifies the event. Its status and contents are read
  /// again in the transaction, so a stale snapshot is safe. [previous] is the
  /// earlier batch to copy details from, usually [latestBatchOf]; it is read
  /// again too. See [transfer] for [purchases] and [createIfMissing].
  ///
  /// Errors are not converted to [PantryException]. Let them leave the
  /// transaction callback, so that nothing is written. The result is only
  /// final once the transaction has committed.
  Future<PantryPurchaseResult> stage({
    required Transaction transaction,
    required ShoppingMutationController purchases,
    required ShoppingPurchaseEvent purchase,
    required bool createIfMissing,
    FoodItem? previous,
  }) async {
    final batchId = PantryService.purchaseDocumentId(purchase.purchaseId);
    final items = _firestore
        .collection('users')
        .doc(purchase.uid)
        .collection('pantryItems');

    final batch = await transaction.get(items.doc(batchId));
    if (!batch.exists && !createIfMissing) {
      // Reported without staging anything. The event may have been completed
      // and its batch deleted since [purchase] was read.
      return const PantryPurchaseResult(PantryPurchaseOutcome.needsReview);
    }
    final source = batch.exists || previous == null
        ? null
        : await transaction.get(items.doc(previous.id));

    // The last read. It also stages completion, so anything that throws below
    // aborts both writes.
    final event = await purchases.stagePurchaseCompletion(
      transaction: transaction,
      purchaseId: purchase.purchaseId,
    );
    if (event == null) {
      return const PantryPurchaseResult(PantryPurchaseOutcome.alreadyCompleted);
    }
    if (batch.exists) {
      return PantryPurchaseResult(
        PantryPurchaseOutcome.confirmed,
        item: _read(batchId, batch),
      );
    }

    final current = source == null ? null : _read(previous!.id, source);
    final item = pantryItemForPurchase(
      event.item,
      pantry: [?current],
      // Shelf life counts from the purchase, not from the recovery.
      now: event.createdAt.toLocal(),
    ).copyWith(id: batchId);
    transaction.set(items.doc(batchId), PantryService.payloadFor(item));
    return PantryPurchaseResult(PantryPurchaseOutcome.added, item: item);
  }

  static FoodItem? _read(
    String id,
    DocumentSnapshot<Map<String, dynamic>> document,
  ) {
    final data = document.data();
    return data == null
        ? null
        : PantryService.readDocument(PantryDocument(id: id, data: data));
  }
}
