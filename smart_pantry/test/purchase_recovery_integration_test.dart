import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_pantry/app.dart';
import 'package:smart_pantry/features/authentication/profile_picture_store.dart';
import 'package:smart_pantry/features/dashboard/dashboard_page.dart';
import 'package:smart_pantry/features/pantry/pantry.dart';
import 'package:smart_pantry/features/shopping/shopping_item_firestore.dart';
import 'package:smart_pantry/features/shopping/shopping_purchase_event.dart';
import 'package:smart_pantry/features/shopping/shopping_repository.dart';
import 'package:smart_pantry/providers/firebase_providers.dart';
import 'package:smart_pantry/providers/shopping_providers.dart';

import 'support/fake_transaction_firestore.dart';
import 'support/pantry_test_harness.dart';
import 'support/shell_purchase_recovery_harness.dart';

const _events = 'users/a/shoppingPurchaseEvents/';
const _batch = 'users/a/pantryItems/purchase_p1';
const _row = 'users/a/shoppingItems/s1';

class _User extends FakeAuthUser {
  _User(super.uid);

  @override
  String get displayName => uid == 'a' ? 'Alice' : 'Bob';
}

class _Auth extends FakeFirebaseAuth {
  _Auth() : super(_User('a'));

  final changes = StreamController<User?>.broadcast();

  @override
  Stream<User?> authStateChanges() async* {
    yield user;
    yield* changes.stream;
  }

  @override
  Stream<User?> userChanges() => changes.stream;

  void switchAccount() {
    user = _User('b');
    changes.add(user);
  }
}

class _Database extends FakeTransactionFirestore {
  final changes = StreamController<void>.broadcast();
  Completer<void>? beforeNextTransaction;
  Completer<void>? delayNextAcknowledgement;

  @override
  Future<T> runTransaction<T>(
    Future<T> Function(Transaction) action, {
    Duration timeout = const Duration(seconds: 30),
    int maxAttempts = 5,
  }) async {
    final before = beforeNextTransaction;
    beforeNextTransaction = null;
    final ack = delayNextAcknowledgement;
    delayNextAcknowledgement = null;
    try {
      if (before != null) await before.future;
      final result = await super.runTransaction(
        action,
        timeout: timeout,
        maxAttempts: maxAttempts,
      );
      for (final event in docs.entries) {
        if (event.key.contains('/shoppingPurchaseEvents/') &&
            event.value['createdAt'] == FieldValue.serverTimestamp()) {
          event.value['createdAt'] = Timestamp.now();
        }
      }
      if (ack != null) await ack.future;
      return result;
    } finally {
      changes.add(null);
    }
  }
}

/// Only substitutes the two realtime streams and an optional read barrier.
/// All writes, authoritative reads and state transitions use the owner APIs.
class _Repository extends ShoppingRepository {
  _Repository(this.db, this.auth) : super(firestore: db, auth: auth);

  final _Database db;
  final FirebaseAuth auth;
  Completer<void>? pendingLookup;
  void Function()? beforeLookup;
  bool staleShoppingRow = false;
  bool failNextDiscovery = false;

  @override
  Future<ShoppingPurchaseEvent?> getPurchase({
    required String uid,
    required String purchaseId,
    required void Function() requireActiveSession,
  }) async {
    final barrier = pendingLookup;
    pendingLookup = null;
    if (barrier != null) await barrier.future;
    beforeLookup?.call();
    return super.getPurchase(
      uid: uid,
      purchaseId: purchaseId,
      requireActiveSession: requireActiveSession,
    );
  }

