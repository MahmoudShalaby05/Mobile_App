import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_pantry/features/pantry/pantry.dart';
import 'package:smart_pantry/providers/firebase_providers.dart';
import 'package:smart_pantry/theme/pantry_theme.dart';

import 'support/pantry_test_harness.dart';

/// Auth fake that also exposes auth state changes for provider tests.
/// The single-subscription controller buffers events until listened to.
class _StreamAuth extends Fake implements FirebaseAuth {
  _StreamAuth(this.currentUser) {
    _states.add(currentUser);
  }

  final _states = StreamController<User?>();

  @override
  User? currentUser;

  void signIn(User? user) {
    currentUser = user;
    _states.add(user);
  }

  @override
  Stream<User?> authStateChanges() => _states.stream;
}

/// Store whose writes can be held open or made to fail.
class _ControlledStore extends MemoryPantryDocumentStore {
  Completer<void>? gate;
  Object? failure;
  int adds = 0;
  int deletes = 0;

  Future<void> _wait() async {
    if (gate != null) await gate!.future;
    if (failure != null) throw failure!;
  }

  @override
  Future<String> add(String uid, Map<String, dynamic> data) async {
    adds++;
    await _wait();
    return super.add(uid, data);
  }

  @override
  Future<void> set(String uid, String id, Map<String, dynamic> data) async {
    await _wait();
    return super.set(uid, id, data);
  }

  @override
  Future<void> delete(String uid, String id) async {
    deletes++;
    await _wait();
    return super.delete(uid, id);
  }
}

void _tallView(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
}

Widget _screen(Widget child) => MaterialApp(theme: pantryTheme(), home: child);

Widget _pantry() => _screen(
  const Scaffold(body: SingleChildScrollView(child: PantryScreen())),
);

