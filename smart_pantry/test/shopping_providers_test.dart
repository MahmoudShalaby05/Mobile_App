import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart' show Timestamp;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_pantry/features/shopping/shopping_purchase_event.dart';
import 'package:smart_pantry/features/shopping/shopping_repository.dart';
import 'package:smart_pantry/models/shopping_item.dart';
import 'package:smart_pantry/providers/firebase_providers.dart';
import 'package:smart_pantry/providers/shopping_providers.dart';

/// Minimal Firebase user for authentication session tests.
class _TestUser extends Fake implements User {
  @override
  final String uid;

  _TestUser(this.uid);
}

/// Represents one repository stream subscription.
class _TestShoppingStream {
  final String uid;

  late final StreamController<ShoppingListSnapshot> controller;

  bool wasCancelled = false;

  _TestShoppingStream(this.uid) {
    controller = StreamController<ShoppingListSnapshot>(
      onCancel: () {
        wasCancelled = true;
      },
    );
  }

  void emit(ShoppingListSnapshot snapshot) {
    controller.add(snapshot);
  }

  void emitError(Object error) {
    controller.addError(error, StackTrace.current);
  }

  Future<void> close() async {
    await controller.close();
  }
}

/// Fake repository that provides controlled Shopping List streams.
///
/// Each watchItems call creates a separate stream so that tests
/// can verify subscription isolation, cancellation and recovery.
class _TestShoppingRepository extends Fake implements ShoppingRepository {
  final events = <StreamController<List<ShoppingPurchaseEvent>>>[];

  @override
  Stream<List<ShoppingPurchaseEvent>> watchPendingPurchases({
    required String uid,
    required void Function() requireActiveSession,
  }) {
    requireActiveSession();
    final stream = StreamController<List<ShoppingPurchaseEvent>>();
    events.add(stream);
    return stream.stream;
  }

  final List<_TestShoppingStream> subscriptions = [];
  final List<String> allocatedItemUids = [];
  final List<String> addedItemUids = [];

  Completer<void>? pendingAdd;

  @override
  String allocateItemId(String uid) {
    allocatedItemUids.add(uid);
    return 'test-item-${allocatedItemUids.length}';
  }

  @override
  Future<void> addItem({
    required String uid,
    required String itemId,
    required String name,
    required double quantity,
    required String unit,
    void Function()? requireActiveSession,
  }) async {
    requireActiveSession?.call();

    addedItemUids.add(uid);

    final pending = pendingAdd;

    if (pending != null) {
      await pending.future;
    }
  }

  @override
  Stream<ShoppingListSnapshot> watchItems(String uid) {
    final subscription = _TestShoppingStream(uid);

    subscriptions.add(subscription);

    return subscription.controller.stream;
  }

  Future<void> dispose() async {
    for (final subscription in subscriptions) {
      await subscription.close();
    }
  }
}

/// Creates a Shopping List snapshot with configurable metadata.
ShoppingListSnapshot _snapshot({
  List<ShoppingItem> items = const [],
  bool isFromCache = false,
  bool hasPendingWrites = false,
}) {
  return ShoppingListSnapshot(
    items: items,
    isFromCache: isFromCache,
    hasPendingWrites: hasPendingWrites,
  );
}

const _milk = ShoppingItem('milk-1', 'Milk', 1, 'L');

const _rice = ShoppingItem('rice-1', 'Rice', 500, 'g');