  @override
  Stream<List<ShoppingPurchaseEvent>> watchPendingPurchases({
    required String uid,
    required void Function() requireActiveSession,
  }) async* {
    if (failNextDiscovery) {
      failNextDiscovery = false;
      throw FirebaseException(plugin: 'cloud_firestore', code: 'unavailable');
    }
    final path = 'users/$uid/shoppingPurchaseEvents/';
    List<ShoppingPurchaseEvent> snapshot() {
      requireActiveSession();
      return [
        for (final row in db.docs.entries)
          if (row.key.startsWith(path) && row.value['status'] != 'completed')
            ShoppingPurchaseEvent.fromFirestore(
              uid: uid,
              purchaseId: row.key.substring(path.length),
              data: row.value,
            ),
      ];
    }

    try {
      yield snapshot();
      await for (final _ in db.changes.stream) {
        if (auth.currentUser?.uid != uid) return;
        yield snapshot();
      }
    } on ShoppingSessionInactiveException {
      // A shared in-memory broadcast can deliver one last test tick after
      // the owning ProviderScope has been disposed during the restart.
      return;
    }
  }

  @override
  Stream<ShoppingListSnapshot> watchItems(String uid) async* {
    final path = 'users/$uid/shoppingItems/';
    ShoppingListSnapshot snapshot({bool stale = false}) => ShoppingListSnapshot(
      items: [
        for (final row in db.docs.entries)
          if (row.key.startsWith(path))
            ShoppingItemFirestore.fromFirestore(
              row.key.substring(path.length),
              {...row.value, if (stale) 'quantity': 2},
            ),
      ],
      isFromCache: false,
      hasPendingWrites: false,
    );

    yield snapshot(stale: staleShoppingRow);
    await for (final _ in db.changes.stream) {
      if (auth.currentUser?.uid != uid) return;
      yield snapshot();
    }
  }
}

