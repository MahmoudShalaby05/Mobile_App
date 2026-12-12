import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:smart_pantry/demo_data.dart';
import 'package:smart_pantry/features/pantry/providers/pantry_provider.dart';
import 'package:smart_pantry/features/recipes/recipes.dart';
import 'package:smart_pantry/features/shopping/shopping_firestore_page.dart';
import 'package:smart_pantry/models/food_item.dart';
import 'package:smart_pantry/models/shopping_item.dart';
import 'package:smart_pantry/providers/firebase_providers.dart';
import 'package:smart_pantry/theme/pantry_theme.dart';

const _useEmulators = bool.fromEnvironment('RECIPES_FIREBASE_EMULATORS');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  FirebaseAuth? auth;
  FirebaseFirestore? firestore;
  if (_useEmulators) {
    if (!kDebugMode ||
        kIsWeb ||
        defaultTargetPlatform != TargetPlatform.android) {
      throw UnsupportedError('Use an Android debug emulator for this preview.');
    }
    final app = await Firebase.initializeApp(
      demoProjectId: 'demo-smart-pantry',
    );
    auth = FirebaseAuth.instanceFor(app: app);
    firestore = FirebaseFirestore.instanceFor(app: app);
    await auth.useAuthEmulator('10.0.2.2', 19099);
    firestore.settings = const Settings(persistenceEnabled: false);
    firestore.useFirestoreEmulator('10.0.2.2', 18080);
  }
  runApp(
    ProviderScope(
      overrides: [
        if (auth != null) firebaseAuthProvider.overrideWithValue(auth),
        if (firestore != null) firestoreProvider.overrideWithValue(firestore),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: pantryTheme(),
        home: const _Preview(),
      ),
    ),
  );
}

class _Preview extends ConsumerStatefulWidget {
  const _Preview();

  @override
  ConsumerState<_Preview> createState() => _PreviewState();
}

class _PreviewState extends ConsumerState<_Preview> {
  final _guestPlanner = MemoryMealPlanRepository();
  final _pantry = demoPantry();
  final _shopping = <ShoppingItem>[];
  bool _shoppingSelected = false;
  bool _connecting = false;

  @override
  void dispose() {
    _guestPlanner.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final user = _useEmulators
        ? ref.watch(authStateProvider).asData?.value
        : null;
    final signedIn = user != null;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Smart Pantry · Recipes'),
        actions: [
          if (_useEmulators)
            IconButton(
              tooltip: signedIn
                  ? 'Sign out of emulator account'
                  : 'Create emulator demo account',
              onPressed: _connecting ? null : () => _changeSession(signedIn),
              icon: Icon(signedIn ? Icons.logout : Icons.person_add_alt),
            ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          key: ValueKey((user?.uid, _shoppingSelected)),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.all(16),
          child: _connecting
              ? const Center(child: CircularProgressIndicator())
              : _shoppingSelected
              ? signedIn
                    ? ShoppingFirestorePage(
                        pantry: ref.watch(pantryItemsProvider).value ?? [],
                      )
                    : _guestShoppingList()
              : signedIn
              ? RecipesFeature(onShoppingUpdated: _openShopping)
              : RecipesFeature.guest(
                  pantry: _pantry,
                  mealPlanner: _guestPlanner,
                  addMissing: _addToGuestList,
                  onShoppingUpdated: _openShopping,
                ),
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _shoppingSelected ? 1 : 0,
        onDestinationSelected: (index) =>
            setState(() => _shoppingSelected = index == 1),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.restaurant_menu),
            label: 'Recipes',
          ),
          NavigationDestination(
            icon: Icon(Icons.shopping_basket_outlined),
            label: 'Shopping',
          ),
        ],
      ),
    );
  }

  void _openShopping() => setState(() => _shoppingSelected = true);

  void _addToGuestList(List<Ingredient> ingredients) {
    setState(() {
      for (final ingredient in ingredients) {
        final index = _shopping.indexWhere(
          (item) =>
              normalizeName(item.name) == normalizeName(ingredient.name) &&
              normalizeShoppingUnit(item.unit) ==
                  normalizeShoppingUnit(ingredient.unit),
        );
        if (index < 0) {
          _shopping.add(
            ShoppingItem(
              ingredient.name,
              ingredient.name,
              ingredient.quantity,
              ingredient.unit,
            ),
          );
        } else {
          _shopping[index] = _shopping[index].copyWith(
            quantity: max(_shopping[index].quantity, ingredient.quantity),
          );
        }
      }
    });
  }

  Widget _guestShoppingList() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('Shopping list', style: editorial.copyWith(fontSize: 34)),
      if (_shopping.isEmpty)
        const Text('Add missing ingredients from a recipe.'),
      for (final item in _shopping)
        ListTile(
          title: Text(item.name),
          trailing: Text('${recipeQuantityLabel(item.quantity)} ${item.unit}'),
        ),
    ],
  );

  Future<void> _changeSession(bool signedIn) async {
    setState(() => _connecting = true);
    try {
      final auth = ref.read(firebaseAuthProvider);
      if (signedIn) {
        await auth.signOut();
      } else {
        final stamp = DateTime.now().microsecondsSinceEpoch;
        await auth.createUserWithEmailAndPassword(
          email: 'recipes-preview-$stamp@example.test',
          password: 'EmulatorDemo42!',
        );
        final pantry = ref.read(pantryServiceProvider);
        for (final item in _pantry) {
          await pantry.addFoodItem(item);
        }
      }
      if (mounted) setState(() => _shoppingSelected = false);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Check that the local Firebase emulators are running.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _connecting = false);
    }
  }
}