void main() {
  test(
    'pending purchases drop old events on switch and same-UID login',
    () async {
      final auth = StreamController<User?>();
      final repo = _TestShoppingRepository();
      final container = ProviderContainer(
        overrides: [
          authStateProvider.overrideWith((ref) => auth.stream),
          shoppingRepositoryProvider.overrideWithValue(repo),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await auth.close();
        for (final stream in repo.events) {
          await stream.close();
        }
      });
      final pending = container.listen(
        pendingShoppingPurchasesProvider,
        (_, _) {},
      );
      Future<void> pump() async {
        await Future<void>.delayed(Duration.zero);
        await container.pump();
      }

      auth.add(_TestUser('a'));
      await pump();
      final first = repo.events.single;
      final event = ShoppingPurchaseEvent.fromFirestore(
        uid: 'a',
        purchaseId: 'p',
        data: {
          'schemaVersion': 1,
          'shoppingItemId': 'milk',
          'quantity': 1,
          'unit': 'L',
          'name': 'Milk',
          'createdAt': Timestamp.now(),
          'status': 'pending',
        },
      );
      first.add([event]);
      await pump();
      expect(pending.read().requireValue!.single.uid, 'a');
      auth.add(_TestUser('b'));
      await pump();
      expect(pending.read().hasValue, isFalse);
      first.add([event]);
      repo.events.last.add([]);
      await pump();
      expect(pending.read().requireValue, isEmpty);
      auth.add(null);
      await pump();
      expect(pending.read().requireValue, isNull);
      auth.add(_TestUser('a'));
      await pump();
      expect(pending.read().hasValue, isFalse);
      expect(repo.events, hasLength(3));
    },
  );

  group('ShoppingSession', () {
    test('stores the supplied user ID', () {
      final session = ShoppingSession(uid: 'user-a');

      expect(session.uid, 'user-a');
    });

    test('separate sessions with the same UID have different identities', () {
      final first = ShoppingSession(uid: 'user-a');
      final second = ShoppingSession(uid: 'user-a');

      expect(first.uid, second.uid);
      expect(identical(first, second), isFalse);
    });
  });

  group('ShoppingSessionInactiveException', () {
    test('provides a descriptive message', () {
      const exception = ShoppingSessionInactiveException();

      expect(
        exception.toString(),
        'The Shopping List session is no longer active.',
      );
    });
  });

  group('shoppingSessionProvider', () {
    late StreamController<User?> authController;
    late ProviderContainer container;

    setUp(() {
      authController = StreamController<User?>();

      container = ProviderContainer(
        overrides: [
          authStateProvider.overrideWith((ref) => authController.stream),
        ],
        retry: (_, _) => null,
      );

      container.listen(
        shoppingSessionProvider,
        (_, _) {},
        fireImmediately: true,
      );
    });

    tearDown(() async {
      container.dispose();
      await authController.close();
    });

    Future<void> emitAuthState(User? user) async {
      authController.add(user);

      await Future<void>.delayed(Duration.zero);
      await container.pump();
    }

    test('preserves the initial authentication loading state', () {
      final state = container.read(shoppingSessionProvider);

      expect(state.isLoading, isTrue);
      expect(state.hasValue, isFalse);
    });

    test('represents a signed-out user with null', () async {
      await emitAuthState(null);

      final state = container.read(shoppingSessionProvider);

      expect(state, isA<AsyncData<ShoppingSession?>>());
      expect(state.requireValue, isNull);
    });

    test('creates a session for an authenticated user', () async {
      await emitAuthState(_TestUser('user-a'));

      final state = container.read(shoppingSessionProvider);
      final session = state.requireValue;

      expect(state, isA<AsyncData<ShoppingSession?>>());
      expect(session, isNotNull);
      expect(session!.uid, 'user-a');
    });

    test('repeated reads return the same session identity', () async {
      await emitAuthState(_TestUser('user-a'));

      final first = container.read(shoppingSessionProvider).requireValue;

      final second = container.read(shoppingSessionProvider).requireValue;

      expect(first, isNotNull);
      expect(identical(first, second), isTrue);
    });

    test('logout removes the active session', () async {
      await emitAuthState(_TestUser('user-a'));

      expect(container.read(shoppingSessionProvider).requireValue, isNotNull);

      await emitAuthState(null);

      expect(container.read(shoppingSessionProvider).requireValue, isNull);
    });

    test('logging into another account creates a new session', () async {
      await emitAuthState(_TestUser('user-a'));

      final first = container.read(shoppingSessionProvider).requireValue!;

      await emitAuthState(_TestUser('user-b'));

      final second = container.read(shoppingSessionProvider).requireValue!;

      expect(first.uid, 'user-a');
      expect(second.uid, 'user-b');
      expect(identical(first, second), isFalse);
    });

    test('same-account re-login creates a new session', () async {
      final user = _TestUser('user-a');

      await emitAuthState(user);

      final first = container.read(shoppingSessionProvider).requireValue!;

      await emitAuthState(null);

      expect(container.read(shoppingSessionProvider).requireValue, isNull);

      await emitAuthState(user);

      final second = container.read(shoppingSessionProvider).requireValue!;

      expect(first.uid, second.uid);
      expect(identical(first, second), isFalse);
    });

    test('preserves authentication errors', () async {
      final error = StateError('Authentication failed');
      final stackTrace = StackTrace.current;

      authController.addError(error, stackTrace);

      await Future<void>.delayed(Duration.zero);
      await container.pump();

      final state = container.read(shoppingSessionProvider);

      expect(state, isA<AsyncError<ShoppingSession?>>());
      expect(state.error, same(error));
      expect(state.stackTrace, same(stackTrace));
    });

    test('authentication errors do not expose the old session', () async {
      await emitAuthState(_TestUser('user-a'));

      expect(container.read(shoppingSessionProvider).requireValue, isNotNull);

      final error = StateError('Authentication unavailable');

      authController.addError(error, StackTrace.current);

      await Future<void>.delayed(Duration.zero);
      await container.pump();

      final state = container.read(shoppingSessionProvider);

      expect(state.hasError, isTrue);
      expect(state.hasValue, isFalse);
      expect(state.error, same(error));
    });

    test(
      'rapid logout and same-account re-login replace the session',
      () async {
        final user = _TestUser('user-a');

        await emitAuthState(user);

        final first = container.read(shoppingSessionProvider).requireValue!;

        final observedAuthStates = <String?>[];
        final authEventsProcessed = Completer<void>();

        final subscription = container.listen(authStateProvider, (_, next) {
          if (next case AsyncData(:final value)) {
            observedAuthStates.add(value?.uid);

            if (observedAuthStates.length == 2 &&
                !authEventsProcessed.isCompleted) {
              authEventsProcessed.complete();
            }
          }
        });

        addTearDown(subscription.close);

        authController.add(null);
        authController.add(user);

        await authEventsProcessed.future.timeout(const Duration(seconds: 5));

        expect(observedAuthStates, [null, 'user-a']);

        await container.pump();

        final state = container.read(shoppingSessionProvider);

        expect(state, isA<AsyncData<ShoppingSession?>>());

        final second = state.requireValue;

        expect(
          second,
          isNotNull,
          reason: 'A session must exist after re-login.',
        );

        expect(second!.uid, first.uid);

        expect(
          identical(first, second),
          isFalse,
          reason: 'Re-login must create a new session identity.',
        );
      },
    );
  });

  group('shoppingItemsProvider', () {
    late StreamController<User?> authController;
    late ProviderContainer container;
    late _TestShoppingRepository repository;

    setUp(() {
      authController = StreamController<User?>();
      repository = _TestShoppingRepository();

      container = ProviderContainer(
        overrides: [
          authStateProvider.overrideWith((ref) => authController.stream),
          shoppingRepositoryProvider.overrideWithValue(repository),
        ],
      );

      container.listen(
        shoppingSessionProvider,
        (_, _) {},
        fireImmediately: true,
      );
    });

    tearDown(() async {
      container.dispose();

      await authController.close();
      await repository.dispose();
    });

    Future<void> settle() async {
      await Future<void>.delayed(Duration.zero);
      await container.pump();
    }

    Future<void> emitAuthState(User? user) async {
      final processed = Completer<void>();

      final subscription = container.listen(authStateProvider, (_, next) {
        if (next case AsyncData(:final value)) {
          if (identical(value, user) && !processed.isCompleted) {
            processed.complete();
          }
        }
      });

      try {
        authController.add(user);

        await processed.future.timeout(const Duration(seconds: 5));

        await container.pump();
      } finally {
        subscription.close();
      }
    }

    Future<ShoppingSession> signIn([String uid = 'user-a']) async {
      await emitAuthState(_TestUser(uid));

      return container.read(shoppingSessionProvider).requireValue!;
    }

    ProviderSubscription<AsyncValue<ShoppingListSnapshot>> watchItems(
      ShoppingSession session,
    ) {
      return container.listen(
        shoppingItemsProvider(session),
        (_, _) {},
        fireImmediately: true,
      );
    }

    test('starts in a loading state', () async {
      final session = await signIn();

      watchItems(session);

      final state = container.read(shoppingItemsProvider(session));

      expect(state.isLoading, isTrue);
      expect(state.hasValue, isFalse);
      expect(repository.subscriptions, hasLength(1));
    });

    test('returns a valid empty Shopping List', () async {
      final session = await signIn();

      watchItems(session);

      repository.subscriptions.single.emit(_snapshot());

      await settle();

      final state = container.read(shoppingItemsProvider(session));

      expect(state, isA<AsyncData<ShoppingListSnapshot>>());
      expect(state.requireValue.items, isEmpty);
      expect(state.requireValue.isFromCache, isFalse);
      expect(state.requireValue.hasPendingWrites, isFalse);
    });

    test('returns a populated Shopping List', () async {
      final session = await signIn();

      watchItems(session);

      final snapshot = _snapshot(items: [_milk, _rice]);

      repository.subscriptions.single.emit(snapshot);

      await settle();

      final state = container.read(shoppingItemsProvider(session));

      expect(state.requireValue, same(snapshot));
      expect(state.requireValue.items, [_milk, _rice]);
    });

    test('reactively updates when repository items change', () async {
      final session = await signIn();

      watchItems(session);

      final stream = repository.subscriptions.single;

      stream.emit(_snapshot(items: [_milk]));

      await settle();

      expect(
        container.read(shoppingItemsProvider(session)).requireValue.items,
        [_milk],
      );

      stream.emit(_snapshot(items: [_milk, _rice]));

      await settle();

      expect(
        container.read(shoppingItemsProvider(session)).requireValue.items,
        [_milk, _rice],
      );

      stream.emit(_snapshot());

      await settle();

      expect(
        container.read(shoppingItemsProvider(session)).requireValue.items,
        isEmpty,
      );

      expect(repository.subscriptions, hasLength(1));
    });

    test('preserves cached snapshot metadata', () async {
      final session = await signIn();

      watchItems(session);

      repository.subscriptions.single.emit(
        _snapshot(items: [_milk], isFromCache: true),
      );

      await settle();

      final snapshot = container
          .read(shoppingItemsProvider(session))
          .requireValue;

      expect(snapshot.items, [_milk]);
      expect(snapshot.isFromCache, isTrue);
      expect(snapshot.hasPendingWrites, isFalse);
    });

    test('preserves pending-write metadata', () async {
      final session = await signIn();

      watchItems(session);

      repository.subscriptions.single.emit(
        _snapshot(items: [_milk], hasPendingWrites: true),
      );

      await settle();

      final snapshot = container
          .read(shoppingItemsProvider(session))
          .requireValue;

      expect(snapshot.items, [_milk]);
      expect(snapshot.hasPendingWrites, isTrue);
      expect(snapshot.isFromCache, isFalse);
    });

    test('passes the correct UID to the repository', () async {
      final session = await signIn('specific-user');

      watchItems(session);

      expect(repository.subscriptions.single.uid, 'specific-user');
    });

    test('rejects inactive sessions without opening a stream', () async {
      await signIn();

      final inactiveSession = ShoppingSession(uid: 'user-a');

      watchItems(inactiveSession);

      await settle();

      final state = container.read(shoppingItemsProvider(inactiveSession));

      expect(state.hasError, isTrue);
      expect(state.error, isA<ShoppingSessionInactiveException>());

      expect(repository.subscriptions, isEmpty);
    });

    test('disposes the repository stream when unused', () async {
      final session = await signIn();

      final subscription = watchItems(session);
      final stream = repository.subscriptions.single;

      expect(stream.wasCancelled, isFalse);

      subscription.close();

      await settle();

      expect(stream.wasCancelled, isTrue);
    });

    test('logout invalidates the previous subscription', () async {
      final session = await signIn();

      watchItems(session);

      final stream = repository.subscriptions.single;

      stream.emit(_snapshot(items: [_milk]));

      await settle();

      await emitAuthState(null);
      await settle();

      final state = container.read(shoppingItemsProvider(session));

      expect(stream.wasCancelled, isTrue);
      expect(state.hasError, isTrue);

      expect(state.error, isA<ShoppingSessionInactiveException>());

      expect(repository.subscriptions, hasLength(1));
    });

    test('account switching isolates Shopping List data', () async {
      final firstSession = await signIn('user-a');

      watchItems(firstSession);

      final firstStream = repository.subscriptions.single;

      firstStream.emit(_snapshot(items: [_milk]));

      await settle();

      final secondSession = await signIn('user-b');

      watchItems(secondSession);

      await settle();

      expect(firstStream.wasCancelled, isTrue);
      expect(repository.subscriptions, hasLength(2));

      final secondStream = repository.subscriptions.last;

      expect(secondStream.uid, 'user-b');

      final loadingState = container.read(shoppingItemsProvider(secondSession));

      expect(loadingState.isLoading, isTrue);
      expect(loadingState.hasValue, isFalse);

      secondStream.emit(_snapshot(items: [_rice]));

      await settle();

      final state = container.read(shoppingItemsProvider(secondSession));

      expect(state.requireValue.items, [_rice]);

      expect(
        container.read(shoppingItemsProvider(firstSession)).hasError,
        isTrue,
      );
    });

    test('same-account re-login isolates separate sessions', () async {
      final firstSession = await signIn();

      watchItems(firstSession);

      final firstStream = repository.subscriptions.single;

      firstStream.emit(_snapshot(items: [_milk]));

      await settle();

      await emitAuthState(null);

      final secondSession = await signIn();

      watchItems(secondSession);

      await settle();

      expect(firstSession.uid, secondSession.uid);
      expect(identical(firstSession, secondSession), isFalse);
      expect(firstStream.wasCancelled, isTrue);
      expect(repository.subscriptions, hasLength(2));

      final state = container.read(shoppingItemsProvider(secondSession));

      expect(state.isLoading, isTrue);
      expect(state.hasValue, isFalse);

      repository.subscriptions.last.emit(_snapshot(items: [_rice]));

      await settle();

      expect(
        container.read(shoppingItemsProvider(secondSession)).requireValue.items,
        [_rice],
      );
    });

    test('preserves repository errors', () async {
      final session = await signIn();

      watchItems(session);

      final error = StateError('Repository unavailable');

      repository.subscriptions.single.emitError(error);

      await settle();

      final state = container.read(shoppingItemsProvider(session));

      expect(state.hasError, isTrue);
      expect(state.error, same(error));
    });

    test('malformed documents are not treated as empty lists', () async {
      final session = await signIn();

      watchItems(session);

      const error = MalformedShoppingItemException(
        'invalid-item',
        FormatException('Invalid quantity'),
      );

      repository.subscriptions.single.emitError(error);

      await settle();

      final state = container.read(shoppingItemsProvider(session));

      expect(state.hasError, isTrue);
      expect(state.hasValue, isFalse);
      expect(state.error, same(error));
    });

    test('manual retry establishes a new subscription', () async {
      final session = await signIn();

      watchItems(session);

      final firstStream = repository.subscriptions.single;

      firstStream.emitError(
        const MalformedShoppingItemException(
          'invalid-item',
          FormatException('Invalid quantity'),
        ),
      );

      await settle();

      expect(container.read(shoppingItemsProvider(session)).hasError, isTrue);

      container.invalidate(shoppingItemsProvider(session));

      await settle();

      expect(firstStream.wasCancelled, isTrue);
      expect(repository.subscriptions, hasLength(2));

      final secondStream = repository.subscriptions.last;

      expect(secondStream.uid, session.uid);

      secondStream.emit(_snapshot(items: [_milk]));

      await settle();

      final state = container.read(shoppingItemsProvider(session));

      expect(state.hasError, isFalse);
      expect(state.requireValue.items, [_milk]);
    });

    test('does not automatically retry repository errors', () async {
      final session = await signIn();

      watchItems(session);

      repository.subscriptions.single.emitError(
        StateError('Temporary failure'),
      );

      await settle();

      // Allow time for Riverpod's normal initial retry delay.
      // This delay exists only inside the automated test.
      await Future<void>.delayed(const Duration(seconds: 1));

      await container.pump();

      expect(repository.subscriptions, hasLength(1));

      expect(container.read(shoppingItemsProvider(session)).hasError, isTrue);
    });
  });

  group('shoppingMutationControllerProvider', () {
    late StreamController<User?> authController;
    late ProviderContainer container;
    late _TestShoppingRepository repository;

    setUp(() {
      authController = StreamController<User?>();
      repository = _TestShoppingRepository();

      container = ProviderContainer(
        overrides: [
          authStateProvider.overrideWith((ref) => authController.stream),
          shoppingRepositoryProvider.overrideWithValue(repository),
        ],
        retry: (_, _) => null,
      );

      container.listen(
        shoppingSessionProvider,
        (_, _) {},
        fireImmediately: true,
      );
    });

    tearDown(() async {
      container.dispose();
      await authController.close();
      await repository.dispose();
    });

    Future<void> emitAuthState(User? user) async {
      authController.add(user);

      await Future<void>.delayed(Duration.zero);
      await container.pump();
    }

    Future<ShoppingSession> signIn([String uid = 'user-a']) async {
      await emitAuthState(_TestUser(uid));

      return container.read(shoppingSessionProvider).requireValue!;
    }

    ProviderSubscription<ShoppingMutationController> watchController(
      ShoppingSession session,
    ) {
      return container.listen(
        shoppingMutationControllerProvider(session),
        (_, _) {},
        fireImmediately: true,
      );
    }

    test('logout while controller is subscribed does not throw', () async {
      final session = await signIn();
      final subscription = watchController(session);

      final controller = subscription.read();

      expect(controller.allocateItemId(), 'test-item-1');

      await emitAuthState(null);

      expect(container.read(shoppingSessionProvider).requireValue, isNull);

      expect(subscription.read(), same(controller));

      expect(
        () => controller.allocateItemId(),
        throwsA(isA<ShoppingSessionInactiveException>()),
      );

      expect(repository.allocatedItemUids, ['user-a']);

      subscription.close();
    });

    test('account switching preserves controller UID isolation', () async {
      final firstSession = await signIn('user-a');

      final firstSubscription = watchController(firstSession);

      final firstController = firstSubscription.read();

      final secondSession = await signIn('user-b');

      final secondSubscription = watchController(secondSession);

      final secondController = secondSubscription.read();

      expect(firstSubscription.read(), same(firstController));

      await expectLater(
        firstController.addItem(
          itemId: 'old-item',
          name: 'Milk',
          quantity: 1,
          unit: 'L',
        ),
        throwsA(isA<ShoppingSessionInactiveException>()),
      );

      expect(repository.addedItemUids, isEmpty);

      await secondController.addItem(
        itemId: 'new-item',
        name: 'Rice',
        quantity: 500,
        unit: 'g',
      );

      expect(repository.addedItemUids, ['user-b']);

      firstSubscription.close();
      secondSubscription.close();
    });

    test(
      'inactive controller rejects mutations before repository access',
      () async {
        await signIn();

        final inactiveSession = ShoppingSession(uid: 'user-a');

        final subscription = watchController(inactiveSession);

        final controller = subscription.read();

        expect(
          () => controller.allocateItemId(),
          throwsA(isA<ShoppingSessionInactiveException>()),
        );

        await expectLater(
          controller.addItem(
            itemId: 'inactive-item',
            name: 'Milk',
            quantity: 1,
            unit: 'L',
          ),
          throwsA(isA<ShoppingSessionInactiveException>()),
        );

        expect(repository.allocatedItemUids, isEmpty);

        expect(repository.addedItemUids, isEmpty);

        subscription.close();
      },
    );

    test('disposed controller cannot be reused', () async {
      final session = await signIn();

      final subscription = watchController(session);

      final oldController = subscription.read();

      subscription.close();

      await container.pump();

      final newSubscription = watchController(session);

      final newController = newSubscription.read();

      expect(identical(oldController, newController), isFalse);

      expect(
        () => oldController.allocateItemId(),
        throwsA(isA<ShoppingSessionInactiveException>()),
      );

      expect(newController.allocateItemId(), 'test-item-1');

      expect(repository.allocatedItemUids, ['user-a']);

      newSubscription.close();
    });

    test('same UID re-login rejects the previous controller', () async {
      final firstSession = await signIn('user-a');

      final firstSubscription = watchController(firstSession);

      final firstController = firstSubscription.read();

      await emitAuthState(null);

      final secondSession = await signIn('user-a');

      final secondSubscription = watchController(secondSession);

      final secondController = secondSubscription.read();

      expect(firstSession.uid, secondSession.uid);

      expect(identical(firstSession, secondSession), isFalse);

      expect(
        () => firstController.allocateItemId(),
        throwsA(isA<ShoppingSessionInactiveException>()),
      );

      expect(secondController.allocateItemId(), 'test-item-1');

      expect(repository.allocatedItemUids, ['user-a']);

      firstSubscription.close();
      secondSubscription.close();
    });

    test('mutation completion after logout rejects stale session', () async {
      final session = await signIn();

      final subscription = watchController(session);

      final controller = subscription.read();

      final pendingAdd = Completer<void>();

      repository.pendingAdd = pendingAdd;

      final operation = controller.addItem(
        itemId: 'pending-item',
        name: 'Milk',
        quantity: 1,
        unit: 'L',
      );

      final expectation = expectLater(
        operation,
        throwsA(isA<ShoppingSessionInactiveException>()),
      );

      expect(repository.addedItemUids, ['user-a']);

      await emitAuthState(null);

      pendingAdd.complete();

      await expectation;

      expect(repository.addedItemUids, ['user-a']);

      subscription.close();
    });
  });
}