void main() {
  late _Database db;
  late _Auth auth;
  late _Repository shopping;

  setUp(() {
    db = _Database();
    auth = _Auth();
    shopping = _Repository(db, auth);
    addTearDown(() {
      unawaited(db.changes.close());
      unawaited(auth.changes.close());
    });
  });

  void pending({String id = 'p1', String name = 'Milk'}) {
    db.docs['$_events$id'] = {
      'schemaVersion': 1,
      'shoppingItemId': 's1',
      'name': name,
      'quantity': 9,
      'unit': 'L',
      'createdAt': Timestamp.now(),
      'status': 'pending',
    };
  }

  Object? status([String id = 'p1']) => db.docs['$_events$id']?['status'];

  void completedElsewhere() {
    db.docs[_batch] = testFoodItem().toMap();
    db.docs['${_events}p1'] = {
      ...db.docs['${_events}p1']!,
      'status': 'completed',
      'pantryItemId': 'purchase_p1',
      'completedAt': Timestamp.now(),
    };
    db.docs.remove(_batch);
  }

  List<String> batches() =>
      db.docs.keys.where((path) => path.contains('/pantryItems/')).toList();

  Future<void> mount(WidgetTester tester, {bool narrow = false}) async {
    tester.view.physicalSize = narrow
        ? const Size(320, 640)
        : const Size(412, 825);
    tester.view.devicePixelRatio = 1;
    if (narrow) tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          firebaseAuthProvider.overrideWithValue(auth),
          firestoreProvider.overrideWithValue(db),
          shoppingRepositoryProvider.overrideWithValue(shopping),
          profilePictureProvider('a').overrideWith((_) => Stream.value(null)),
          profilePictureProvider('b').overrideWith((_) => Stream.value(null)),
          pantryItemsProvider.overrideWith((ref) async* {
            final uid = ref.watch(authStateProvider).asData?.value?.uid;
            if (uid == null) {
              yield const [];
              return;
            }
            final pantry = PantryService(auth: auth, firestore: db);
            yield await pantry.getFoodItems();
            await for (final _ in db.changes.stream) {
              if (uid != auth.currentUser?.uid) return;
              yield await pantry.getFoodItems();
            }
          }),
        ],
        child: const SmartPantryApp(authenticationEnabled: true),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> go(WidgetTester tester, String label) async {
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text(label),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> review(WidgetTester tester) async {
    await openPurchaseRecovery(tester);
    await openPurchaseReview(tester);
    expect(find.byType(AlertDialog), findsOneWidget);
  }

  testWidgets(
    'real check-off imports the committed quantity and updates Home',
    (tester) async {
      db.docs[_row] = {
        'name': 'Milk',
        'quantity': 9,
        'unit': 'L',
        'isPurchased': false,
      };
      shopping.staleShoppingRow = true;
      await mount(tester);
      expect(
        tester.widget<DashboardPage>(find.byType(DashboardPage)).shoppingCount,
        1,
      );
      await go(tester, 'Shopping');

      await tester.tap(find.byType(Checkbox).first);
      await tester.pumpAndSettle();
      final id = db.docs[_row]!['purchaseId']! as String;
      expect(db.docs[_row]!['isPurchased'], true);
      expect(status(id), 'pending');
      expect(db.docs['$_events$id']!['quantity'], 9);
      expect(batches(), isEmpty);

      await review(tester);
      await confirmPurchaseReview(tester);
      expect(batches(), ['users/a/pantryItems/purchase_$id']);
      expect(db.docs[batches().single]!['quantity'], 9);
      expect(status(id), 'completed');
      expect(find.text('Added to Pantry.'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await go(tester, 'Home');
      final home = tester.widget<DashboardPage>(find.byType(DashboardPage));
      expect(home.shoppingCount, 0);
      expect(home.pantryCount, 1);
    },
  );

  testWidgets(
    'restart rediscovery, cancellation and long names at 320 and 2x',
    (tester) async {
      final long = List.filled(8, 'Extra-long fresh organic produce').join(' ');
      pending(name: long);
      pending(id: 'p2', name: 'A second outstanding purchase');
      await mount(tester, narrow: true);
      await review(tester);
      expect(find.text(long), findsWidgets);
      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();
      expect(status(), 'pending');
      expect(batches(), isEmpty);
      expect(find.text('Review purchase'), findsWidgets);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await mount(tester, narrow: true);
      expect(find.byType(AlertDialog), findsNothing);
      await review(tester);
      await confirmPurchaseReview(tester);
      expect(batches(), [_batch]);
      expect(status(), 'completed');
      expect(status('p2'), 'pending');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'discovery reload resumes the current session after a stream error',
    (tester) async {
      pending();
      shopping.failNextDiscovery = true;
      await mount(tester);
      await openPurchaseRecovery(tester);
      expect(find.text('Purchase records are unavailable.'), findsOneWidget);
      await tester.tap(find.text('Reload purchases'));
      await tester.pumpAndSettle();
      expect(find.text('Purchase records are unavailable.'), findsNothing);
      expect(find.text('Review purchase'), findsOneWidget);
      expect(status(), 'pending');
      expect(batches(), isEmpty);
    },
  );

  testWidgets('retry without user consent still cannot create missing stock', (
    tester,
  ) async {
    pending();
    db.beforeCommit = () {
      db.beforeCommit = null;
      throw FirebaseException(plugin: 'cloud_firestore', code: 'unavailable');
    };
    await mount(tester);
    await openPurchaseRecovery(tester);
    expect(find.text('Waiting for connection'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('Review purchase'), findsOneWidget);
    expect(status(), 'retryableFailure');
    expect(batches(), isEmpty);
  });

  testWidgets(
    'restart confirms an existing canonical batch without editing it',
    (tester) async {
      pending();
      final edited = testFoodItem(name: 'Edited batch', quantity: 3).toMap();
      db.docs[_batch] = edited;
      await mount(tester);
      expect(status(), 'completed');
      expect(db.docs[_batch], edited);
      expect(find.text('Review purchase'), findsNothing);
    },
  );

  testWidgets('server terminal race before review presents no dialog', (
    tester,
  ) async {
    pending();
    await mount(tester);
    await openPurchaseRecovery(tester);
    shopping.beforeLookup = completedElsewhere;
    await openPurchaseReview(tester);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Review purchase'), findsNothing);
    expect(find.text('This purchase was already completed.'), findsOneWidget);
    expect(batches(), isEmpty);
  });

  testWidgets('terminal completion and deletion during the dialog win', (
    tester,
  ) async {
    pending();
    await mount(tester);
    await review(tester);
    completedElsewhere();
    await confirmPurchaseReview(tester);
    expect(find.text('This purchase was already completed.'), findsOneWidget);
    expect(find.text('Retry'), findsNothing);
    expect(batches(), isEmpty);
  });

  testWidgets(
    'offline rollback retains the purchase ID and consent for Retry',
    (tester) async {
      pending();
      await mount(tester);
      await review(tester);
      db.beforeCommit = () {
        db.beforeCommit = null;
        throw FirebaseException(plugin: 'cloud_firestore', code: 'unavailable');
      };
      await confirmPurchaseReview(tester);
      expect(batches(), isEmpty);
      expect(status(), 'retryableFailure');
      expect(db.docs['${_events}p1']!['lastErrorCode'], 'unavailable');
      expect(find.text('Waiting for connection'), findsOneWidget);

      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(batches(), [_batch]);
      expect(status(), 'completed');
      expect(db.docs.keys.where((path) => path.startsWith(_events)), [
        '${_events}p1',
      ]);
    },
  );

  testWidgets(
    'an acknowledgement lost after commit is verified on the server',
    (tester) async {
      pending();
      await mount(tester);
      await review(tester);
      db.afterCommit = () {
        db.afterCommit = null;
        throw FirebaseException(
          plugin: 'cloud_firestore',
          code: 'deadline-exceeded',
        );
      };
      await confirmPurchaseReview(tester);
      expect(batches(), [_batch]);
      expect(status(), 'completed');
      expect(find.text('Pantry transfer confirmed.'), findsOneWidget);
      expect(find.text('Retry'), findsNothing);
    },
  );

  testWidgets(
    'switching accounts closes an open review and rejects its action',
    (tester) async {
      pending();
      await mount(tester);
      await review(tester);
      final confirm = tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Confirm and add to Pantry'),
          )
          .onPressed!;
      auth.switchAccount();
      await tester.pumpAndSettle();
      // The retired navigator owns the dialog and its button. It must be gone.
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Purchase recovery'), findsNothing);
      confirm();
      await tester.pumpAndSettle();
      expect(status(), 'pending');
      expect(batches(), isEmpty);
    },
  );

  testWidgets('switching accounts while a server review lookup is pending', (
    tester,
  ) async {
    pending();
    await mount(tester);
    await openPurchaseRecovery(tester);
    final lookup = shopping.pendingLookup = Completer<void>();
    await tester.tap(find.text('Review purchase'));
    await tester.pumpAndSettle();
    auth.switchAccount();
    await tester.pumpAndSettle();
    lookup.complete();
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Purchase recovery'), findsNothing);
    expect(status(), 'pending');
    expect(batches(), isEmpty);
  });

  testWidgets('a delayed transaction cannot write after the account changes', (
    tester,
  ) async {
    pending();
    await mount(tester);
    await review(tester);
    final barrier = db.beforeNextTransaction = Completer<void>();
    await confirmPurchaseReview(tester);
    expect(find.text('Transfer in progress…'), findsOneWidget);
    auth.switchAccount();
    await tester.pumpAndSettle();
    barrier.complete();
    await tester.pumpAndSettle();
    expect(status(), 'pending');
    expect(batches(), isEmpty);
    expect(find.text('Purchase recovery'), findsNothing);
  });

  testWidgets('a late acknowledgement preserves only the old account commit', (
    tester,
  ) async {
    pending();
    await mount(tester);
    await review(tester);
    final ack = db.delayNextAcknowledgement = Completer<void>();
    await confirmPurchaseReview(tester);
    expect(batches(), [_batch]);
    expect(status(), 'completed');
    auth.switchAccount();
    await tester.pumpAndSettle();
    ack.complete();
    await tester.pumpAndSettle();
    expect(batches(), [_batch]);
    expect(find.text('Added to Pantry.'), findsNothing);
    expect(find.text('Purchase recovery'), findsNothing);
  });
}
