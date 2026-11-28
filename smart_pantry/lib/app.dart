import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'demo_data.dart';
import 'features/authentication/account_page.dart';
import 'features/authentication/auth_actions.dart';
import 'features/authentication/login_page.dart';
import 'features/authentication/profile_avatar.dart';
import 'features/authentication/profile_picture_store.dart';
import 'features/dashboard/dashboard_page.dart';
import 'features/expiration/use_first_page.dart';
import 'features/pantry/pantry_page.dart';
import 'features/recipes/recipe.dart';
import 'features/recipes/recipe_catalog.dart';
import 'features/recipes/recipe_matcher.dart';
import 'features/recipes/recipes_page.dart';
import 'features/shopping/shopping_page.dart';
import 'models/food_item.dart';
import 'models/shopping_item.dart';
import 'providers/firebase_providers.dart';
import 'theme/pantry_theme.dart';
import 'widgets/smart_pantry_mark.dart';

class SmartPantryApp extends StatelessWidget {
  const SmartPantryApp({this.authenticationEnabled = false, super.key});

  final bool authenticationEnabled;

  @override
  Widget build(BuildContext context) => authenticationEnabled
      ? const _SessionApp()
      : _pantryApp(const _PantryShell());
}

MaterialApp _pantryApp(Widget home, {Key? key}) => MaterialApp(
  key: key,
  title: 'Smart Pantry',
  debugShowCheckedModeBanner: false,
  theme: pantryTheme(),
  home: home,
);

class _SessionApp extends ConsumerStatefulWidget {
  const _SessionApp();

  @override
  ConsumerState<_SessionApp> createState() => _SessionAppState();
}

class _SessionAppState extends ConsumerState<_SessionApp> {
  bool _registering = false;

  Future<String?> _signup({
    required String fullName,
    required String email,
    required String password,
  }) async {
    setState(() => _registering = true);
    try {
      return await register(
        ref.read(firebaseAuthProvider),
        fullName: fullName,
        email: email,
        password: password,
      );
    } finally {
      if (mounted) setState(() => _registering = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(authStateProvider);
    return session.when(
      loading: () => _pantryApp(
        const Scaffold(body: Center(child: CircularProgressIndicator())),
        key: const ValueKey(('loading', null)),
      ),
      error: (error, _) => _pantryApp(
        Scaffold(
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('Could not load your account session.'),
                  if (error is FirebaseAuthException &&
                      error.code == 'network-request-failed')
                    const Text('Check your connection and try again.'),
                  TextButton(
                    onPressed: () => ref.invalidate(authStateProvider),
                    child: const Text('Try again'),
                  ),
                ],
              ),
            ),
          ),
        ),
        key: const ValueKey(('error', null)),
      ),
      data: (user) {
        if (user == null || _registering) {
          return _pantryApp(
            LoginPage(
              onLogin: ({required email, required password}) => signIn(
                ref.read(firebaseAuthProvider),
                email: email,
                password: password,
              ),
              onSignup: _signup,
              onPasswordReset: (email) =>
                  requestPasswordReset(ref.read(firebaseAuthProvider), email),
            ),
            key: const ValueKey(('signed-out', null)),
          );
        }

        // Recreate the navigator and shell on every UID change. No old route or
        // in-memory feature state can survive a sign-out or account switch.
        return _pantryApp(
          _PantryShell(user: user, auth: ref.read(firebaseAuthProvider)),
          key: ValueKey(('signed-in', user.uid)),
        );
      },
      skipLoadingOnRefresh: session.retrying,
      skipLoadingOnReload: session.retrying,
    );
  }
}

// Profile changes update the greeting without changing the auth route.
class _DashboardProfile extends StatefulWidget {
  const _DashboardProfile({
    required this.user,
    required this.auth,
    required this.builder,
  });

  final User? user;
  final FirebaseAuth? auth;
  final Widget Function(String? displayName) builder;

  @override
  State<_DashboardProfile> createState() => _DashboardProfileState();
}

class _DashboardProfileState extends State<_DashboardProfile> {
  late final _profiles = widget.auth?.userChanges();

  @override
  Widget build(BuildContext context) => StreamBuilder<User?>(
    stream: _profiles,
    initialData: widget.user,
    builder: (context, snapshot) {
      final profile = snapshot.data;
      return widget.builder(
        profile?.uid == widget.user?.uid ? profile?.displayName : null,
      );
    },
  );
}

class _PantryShell extends StatefulWidget {
  const _PantryShell({this.user, this.auth});

  final FirebaseAuth? auth;

  final User? user;

  @override
  State<_PantryShell> createState() => _PantryShellState();
}

class _PantryShellState extends State<_PantryShell> {
  final _pantry = demoPantry();
  final _shopping = [...demoShopping];
  int _selected = 0;
  int _nextShoppingId = 0;

  void _open(int index) => setState(() => _selected = index);
  ShoppingItem? _findDuplicateShoppingItem(
    String name,
    String unit, {
    String? excludeId,
  }) {
    for (final item in _shopping) {
      if (!item.isPurchased &&
          item.id != excludeId &&
          normalizeName(item.name) == normalizeName(name) &&
          normalizeShoppingUnit(item.unit) == normalizeShoppingUnit(unit)) {
        return item;
      }
    }

    return null;
  }

  ShoppingItem? _addShoppingItem(String name, double quantity, String unit) {
    final duplicate = _findDuplicateShoppingItem(name, unit);

    if (duplicate != null) {
      return duplicate;
    }

    setState(() {
      _shopping.add(
        ShoppingItem('manual-${_nextShoppingId++}', name, quantity, unit),
      );
    });

    return null;
  }

