import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_pantry/features/pantry/pantry.dart';
import 'package:smart_pantry/features/shopping/shopping_purchase_event.dart';
import 'package:smart_pantry/features/shopping/shopping_repository.dart';
import 'package:smart_pantry/models/shopping_item.dart';
import 'package:smart_pantry/providers/shopping_providers.dart';

import 'fake_transaction_firestore.dart';
import 'pantry_test_harness.dart';

/// Adapts older shell widget fixtures to the durable purchase API. The
/// dedicated recovery suite uses the real transfer and repository instead.
class FakeShellPurchaseRepository extends Fake implements ShoppingRepository {
  final _purchases = <(String, String), ShoppingPurchaseEvent>{};

  void recordCheckOff(String uid, ShoppingItem item) {
    final id = item.purchaseId;
    if (id == null) return;
    _purchases.putIfAbsent(
      (uid, id),
      () => ShoppingPurchaseEvent.fromFirestore(
        uid: uid,
        purchaseId: id,
        data: {
          ...ShoppingPurchaseEvent.pendingData(item),
          'createdAt': Timestamp.now(),
        },
      ),
    );
  }

  void markCompleted(ShoppingPurchaseEvent event) {
    _purchases[(
      event.uid,
      event.purchaseId,
    )] = ShoppingPurchaseEvent.fromFirestore(
      uid: event.uid,
      purchaseId: event.purchaseId,
      data: {
        ...ShoppingPurchaseEvent.pendingData(event.item),
        'createdAt': Timestamp.fromDate(event.createdAt),
        'completedAt': Timestamp.now(),
        'status': 'completed',
        'pantryItemId': PantryService.purchaseDocumentId(event.purchaseId),
      },
    );
  }

  @override
  Stream<List<ShoppingPurchaseEvent>> watchPendingPurchases({
    required String uid,
    required void Function() requireActiveSession,
  }) async* {
    requireActiveSession();
    yield const [];
  }

  @override
  Future<ShoppingPurchaseEvent?> getPurchase({
    required String uid,
    required String purchaseId,
    required void Function() requireActiveSession,
  }) async {
    requireActiveSession();
    return _purchases[(uid, purchaseId)];
  }
}

class FakeShellPurchaseTransfer extends PantryPurchaseTransfer {
  FakeShellPurchaseTransfer({
    required PantryService service,
    required this.store,
    required this.shopping,
  }) : _service = service,
       super(firestore: FakeTransactionFirestore(), pantry: service);

  final PantryService _service;
  final MemoryPantryDocumentStore store;
  final FakeShellPurchaseRepository shopping;

  @override
  Future<PantryPurchaseResult> transfer({
    required ShoppingMutationController purchases,
    required String purchaseId,
    required bool createIfMissing,
  }) async {
    final event = await purchases.getPurchase(purchaseId: purchaseId);
    if (event == null) throw const PantryException('Missing purchase.');
    if (event.status == ShoppingPurchaseStatus.completed) {
      return const PantryPurchaseResult(PantryPurchaseOutcome.alreadyCompleted);
    }
    final id = PantryService.purchaseDocumentId(purchaseId);
    final existing = store
        .documentsFor(event.uid)
        .where((batch) => batch.id == id)
        .firstOrNull;
    if (existing != null) {
      shopping.markCompleted(event);
      return PantryPurchaseResult(
        PantryPurchaseOutcome.confirmed,
        item: PantryService.readDocument(existing),
      );
    }
    if (!createIfMissing) {
      return const PantryPurchaseResult(PantryPurchaseOutcome.needsReview);
    }
    final item = pantryItemForPurchase(
      event.item,
      pantry: await _service.getFoodItems(),
      now: event.createdAt.toLocal(),
    );
    await purchases.getPurchase(purchaseId: purchaseId);
    try {
      final saved = await _service.addPurchasedFoodItem(
        item,
        purchaseId: purchaseId,
      );
      shopping.markCompleted(event);
      return PantryPurchaseResult(PantryPurchaseOutcome.added, item: saved);
    } on PantryException {
      if (store.documentsFor(event.uid).any((batch) => batch.id == id)) {
        shopping.markCompleted(event);
      }
      rethrow;
    }
  }
}

Future<void> openPurchaseRecovery(WidgetTester tester) async {
  final action = find.text('Purchase recovery');
  await tester.ensureVisible(action);
  await tester.tap(action);
  await tester.pumpAndSettle();
}

Future<void> openPurchaseReview(WidgetTester tester) async {
  final action = find.text('Review purchase').first;
  await tester.ensureVisible(action);
  await tester.tap(action);
  await tester.pumpAndSettle();
}

Future<void> confirmPurchaseReview(WidgetTester tester) async {
  await tester.tap(find.text('Confirm and add to Pantry'));
  await tester.pumpAndSettle();
}

Future<void> recoverCheckedOffPurchase(WidgetTester tester) async {
  await openPurchaseRecovery(tester);
  await openPurchaseReview(tester);
  await confirmPurchaseReview(tester);
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
}
