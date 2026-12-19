import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart' show FirebaseException;
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/firebase_providers.dart';
import '../../providers/shopping_providers.dart';
import '../pantry/pantry.dart';
import '../shopping/shopping_purchase_event.dart';

enum RecoveryStatus { working, review, waiting, failed }

class RecoveryEntry {
  const RecoveryEntry(
    this.status, {
    this.event,
    this.allowCreate = false,
    this.message,
  });

  final RecoveryStatus status;
  final ShoppingPurchaseEvent? event;
  final bool allowCreate;
  final String? message;
}

/// Lives for one Shopping session. Firestore work stays in the owner's API.
class PurchaseRecoveryCoordinator extends ChangeNotifier {
  PurchaseRecoveryCoordinator(this._container, this.session);

  final ProviderContainer _container;
  final ShoppingSession session;
  final _entries = <String, RecoveryEntry>{};
  final _observed = <String>{};
  final _completed = <String>{};
  final _running = <String>{};
  bool _disposed = false;

  Map<String, RecoveryEntry> get entries => Map.unmodifiable(_entries);
  AsyncValue<List<ShoppingPurchaseEvent>?> discovery = const AsyncLoading();
  String? feedback;
  FoodItem? confirmedItem;

  bool get isActive =>
      !_disposed &&
      _container.read(firebaseAuthProvider).currentUser?.uid == session.uid &&
      identical(
        _container.read(shoppingSessionProvider).asData?.value,
        session,
      );

  void observe(AsyncValue<List<ShoppingPurchaseEvent>?> state) {
    if (!isActive) return;
    discovery = state;
    final events = state.asData?.value;
    if (events != null) {
      final ids = {for (final event in events) event.purchaseId};
      // The owner provider emits committed server snapshots. A record no
      // longer outstanding can retire even when another device handled it.
      _entries.removeWhere(
        (id, _) =>
            _observed.contains(id) &&
            !ids.contains(id) &&
            !_running.contains(id),
      );
      for (final event in events) {
        if (event.uid != session.uid ||
            event.status == ShoppingPurchaseStatus.completed) {
          continue;
        }
        final id = event.purchaseId;
        final firstSeen = _observed.add(id);
        if (!_completed.contains(id) &&
            !_entries.containsKey(id) &&
            firstSeen) {
          unawaited(reconcile(id, event: event));
        }
      }
    }
    notifyListeners();
  }

  /// A callback or restart discovery never grants creation permission.
  void checkedOff(String id) {
    if (!_entries.containsKey(id)) unawaited(reconcile(id));
  }

  Future<ShoppingPurchaseEvent?> reconcile(
    String id, {
    ShoppingPurchaseEvent? event,
    bool allowCreate = false,
  }) async {
    if (!isActive || _completed.contains(id) || !_running.add(id)) return null;
    event ??= _entries[id]?.event;
    _entries[id] = RecoveryEntry(
      RecoveryStatus.working,
      event: event,
      allowCreate: allowCreate,
    );
    notifyListeners();

    final subscription = _container.listen(
      shoppingMutationControllerProvider(session),
      (_, _) {},
    );
    try {
      final purchases = subscription.read();
      try {
        if (event == null || allowCreate) {
          event = await purchases.getPurchase(purchaseId: id);
          if (!isActive) return null;
          if (event == null) {
            throw const PantryException('The purchase record is unavailable.');
          }
          if (_isTerminal(event)) {
            _finish(id, 'This purchase was already completed.');
            return null;
          }
        }
        final result = await _container
            .read(pantryPurchaseTransferProvider)
            .transfer(
              purchases: purchases,
              purchaseId: id,
              createIfMissing: allowCreate,
            );
        if (!isActive) return null;
        switch (result.outcome) {
          case PantryPurchaseOutcome.added:
            _finish(id, 'Added to Pantry.', item: result.item);
          case PantryPurchaseOutcome.confirmed:
            _finish(id, 'Existing Pantry batch confirmed.', item: result.item);
          case PantryPurchaseOutcome.alreadyCompleted:
            _finish(id, 'This purchase was already completed.');
          case PantryPurchaseOutcome.needsReview:
            // stage() can return needsReview from a stale pending snapshot.
            event = await purchases.getPurchase(purchaseId: id);
            if (!isActive) return null;
            if (_isTerminal(event)) {
              _finish(id, 'This purchase was already completed.');
            } else if (event == null) {
              throw const PantryException(
                'The purchase record is unavailable.',
              );
            } else {
              _entries[id] = RecoveryEntry(RecoveryStatus.review, event: event);
              return event;
            }
        }
      } on ShoppingSessionInactiveException {
        // The controller fences work submitted by the retired account.
      } catch (error) {
        if (!isActive) return null;
        final failure = _failureCode(error);
        if (error is! PantryException &&
            error is! FirebaseException &&
            error is! FormatException &&
            error is! StateError) {
          rethrow;
        }
        try {
          final latest = await purchases.getPurchase(purchaseId: id);
          if (!isActive) return null;
          if (_isTerminal(latest)) {
            _finish(id, 'Pantry transfer confirmed.');
            return null;
          }
          event = latest ?? event;
          if (failure != null && latest != null) {
            await purchases.recordPurchaseFailure(
              purchaseId: id,
              failure: failure,
            );
          }
        } on ShoppingSessionInactiveException {
          return null;
        } on FirebaseException {
          // Keep the original transfer failure visible.
        } on FormatException {
          // Keep the original transfer failure visible.
        } on StateError {
          // The record could have become unavailable.
        }
        if (isActive) {
          _entries[id] = RecoveryEntry(
            failure == ShoppingPurchaseFailure.unavailable
                ? RecoveryStatus.waiting
                : RecoveryStatus.failed,
            event: event,
            allowCreate: allowCreate,
            message: error is PantryException && failure == null
                ? error.message
                : 'The Pantry transfer could not be confirmed.',
          );
        }
      }
      return null;
    } finally {
      subscription.close();
      _running.remove(id);
      if (isActive) notifyListeners();
    }
  }

  bool _isTerminal(ShoppingPurchaseEvent? event) =>
      event?.status == ShoppingPurchaseStatus.completed;

  void _finish(String id, String message, {FoodItem? item}) {
    _completed.add(id);
    _entries.remove(id);
    feedback = message;
    confirmedItem = item;
  }

  ShoppingPurchaseFailure? _failureCode(Object error) {
    final cause = error is PantryException ? error.cause : error;
    return switch (cause) {
      FirebaseException(code: 'unavailable') =>
        ShoppingPurchaseFailure.unavailable,
      FirebaseException(code: 'deadline-exceeded') =>
        ShoppingPurchaseFailure.timeout,
      FirebaseException(code: 'aborted') => ShoppingPurchaseFailure.interrupted,
      _ => null,
    };
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