Future<void> _fillAddForm(WidgetTester tester, String name) async {
  await tester.enterText(find.widgetWithText(TextFormField, 'Food name'), name);
  await tester.enterText(find.widgetWithText(TextFormField, 'Quantity'), '2');
  await tester.tap(find.text('Choose date'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('OK'));
  await tester.pumpAndSettle();
}

void main() {
  late _ControlledStore store;
  late _StreamAuth auth;
  late PantryService service;

  setUp(() {
    store = _ControlledStore();
    auth = _StreamAuth(FakeAuthUser('user-a'));
    service = PantryService.fromStore(auth: auth, store: store);
  });

  group('Add food', () {
    testWidgets('a failed save shows the error and re-enables the form', (
      tester,
    ) async {
      _tallView(tester);
      store.failure = const PantryException('Pantry is offline.');
      await tester.pumpWidget(
        ProviderScope(
          overrides: [pantryServiceProvider.overrideWithValue(service)],
          child: _screen(const AddFoodScreen()),
        ),
      );
      await _fillAddForm(tester, 'Yogurt');
      await tester.ensureVisible(find.text('Save item'));
      await tester.tap(find.text('Save item'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Pantry is offline.'), findsOneWidget);
      expect(find.text('Save item'), findsOneWidget);
      expect(find.byType(AddFoodScreen), findsOneWidget);
      expect(await service.getFoodItems(), isEmpty);
    });

    testWidgets('an unexpected error is reported, never claimed as saved', (
      tester,
    ) async {
      _tallView(tester);
      store.failure = StateError('socket closed');
      await tester.pumpWidget(
        ProviderScope(
          overrides: [pantryServiceProvider.overrideWithValue(service)],
          child: _screen(const AddFoodScreen()),
        ),
      );
      await _fillAddForm(tester, 'Yogurt');
      await tester.ensureVisible(find.text('Save item'));
      await tester.tap(find.text('Save item'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.textContaining('Saved'), findsNothing);
      expect(find.text(pantryErrorMessage(StateError('x'))), findsOneWidget);
    });

    testWidgets('prevents duplicate submissions while saving', (tester) async {
      _tallView(tester);
      store.gate = Completer<void>();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [pantryServiceProvider.overrideWithValue(service)],
          child: _screen(const AddFoodScreen()),
        ),
      );
      await _fillAddForm(tester, 'Yogurt');
      await tester.ensureVisible(find.text('Save item'));
      await tester.tap(find.text('Save item'));
      await tester.pump();
      expect(find.text('Saving…'), findsOneWidget);
      await tester.tap(find.text('Saving…'), warnIfMissed: false);
      await tester.pump();
      expect(store.adds, 1);

      store.gate!.complete();
      await tester.pumpAndSettle();
      expect(await service.getFoodItems(), hasLength(1));
    });
  });

  group('Edit food', () {
    testWidgets('prefills every field and saves changes', (tester) async {
      _tallView(tester);
      final saved = await service.addFoodItem(
        testFoodItem(
          name: 'Cheese',
          quantity: 250,
          unit: 'Grams',
          location: 'Refrigerator',
          notes: 'Cheddar',
        ),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [pantryServiceProvider.overrideWithValue(service)],
          child: _screen(EditFoodScreen(item: saved)),
        ),
      );

      expect(find.widgetWithText(TextFormField, 'Cheese'), findsOneWidget);
      expect(find.widgetWithText(TextFormField, '250'), findsOneWidget);
      expect(find.widgetWithText(TextFormField, 'Cheddar'), findsOneWidget);
      expect(find.text('Grams'), findsOneWidget);
      expect(find.text('Dairy'), findsOneWidget);
      expect(find.text(formatFoodDate(saved.expirationDate)), findsOneWidget);

      await tester.enterText(find.widgetWithText(TextFormField, '250'), '0');
      await tester.ensureVisible(find.text('Save changes'));
      await tester.tap(find.text('Save changes'));
      await tester.pump();
      expect(find.text('Enter a quantity greater than zero'), findsOneWidget);

      await tester.enterText(find.widgetWithText(TextFormField, '0'), '100');
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();

      final items = await service.getFoodItems();
      expect(items.single.id, saved.id);
      expect(items.single.quantity, 100);
      expect(items.single.notes, 'Cheddar');
      expect(items.single.dateAdded, saved.dateAdded);
    });

    testWidgets('opens the date picker for a long-expired item', (
      tester,
    ) async {
      _tallView(tester);
      final old = testFoodItem(
        id: 'old',
        name: 'Jam',
      ).copyWith(expirationDate: DateTime(DateTime.now().year - 3, 1, 1));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [pantryServiceProvider.overrideWithValue(service)],
          child: _screen(EditFoodScreen(item: old)),
        ),
      );
      await tester.tap(find.text('Choose date'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('OK'), findsOneWidget);
    });
  });

  group('Delete food', () {
    testWidgets('blocks a second delete while one is running', (tester) async {
      final saved = await service.addFoodItem(testFoodItem(name: 'Milk'));
      store.gate = Completer<void>();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            firebaseAuthProvider.overrideWithValue(auth),
            pantryServiceProvider.overrideWithValue(service),
          ],
          child: _pantry(),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Delete ${saved.name}'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pump();

      expect(find.byTooltip('Delete Milk'), findsNothing);
      expect(find.byTooltip('Deleting Milk'), findsOneWidget);

      store.gate!.complete();
      await tester.pumpAndSettle();
      expect(store.deletes, 1);
      expect(find.text('Milk'), findsNothing);
      expect(find.text('Your pantry is empty.'), findsOneWidget);
    });

    testWidgets('cancel keeps the item and a failure is reported', (
      tester,
    ) async {
      await service.addFoodItem(testFoodItem(name: 'Milk'));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            firebaseAuthProvider.overrideWithValue(auth),
            pantryServiceProvider.overrideWithValue(service),
          ],
          child: _pantry(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Delete Milk'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(store.deletes, 0);

      store.failure = const PantryException(
        'You can only access your own pantry.',
      );
      await tester.tap(find.byTooltip('Delete Milk'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();
      expect(find.text('You can only access your own pantry.'), findsOneWidget);
      expect(find.text('Milk'), findsOneWidget);
      expect(find.byTooltip('Delete Milk'), findsOneWidget);
    });
  });

  group('Pantry screen', () {
    testWidgets('adding through the screen updates the live list', (
      tester,
    ) async {
      _tallView(tester);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            firebaseAuthProvider.overrideWithValue(auth),
            pantryServiceProvider.overrideWithValue(service),
          ],
          child: _pantry(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Your pantry is empty.'), findsOneWidget);

      await tester.tap(find.text('Add food'));
      await tester.pumpAndSettle();
      await _fillAddForm(tester, 'Bread');
      await tester.ensureVisible(find.text('Save item'));
      await tester.tap(find.text('Save item'));
      await tester.pumpAndSettle();

      expect(find.byType(AddFoodScreen), findsNothing);
      expect(find.text('Bread'), findsOneWidget);
    });

    testWidgets('search text survives leaving and reopening the screen', (
      tester,
    ) async {
      final container = ProviderContainer(
        overrides: [
          firebaseAuthProvider.overrideWithValue(auth),
          pantryItemsProvider.overrideWith(
            (ref) => Stream.value([testFoodItem(id: '1', name: 'Milk')]),
          ),
        ],
      );
      // The app only shows the pantry once a user is signed in.
      final session = container.listen(authStateProvider, (_, _) {});
      await tester.runAsync(() => container.read(authStateProvider.future));
      container.read(pantrySearchQueryProvider.notifier).setQuery('zzz');

      await tester.pumpWidget(
        UncontrolledProviderScope(container: container, child: _pantry()),
      );
      await tester.pump();

      expect(find.widgetWithText(TextField, 'zzz'), findsOneWidget);
      expect(find.text('No matching items.'), findsOneWidget);
      await tester.tap(find.byTooltip('Clear search'));
      await tester.pump();
      expect(container.read(pantrySearchQueryProvider), '');
      expect(find.text('Milk'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      session.close();
      container.dispose();
    });

    testWidgets('storage filter and name sort update the list', (tester) async {
      _tallView(tester);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            pantryItemsProvider.overrideWith(
              (ref) => Stream.value([
                testFoodItem(
                  id: '1',
                  name: 'Peas',
                  location: 'Freezer',
                  days: 1,
                ),
                testFoodItem(
                  id: '2',
                  name: 'Apple',
                  location: 'Refrigerator',
                  days: 9,
                ),
                testFoodItem(
                  id: '3',
                  name: 'Corn',
                  location: 'Freezer',
                  days: 4,
                ),
              ]),
            ),
          ],
          child: _pantry(),
        ),
      );
      await tester.pump();

      List<String> names() => tester
          .widgetList<FoodItemCard>(find.byType(FoodItemCard))
          .map((card) => card.item.name)
          .toList();

      expect(names(), ['Peas', 'Corn', 'Apple']);
      await tester.tap(find.widgetWithText(FilterChip, 'Freezer'));
      await tester.pump();
      expect(names(), ['Peas', 'Corn']);

      await tester.tap(find.text('Expiration date (earliest first)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Name A–Z').last);
      await tester.pumpAndSettle();
      expect(names(), ['Corn', 'Peas']);
    });

    testWidgets('without a configured Firebase it explains and blocks adding', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            firebaseAuthProvider.overrideWith(
              (ref) => throw FirebaseException(plugin: 'core', code: 'no-app'),
            ),
          ],
          child: _pantry(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(pantryUnavailableMessage), findsOneWidget);
      final add = tester.widget<FilledButton>(
        find.ancestor(
          of: find.text('Add food'),
          matching: find.byWidgetPredicate((w) => w is FilledButton),
        ),
      );
      expect(add.onPressed, isNull);
    });

    testWidgets('signed-out users are asked to sign in', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            firebaseAuthProvider.overrideWithValue(_StreamAuth(null)),
          ],
          child: _pantry(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Sign in to manage pantry items.'), findsOneWidget);
    });
  });

  group('Providers and service', () {
    test('view state resets when a different user signs in', () async {
      final container = ProviderContainer(
        overrides: [firebaseAuthProvider.overrideWithValue(auth)],
      );
      addTearDown(container.dispose);
      final sub = container.listen(authStateProvider, (_, _) {});
      addTearDown(sub.close);
      await container.read(authStateProvider.future);

      container.read(pantrySearchQueryProvider.notifier).setQuery('milk');
      container.read(selectedCategoryProvider.notifier).select('Dairy');
      container
          .read(selectedStorageLocationProvider.notifier)
          .select('Freezer');
      container.read(pantrySortProvider.notifier).select(PantrySort.name);

      auth.signIn(FakeAuthUser('user-b'));
      await Future<void>.delayed(Duration.zero);

      expect(container.read(pantrySearchQueryProvider), '');
      expect(container.read(selectedCategoryProvider), isNull);
      expect(container.read(selectedStorageLocationProvider), isNull);
      expect(container.read(pantrySortProvider), PantrySort.expirationDate);
    });

    test(
      'one malformed document does not hide the rest of the pantry',
      () async {
        await service.addFoodItem(testFoodItem(name: 'Milk'));
        await store.set('user-a', 'broken', {'name': 'Ghost'});

        expect((await service.getFoodItems()).map((i) => i.name), ['Milk']);
        final watched = await service.watchFoodItems().first;
        expect(watched.map((i) => i.name), ['Milk']);
      },
    );

    test('malformed optional fields are read as absent', () async {
      await store.set('user-a', 'rice', {
        'name': 'Rice',
        'quantity': 1,
        'unit': 'Kilograms',
        'category': 'Grains',
        'location': 'Pantry/Cupboard',
        'expirationDate': DateTime(2027),
        'dateAdded': 'not a date',
        'notes': 42,
      });
      final item = (await service.getFoodItems()).single;
      expect(item.name, 'Rice');
      expect(item.dateAdded, isNull);
      expect(item.notes, isNull);
    });

    test('invalid items are rejected as PantryException', () {
      expect(
        service.addFoodItem(testFoodItem(name: '  ')),
        throwsA(isA<PantryException>()),
      );
    });

    test('equal sort keys keep a stable, deterministic order', () {
      final same = DateTime(2027, 1, 1);
      final items = [
        testFoodItem(id: 'b', name: 'Bean').copyWith(expirationDate: same),
        testFoodItem(id: 'a', name: 'apple').copyWith(expirationDate: same),
        testFoodItem(id: 'c', name: 'Apple').copyWith(expirationDate: same),
      ];
      expect(applyPantryView(items: items).map((i) => i.id), ['a', 'c', 'b']);
      expect(
        applyPantryView(items: items, sort: PantrySort.name).map((i) => i.id),
        ['a', 'c', 'b'],
      );
    });
  });
}
