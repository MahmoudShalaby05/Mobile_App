import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'package:smart_pantry/features/shopping/shopping_repository.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  runApp(const ShoppingRepositoryEmulatorApp());
}

class ShoppingRepositoryEmulatorApp extends StatefulWidget {
  const ShoppingRepositoryEmulatorApp({super.key});

  @override
  State<ShoppingRepositoryEmulatorApp> createState() =>
      _ShoppingRepositoryEmulatorAppState();
}

class _ShoppingRepositoryEmulatorAppState
    extends State<ShoppingRepositoryEmulatorApp> {
  final List<String> _messages = [];

  bool _finished = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _runTests();
  }

  // Displays test results in the terminal and application.
  void _log(String message) {
    debugPrint(message);

    if (!mounted) return;

    setState(() {
      _messages.add(message);
    });
  }

  // Verifies that a test condition is satisfied.
  void _check(bool condition, String description) {
    if (!condition) {
      throw StateError('FAILED: $description');
    }

    _log('PASS: $description');
  }

  // Verifies that an operation throws the expected exception.
  Future<void> _expectException<T extends Object>(
    Future<void> Function() operation,
    String description,
  ) async {
    try {
      await operation();
    } catch (error) {
      if (error is T) {
        _log('PASS: $description');
        return;
      }

      throw StateError(
        'FAILED: $description. '
        'Expected $T but received ${error.runtimeType}: $error',
      );
    }

    throw StateError(
      'FAILED: $description. '
      'Expected $T but no exception was thrown.',
    );
  }

  // Waits for a synchronized Firestore snapshot.
  Future<ShoppingListSnapshot> _readServerSnapshot(
    ShoppingRepository repository,
    String uid,
  ) {
    return repository
        .watchItems(uid)
        .firstWhere(
          (snapshot) => !snapshot.isFromCache && !snapshot.hasPendingWrites,
        )
        .timeout(const Duration(seconds: 30));
  }

  Future<void> _runTests() async {
    FirebaseAuth? auth;

    try {
      // ==========================================
      // FIREBASE EMULATOR INITIALIZATION
      // ==========================================

      if (!kDebugMode ||
          kIsWeb ||
          defaultTargetPlatform != TargetPlatform.android) {
        throw UnsupportedError('This harness requires an Android debug build.');
      }

      _log('Initializing isolated Firebase emulators...');

      final app = await Firebase.initializeApp(
        demoProjectId: 'demo-smart-pantry',
      );

      _check(
        app.options.projectId == 'demo-smart-pantry',
        'Using isolated demo Firebase project',
      );

      auth = FirebaseAuth.instanceFor(app: app);

      final firestore = FirebaseFirestore.instanceFor(app: app);

      await auth.useAuthEmulator('10.0.2.2', 19099);

      firestore.settings = const Settings(persistenceEnabled: false);

      firestore.useFirestoreEmulator('10.0.2.2', 18080);

      _log('Firebase emulator configuration completed.');

      await auth.signOut();

      // Create a unique synthetic emulator account.
      final uniqueId = DateTime.now().microsecondsSinceEpoch;

      final credential = await auth.createUserWithEmailAndPassword(
        email: 'shopping-test-$uniqueId@example.com',
        password: 'ShoppingTest123!',
      );

      final uid = credential.user!.uid;

      _check(
        auth.currentUser?.uid == uid,
        'Synthetic emulator user authenticated',
      );

      final repository = ShoppingRepository(firestore: firestore, auth: auth);

      final initialSnapshot = await _readServerSnapshot(repository, uid);

      _check(
        initialSnapshot.items.isEmpty,
        'New account has an empty shopping list',
      );

      final itemId = repository.allocateItemId(uid);

      _check(itemId.isNotEmpty, 'Repository allocates a document ID');

      // ==========================================
      // BASIC REPOSITORY TESTS
      // ==========================================

      _log('Starting basic repository checks...');

      // ------------------------------------------
      // TEST 1: Add shopping item
      // ------------------------------------------

      await repository.addItem(
        uid: uid,
        itemId: itemId,
        name: 'Apple',
        quantity: 3.0,
        unit: 'pcs',
      );

      final addedSnapshot = await _readServerSnapshot(repository, uid);

      _check(
        addedSnapshot.items.length == 1,
        'Add creates exactly one shopping item',
      );

      final addedItem = addedSnapshot.items.single;

      _check(
        addedItem.id == itemId &&
            addedItem.name == 'Apple' &&
            addedItem.quantity == 3.0 &&
            addedItem.unit == 'pcs' &&
            !addedItem.isPurchased,
        'Added item contains the expected fields',
      );

      // ------------------------------------------
      // TEST 2: Edit shopping item
      // ------------------------------------------

      await repository.updateItem(
        uid: uid,
        itemId: itemId,
        name: 'Green Apple',
        quantity: 5.0,
        unit: 'pcs',
        originalItem: addedItem,
      );

      final updatedSnapshot = await _readServerSnapshot(repository, uid);

      final updatedItem = updatedSnapshot.items.single;

      _check(
        updatedItem.id == itemId &&
            updatedItem.name == 'Green Apple' &&
            updatedItem.quantity == 5.0 &&
            updatedItem.unit == 'pcs' &&
            !updatedItem.isPurchased,
        'Edit updates details and preserves document ID',
      );

      // ------------------------------------------
      // TEST 3: Mark item as purchased
      // ------------------------------------------

      await repository.setPurchased(
        uid: uid,
        itemId: itemId,
        isPurchased: true,
      );

      final purchasedSnapshot = await _readServerSnapshot(repository, uid);

      _check(
        purchasedSnapshot.items.single.isPurchased,
        'Item can be marked as purchased',
      );

      // ------------------------------------------
      // TEST 4: Mark item as not purchased
      // ------------------------------------------

      await repository.setPurchased(
        uid: uid,
        itemId: itemId,
        isPurchased: false,
      );

      final uncheckedSnapshot = await _readServerSnapshot(repository, uid);

      _check(
        !uncheckedSnapshot.items.single.isPurchased,
        'Purchased item can be unchecked',
      );

      // ------------------------------------------
      // TEST 5: Delete shopping item
      // ------------------------------------------

      await repository.deleteItem(uid: uid, itemId: itemId);

      final deletedSnapshot = await _readServerSnapshot(repository, uid);

      _check(deletedSnapshot.items.isEmpty, 'Delete removes the shopping item');

      _log('ALL BASIC REPOSITORY CHECKS PASSED');

      // ==========================================
      // ADVANCED REPOSITORY TESTS
      // ==========================================

      _log('Starting advanced repository checks...');

      // ------------------------------------------
      // TEST 6: Concurrent duplicate additions
      // ------------------------------------------

      final appleId = repository.allocateItemId(uid);

      final duplicateAppleId = repository.allocateItemId(uid);

      await Future.wait<void>([
        repository.addItem(
          uid: uid,
          itemId: appleId,
          name: 'Apple',
          quantity: 3.0,
          unit: 'pcs',
        ),
        _expectException<DuplicateShoppingItemException>(
          () => repository.addItem(
            uid: uid,
            itemId: duplicateAppleId,
            name: ' apple ',
            quantity: 5.0,
            unit: 'pieces',
          ),
          'Concurrent duplicate addition is rejected',
        ),
      ]);

      final duplicateSnapshot = await _readServerSnapshot(repository, uid);

      _check(
        duplicateSnapshot.items.length == 1 &&
            duplicateSnapshot.items.single.id == appleId,
        'Concurrent duplicate requests create only one item',
      );

      // ------------------------------------------
      // TEST 7: Concurrent different additions
      // ------------------------------------------

      final milkId = repository.allocateItemId(uid);
      final riceId = repository.allocateItemId(uid);

      await Future.wait<void>([
        repository.addItem(
          uid: uid,
          itemId: milkId,
          name: 'Milk',
          quantity: 2.0,
          unit: 'L',
        ),
        repository.addItem(
          uid: uid,
          itemId: riceId,
          name: 'Rice',
          quantity: 500.0,
          unit: 'g',
        ),
      ]);

      final concurrentSnapshot = await _readServerSnapshot(repository, uid);

      _check(
        concurrentSnapshot.items.length == 3 &&
            concurrentSnapshot.items.any((item) => item.id == milkId) &&
            concurrentSnapshot.items.any((item) => item.id == riceId),
        'Concurrent different additions both succeed',
      );

      // ------------------------------------------
      // TEST 8: Queue recovery after failure
      // ------------------------------------------

      final breadId = repository.allocateItemId(uid);

      await Future.wait<void>([
        _expectException<DuplicateShoppingItemException>(
          () => repository.addItem(
            uid: uid,
            itemId: repository.allocateItemId(uid),
            name: 'Apple',
            quantity: 1.0,
            unit: 'pcs',
          ),
          'Invalid queued mutation reports duplicate error',
        ),
        repository.addItem(
          uid: uid,
          itemId: breadId,
          name: 'Bread',
          quantity: 1.0,
          unit: 'pcs',
        ),
      ]);

      final recoverySnapshot = await _readServerSnapshot(repository, uid);

      _check(
        recoverySnapshot.items.length == 4 &&
            recoverySnapshot.items.any((item) => item.id == breadId),
        'Queue continues after a failed mutation',
      );

      // ------------------------------------------
      // TEST 9: Existing document ID protection
      // ------------------------------------------

      await _expectException<ShoppingItemAlreadyExistsException>(
        () => repository.addItem(
          uid: uid,
          itemId: appleId,
          name: 'Banana',
          quantity: 10.0,
          unit: 'pcs',
        ),
        'Existing document ID cannot be overwritten',
      );

      final protectedSnapshot = await _readServerSnapshot(repository, uid);

      final originalApple = protectedSnapshot.items.singleWhere(
        (item) => item.id == appleId,
      );

      _check(
        originalApple.name == 'Apple' && originalApple.quantity == 3.0,
        'Original document remains unchanged',
      );

      // ------------------------------------------
      // TEST 10: Stale-edit protection
      // ------------------------------------------

      await repository.updateItem(
        uid: uid,
        itemId: appleId,
        name: 'Apple',
        quantity: 8.0,
        unit: 'pcs',
        originalItem: originalApple,
      );

      await _expectException<StaleShoppingItemException>(
        () => repository.updateItem(
          uid: uid,
          itemId: appleId,
          name: 'Apple',
          quantity: 5.0,
          unit: 'pcs',
          originalItem: originalApple,
        ),
        'Outdated editing request is rejected',
      );

      final staleSnapshot = await _readServerSnapshot(repository, uid);

      final latestApple = staleSnapshot.items.singleWhere(
        (item) => item.id == appleId,
      );

      _check(
        latestApple.quantity == 8.0,
        'Stale edit does not overwrite newer quantity',
      );

      // ------------------------------------------
      // TEST 11: Preserve purchase state and
      // unknown Firestore fields
      // ------------------------------------------

      final shoppingCollection = firestore
          .collection('users')
          .doc(uid)
          .collection('shoppingItems');

      final appleDocument = shoppingCollection.doc(appleId);

      await appleDocument.update({'testMetadata': 'preserve-me'});

      await repository.setPurchased(
        uid: uid,
        itemId: appleId,
        isPurchased: true,
      );

      await repository.updateItem(
        uid: uid,
        itemId: appleId,
        name: 'Apple',
        quantity: 10.0,
        unit: 'pcs',
        originalItem: latestApple,
      );

      final preservedDocument = await appleDocument.get(
        const GetOptions(source: Source.server),
      );

      final preservedData = preservedDocument.data()!;

      _check(
        preservedData['quantity'] == 10.0 &&
            preservedData['isPurchased'] == true,
        'Editing preserves the current purchase state',
      );

      _check(
        preservedData['testMetadata'] == 'preserve-me',
        'Editing preserves unknown Firestore fields',
      );

      // ------------------------------------------
      // TEST 12: Conflicting uncheck operation
      // ------------------------------------------

      final pendingAppleId = repository.allocateItemId(uid);

      await repository.addItem(
        uid: uid,
        itemId: pendingAppleId,
        name: 'Apple',
        quantity: 2.0,
        unit: 'pieces',
      );

      await _expectException<DuplicateShoppingItemException>(
        () => repository.setPurchased(
          uid: uid,
          itemId: appleId,
          isPurchased: false,
        ),
        'Unchecking a conflicting purchased item is rejected',
      );

      final conflictSnapshot = await _readServerSnapshot(repository, uid);

      _check(
        conflictSnapshot.items
            .singleWhere((item) => item.id == appleId)
            .isPurchased,
        'Rejected uncheck preserves purchase state',
      );

      // ------------------------------------------
      // TEST 13: Missing document protection
      // ------------------------------------------

      await _expectException<ShoppingItemNotFoundException>(
        () => repository.deleteItem(
          uid: uid,
          itemId: repository.allocateItemId(uid),
        ),
        'Deleting a missing item reports not-found error',
      );

      // ------------------------------------------
      // TEST 14: Malformed Firestore document
      // ------------------------------------------

      final malformedId = repository.allocateItemId(uid);

      // Intentionally insert invalid data directly
      // into the isolated Firestore emulator.
      await shoppingCollection.doc(malformedId).set({
        'name': 'Invalid Rice',
        'quantity': 'invalid',
        'unit': 'g',
        'isPurchased': false,
      });

      await _expectException<MalformedShoppingItemException>(() async {
        await _readServerSnapshot(repository, uid);
      }, 'Malformed document produces a typed exception');

      await _expectException<MalformedShoppingItemException>(
        () => repository.addItem(
          uid: uid,
          itemId: repository.allocateItemId(uid),
          name: 'Orange',
          quantity: 2.0,
          unit: 'pcs',
        ),
        'Malformed stored data blocks unsafe duplicate checks',
      );

      await repository.deleteItem(uid: uid, itemId: malformedId);

      final repairedSnapshot = await _readServerSnapshot(repository, uid);

      _check(
        repairedSnapshot.items.length == 5 &&
            repairedSnapshot.items.every((item) => item.id != malformedId),
        'Deleting malformed document restores readable list',
      );

      // ------------------------------------------
      // TEST 15: Authentication protection
      // ------------------------------------------

      await _expectException<StateError>(
        () => repository.addItem(
          uid: 'incorrect-user-id',
          itemId: 'test-item',
          name: 'Orange',
          quantity: 1.0,
          unit: 'pcs',
        ),
        'Repository rejects a mismatched authenticated UID',
      );

      // ==========================================
      // CLEAN UP SYNTHETIC SHOPPING ITEMS
      // ==========================================

      _log('Cleaning up synthetic shopping items...');

      for (final item in repairedSnapshot.items) {
        await repository.deleteItem(uid: uid, itemId: item.id);
      }

      final finalSnapshot = await _readServerSnapshot(repository, uid);

      _check(
        finalSnapshot.items.isEmpty,
        'All synthetic shopping items cleaned up',
      );

      // Verify that mutations are rejected after sign-out.
      await auth.signOut();

      await _expectException<StateError>(
        () => repository.addItem(
          uid: uid,
          itemId: 'signed-out-item',
          name: 'Orange',
          quantity: 1.0,
          unit: 'pcs',
        ),
        'Signed-out mutations are rejected',
      );

      _log('ALL ADVANCED REPOSITORY CHECKS PASSED');
    } catch (error, stackTrace) {
      _failed = true;

      _log('ERROR: $error');

      debugPrintStack(stackTrace: stackTrace);
    } finally {
      // Always attempt to sign out the emulator account.
      if (auth != null) {
        try {
          await auth.signOut();
        } catch (error) {
          _failed = true;
          _log('Sign-out failed: $error');
        }
      }

      if (mounted) {
        setState(() {
          _finished = true;
        });
      }
    }
  }

  // ==========================================
  // TEST RESULTS SCREEN
  // ==========================================

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        appBar: AppBar(title: const Text('Shopping Repository Tests')),
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  !_finished
                      ? 'Running tests...'
                      : _failed
                      ? 'TESTS FAILED'
                      : 'ALL TESTS PASSED',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: !_finished
                        ? Colors.blue
                        : _failed
                        ? Colors.red
                        : Colors.green,
                  ),
                ),
              ),
              const Divider(),
              Expanded(
                child: ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: _messages.length,
                  itemBuilder: (context, index) {
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(_messages[index]),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