  ShoppingItem? _editShoppingItem(
    ShoppingItem item,
    String name,
    double quantity,
    String unit,
  ) {
    final index = _shopping.indexWhere(
      (shoppingItem) => shoppingItem.id == item.id,
    );

    if (index == -1) return null;

    if (!_shopping[index].isPurchased) {
      final duplicate = _findDuplicateShoppingItem(
        name,
        unit,
        excludeId: item.id,
      );

      if (duplicate != null) {
        return duplicate;
      }
    }

    setState(() {
      _shopping[index] = _shopping[index].copyWith(
        name: name,
        quantity: quantity,
        unit: unit,
      );
    });

    return null;
  }
  ShoppingItem? _toggleShoppingItem(ShoppingItem item) {
  final index = _shopping.indexWhere(
    (shoppingItem) => shoppingItem.id == item.id,
  );

  if (index == -1) return null;

  final currentItem = _shopping[index];

  if (currentItem.isPurchased) {
    final duplicate = _findDuplicateShoppingItem(
      currentItem.name,
      currentItem.unit,
      excludeId: currentItem.id,
    );

    if (duplicate != null) {
      return duplicate;
    }
  }

  setState(() {
    _shopping[index] = currentItem.toggle();
  });

  return null;
}

  void _deleteShoppingItem(ShoppingItem item) {
    setState(() {
      _shopping.removeWhere((shoppingItem) => shoppingItem.id == item.id);
    });
  }

  void _addMissing(List<Ingredient> missing) {
    setState(() {
      for (final ingredient in missing) {
        final index = _shopping.indexWhere(
          (item) =>
              !item.isPurchased &&
              normalizeName(item.name) == normalizeName(ingredient.name) &&
              item.unit == ingredient.unit,
        );
        if (index == -1) {
          _shopping.add(
            ShoppingItem(
              'recipe-${_nextShoppingId++}',
              ingredient.name,
              ingredient.quantity,
              ingredient.unit,
            ),
          );
        } else if (_shopping[index].quantity < ingredient.quantity) {
          _shopping[index] = ShoppingItem(
            _shopping[index].id,
            ingredient.name,
            ingredient.quantity,
            ingredient.unit,
          );
        }
      }
      _selected = 3;
    });
  }

  @override
  Widget build(BuildContext context) {
    final urgent = _pantry.where((item) => item.isExpiringSoon).toList()
      ..sort((a, b) => a.expirationDate.compareTo(b.expirationDate));
    final recommendations = matchRecipes(starterRecipes, _pantry);

    void openRecipe(RecipeMatch match) =>
        showRecipe(context, match, _addMissing);

    final page = switch (_selected) {
      0 => _DashboardProfile(
        user: widget.user,
        auth: widget.auth,
        builder: (displayName) => DashboardPage(
          displayName: displayName,
          pantryCount: _pantry.length,
          urgent: urgent,
          shoppingCount: _shopping.where((item) => !item.isPurchased).length,
          recommendations: recommendations,
          openRecipe: openRecipe,
          open: _open,
        ),
      ),
      1 => PantryPage(
        items: _pantry,
        consume: (item) => setState(() => _pantry.remove(item)),
      ),
      2 => UseFirstPage(items: _pantry),
      3 => ShoppingPage(
        items: _shopping,
        pantry: _pantry,
        toggle: _toggleShoppingItem,
        onAddItem: _addShoppingItem,
        onEditItem: _editShoppingItem,
        onDeleteItem: _deleteShoppingItem,
      ),
      _ => RecipesPage(matches: recommendations, onOpen: openRecipe),
    };

    return PopScope<Object?>(
      canPop: _selected == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _selected != 0) _open(0);
      },
      child: Scaffold(
        appBar: AppBar(
          toolbarHeight: 60,
          title: const Row(
            children: [
              SmartPantryMark(size: 34),
              SizedBox(width: 10),
              Flexible(
                child: Text(
                  'Smart Pantry',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: editorial,
                ),
              ),
            ],
          ),
          actions: [
            IconButton(
              tooltip: 'Account',
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => AccountPage(user: widget.user),
                ),
              ),
              icon: switch (widget.user) {
                final user? => _DashboardProfile(
                  user: user,
                  auth: widget.auth,
                  builder: (displayName) => Consumer(
                    builder: (context, ref, _) => ProfileAvatar(
                      radius: 15,
                      initials: profileInitials(displayName),
                      picture: ref
                          .watch(profilePictureProvider(user.uid))
                          .value,
                    ),
                  ),
                ),
                null => const Icon(Icons.account_circle_outlined),
              },
            ),
            const SizedBox(width: 8),
          ],
        ),
        body: SafeArea(
          child: SingleChildScrollView(
            key: ValueKey(_selected),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 740),
                child: SizedBox(width: double.infinity, child: page),
              ),
            ),
          ),
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _selected,
          onDestinationSelected: _open,
          labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.home_outlined),
              label: 'Home',
            ),
            NavigationDestination(
              icon: Icon(Icons.kitchen_outlined),
              label: 'Pantry',
            ),
            NavigationDestination(
              icon: Icon(Icons.schedule),
              label: 'Use first',
            ),
            NavigationDestination(
              icon: Icon(Icons.shopping_basket_outlined),
              label: 'Shopping',
            ),
            NavigationDestination(
              icon: Icon(Icons.restaurant_menu),
              label: 'Recipes',
            ),
          ],
        ),
      ),
    );
  }
}
