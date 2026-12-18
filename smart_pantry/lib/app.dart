import 'dart:async';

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
import 'features/expiration/providers/expiration_provider.dart';
import 'features/expiration/use_first_page.dart';
import 'features/pantry/pantry_page.dart';
import 'features/pantry/providers/pantry_provider.dart';
import 'features/pantry/purchase_to_pantry.dart';
import 'features/pantry/screens/add_food_screen.dart';
import 'features/pantry/screens/edit_food_screen.dart';
import 'features/pantry/screens/pantry_screen.dart';
import 'features/pantry/services/pantry_service.dart';
import 'features/recipes/meal_plan_repository.dart';
import 'features/recipes/recipe.dart';
import 'features/recipes/recipe_catalog.dart';
import 'features/recipes/recipe_matcher.dart';
import 'features/recipes/recipe_providers.dart';
import 'features/recipes/recipes_feature.dart';
import 'features/recipes/recipes_page.dart';
import 'features/shopping/shopping_firestore_page.dart';
import 'features/shopping/shopping_page.dart';
import 'features/shopping/shopping_stock.dart';
import 'models/food_item.dart';
import 'models/shopping_item.dart';
import 'providers/firebase_providers.dart';
import 'providers/shopping_providers.dart';
import 'theme/pantry_theme.dart';
import 'widgets/smart_pantry_mark.dart';

class SmartPantryApp extends StatelessWidget {
  const SmartPantryApp({this.authenticationEnabled = false, super.key});

  final bool authenticationEnabled;

  @override
  Widget build(BuildContext context) => authenticationEnabled
      ? const _SessionApp()
      : ProviderScope(child: _pantryApp(const _PantryShell()));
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
    // Keeps expiration reminders in sync on every screen, through sign-out and
    // account switches. Listening does not rebuild the app.
    ref.listen(expirationReminderSyncProvider, (_, _) {});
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

// Recipes use short units (g, ml, L). The pantry form saves full names (Grams,
// Milliliters, Liters), so convert them before matching.
FoodItem _withRecipeUnit(FoodItem item) => item.copyWith(
  unit: switch (normalizeShoppingUnit(item.unit)) {
    'l' => 'L',
    final unit => unit,
  },
);

class _DataStatus extends StatelessWidget {
  const _DataStatus({this.error, this.onRetry});

  /// Message to show instead of the loading indicator.
  final String? error;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 48),
    child: Column(
      children: switch (error) {
        null => const [CircularProgressIndicator()],
        final error => [
          Text(error, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          TextButton(onPressed: onRetry, child: const Text('Try again')),
        ],
      },
    ),
  );
}

class _PantryShell extends ConsumerStatefulWidget {
  const _PantryShell({this.user, this.auth});

  final FirebaseAuth? auth;

  final User? user;

  @override
  ConsumerState<_PantryShell> createState() => _PantryShellState();
}

class _PantryShellState extends ConsumerState<_PantryShell> {
  final _pantry = demoPantry();
  final _shopping = [...demoShopping];
  final _guestMealPlanner = MemoryMealPlanRepository();
  final _pendingPantryTransfers = <(String, String?)>{};
  int _selected = 0;
  int _nextShoppingId = 0;
  int _nextPantryId = 0;

  @override
  void dispose() {
    unawaited(_guestMealPlanner.dispose());
    super.dispose();
  }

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
    if (!currentItem.isPurchased) _addPurchasedToPantry(currentItem);

    return null;
  }

  void _deleteShoppingItem(ShoppingItem item) {
    setState(() {
      _shopping.removeWhere((shoppingItem) => shoppingItem.id == item.id);
    });
  }

  // Adds a checked-off shopping item to the pantry without leaving the list.
  // Missing details are filled in by pantryItemForPurchase; the message offers
  // Edit so the user can correct them.
  bool _isActivePurchaseAccount(String uid) =>
      mounted &&
      widget.user?.uid == uid &&
      widget.auth?.currentUser?.uid == uid;

  void _reportSkippedPantryTransfer(ShoppingItem item) {
    final user = widget.user;
    if (user == null || !_isActivePurchaseAccount(user.uid)) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '${item.name} was checked off. Pantry stock was unavailable, '
          'so the Pantry transfer was skipped.',
        ),
      ),
    );
  }

  Future<void> _addPurchasedToPantry(ShoppingItem item) async {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final uid = widget.user?.uid;

    if (uid == null) {
      final food = pantryItemForPurchase(item, pantry: _pantry);
      setState(
        () => _pantry.add(food.copyWith(id: 'purchased-${_nextPantryId++}')),
      );
      messenger.showSnackBar(
        SnackBar(content: Text('Added ${food.name} to your pantry.')),
      );
      return;
    }

    if (!_isActivePurchaseAccount(uid)) return;
    final purchaseId = item.purchaseId;
    final retry = purchaseId == null
        ? null
        : SnackBarAction(
            label: 'Retry',
            onPressed: () {
              if (_isActivePurchaseAccount(uid)) {
                unawaited(_addPurchasedToPantry(item));
              }
            },
          );
    final providers = ProviderScope.containerOf(context, listen: false);
    final pantryState = providers.read(pantryItemsProvider);
    final pantry = pantryState.isLoading ? null : pantryState.asData?.value;
    if (pantry == null) {
      final guidance = retry == null
          ? 'Add the item in Pantry when it is available.'
          : 'Retry when Pantry is available.';
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            '${item.name} was checked off. Pantry is unavailable. '
            '$guidance',
          ),
          action: retry,
        ),
      );
      return;
    }

    final transfer = (item.id, purchaseId);
    if (!_pendingPantryTransfers.add(transfer)) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'A Pantry save for ${item.name} is already in progress.',
          ),
        ),
      );
      return;
    }
    try {
      final service = providers.read(pantryServiceProvider);
      final food = pantryItemForPurchase(item, pantry: pantry);
      final saved = purchaseId == null
          ? await service.addFoodItem(food)
          : await service.addPurchasedFoodItem(food, purchaseId: purchaseId);
      if (!_isActivePurchaseAccount(uid)) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Added ${saved.name} to your pantry. '
            'Expires ${formatFoodDate(saved.expirationDate)}.',
          ),
          action: SnackBarAction(
            label: 'Edit',
            onPressed: () {
              if (!_isActivePurchaseAccount(uid)) return;
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => EditFoodScreen(item: saved),
                ),
              );
            },
          ),
        ),
      );
    } catch (error) {
      if (!_isActivePurchaseAccount(uid)) return;
      final guidance = retry == null
          ? 'Check Pantry before adding the item again.'
          : 'Retry to confirm the saved batch.';
      final message = error is PantryException && error.cause == null
          ? '${item.name} was checked off but could not be added to your '
                'pantry. ${pantryErrorMessage(error)}'
          : '${item.name} was checked off. The Pantry save could not be '
                'confirmed. $guidance';
      messenger.showSnackBar(SnackBar(content: Text(message), action: retry));
    } finally {
      _pendingPantryTransfers.remove(transfer);
    }
  }

  Future<void> _addMissingToSavedList(List<Ingredient> missing) async {
    final providers = ProviderScope.containerOf(context, listen: false);
    await addRecipeShortfalls(providers, widget.user!.uid, missing);
  }

  void _addMissing(List<Ingredient> missing) {
    setState(() {
      for (final ingredient in missing) {
        final index = _shopping.indexWhere(
          (item) =>
              !item.isPurchased &&
              normalizeName(item.name) == normalizeName(ingredient.name) &&
              normalizeShoppingUnit(item.unit) ==
                  normalizeShoppingUnit(ingredient.unit),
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
    });
  }

  // Guests use the in-memory demo data. Signed-in users use their saved pantry
  // and shopping list. Unavailable data is never shown as empty.
  Widget _buildPage(BuildContext context) {
    if (_selected == 4) {
      return widget.user == null
          ? RecipesFeature.guest(
              pantry: _pantry,
              mealPlanner: _guestMealPlanner,
              addMissing: _addMissing,
              onShoppingUpdated: () => _open(3),
            )
          : RecipesFeature(onShoppingUpdated: () => _open(3));
    }
    if (widget.user == null) {
      if (_selected == 0) {
        return _buildHome(
          context,
          AsyncData(_pantry),
          AsyncData(_shopping.where((item) => !item.isPurchased).length),
          AsyncData(
            matchRecipes(starterRecipes, _pantry.map(_withRecipeUnit).toList()),
          ),
        );
      }
      return _buildTab(_pantry);
    }
    // Not const, so a new calendar day also rebuilds the pantry cards.
    if (_selected == 1) return PantryScreen();
    return Consumer(
      builder: (context, ref, _) {
        final pantry = ref.watch(pantryItemsProvider);
        if (_selected == 0) {
          return _buildHome(
            context,
            pantry,
            ref.watch(shoppingUnpurchasedCountProvider),
            ref.watch(recipeMatchesProvider),
            onRetryPantry: () => ref.invalidate(pantryItemsProvider),
            onRetryShopping: () {
              final session = ref.read(shoppingSessionProvider).asData?.value;
              if (session == null) {
                ref.invalidate(shoppingSessionProvider);
              } else {
                ref.invalidate(shoppingItemsProvider(session));
              }
            },
            onRetryRecipes: () {
              if (ref.read(pantryItemsProvider).hasError) {
                ref.invalidate(pantryItemsProvider);
              } else {
                ref.invalidate(recipeMatchesProvider);
              }
            },
          );
        }
        if (_selected == 3) {
          final stock = switch (pantry) {
            AsyncValue(isLoading: true) => const ShoppingStock.loading(),
            AsyncData(:final value) => ShoppingStock.known(value),
            _ => const ShoppingStock.unavailable(),
          };
          return ShoppingFirestorePage.withStock(
            stock: stock,
            onPurchased: stock.isKnown
                ? _addPurchasedToPantry
                : _reportSkippedPantryTransfer,
          );
        }
        return pantry.when(
          skipLoadingOnRefresh: false,
          skipLoadingOnReload: pantry.retrying,
          loading: () => const _DataStatus(),
          error: (error, _) => _DataStatus(
            error: pantryErrorMessage(error),
            onRetry: () => ref.invalidate(pantryItemsProvider),
          ),
          data: _buildTab,
        );
      },
    );
  }

  Widget _buildHome(
    BuildContext context,
    AsyncValue<List<FoodItem>> pantry,
    AsyncValue<int?> shopping,
    AsyncValue<List<RecipeMatch>> recommendations, {
    VoidCallback? onRetryPantry,
    VoidCallback? onRetryShopping,
    VoidCallback? onRetryRecipes,
  }) {
    final user = widget.user;
    final items = pantry.isLoading ? null : pantry.asData?.value;
    final shoppingCount = shopping.isLoading ? null : shopping.asData?.value;
    final urgent = items?.where((item) => item.isExpiringSoon).toList()
      ?..sort((a, b) => a.expirationDate.compareTo(b.expirationDate));
    final preview = recommendations
        .when<({List<RecipeMatch> matches, Widget? status})>(
          skipLoadingOnRefresh: false,
          skipLoadingOnReload: false,
          data: (matches) => (matches: matches.take(3).toList(), status: null),
          loading: () => (
            matches: const [],
            status: const DashboardSectionStatus.loading(
              message: 'Loading recipe recommendations…',
            ),
          ),
          error: (_, _) => (
            matches: const [],
            status: DashboardSectionStatus.error(
              message: 'Could not load recipe recommendations.',
              onRetry: onRetryRecipes,
            ),
          ),
        );

    void openRecipe(RecipeMatch match) => showRecipe(
      context,
      match.recipe,
      user == null ? _addMissing : _addMissingToSavedList,
      sessionUid: user?.uid,
      guestPantry: user == null ? _pantry : null,
      onShoppingUpdated: () => _open(3),
    );

    return _DashboardProfile(
      user: user,
      auth: widget.auth,
      builder: (displayName) => DashboardPage(
        displayName: displayName,
        isDemo: user == null,
        pantryCount: items?.length,
        pantryStatus: items != null
            ? null
            : pantry.hasError && (!pantry.isLoading || pantry.retrying)
            ? DashboardSectionStatus.error(
                message: pantryErrorMessage(pantry.error!),
                onRetry: onRetryPantry,
              )
            : const DashboardSectionStatus.loading(
                message: 'Loading your pantry…',
              ),
        urgent: urgent ?? const [],
        shoppingCount: shoppingCount,
        shoppingStatus: shoppingCount != null
            ? null
            : shopping.hasError && !shopping.isLoading
            ? DashboardSectionStatus.error(
                message: 'Could not load your shopping count.',
                onRetry: onRetryShopping,
              )
            : const DashboardSectionStatus.loading(
                message: 'Loading your shopping count…',
              ),
        recommendations: preview.matches,
        recommendationStatus: preview.status,
        openRecipe: openRecipe,
        open: _open,
        onAddFood: user == null
            ? null
            : () {
                if (!context.mounted ||
                    widget.auth?.currentUser?.uid != user.uid) {
                  return;
                }
                Navigator.of(context).push(
                  MaterialPageRoute<bool>(
                    builder: (_) => const AddFoodScreen(),
                  ),
                );
              },
      ),
    );
  }

  Widget _buildTab(List<FoodItem> pantry) {
    return switch (_selected) {
      1 => PantryPage(
        items: pantry,
        consume: (item) => setState(() => _pantry.remove(item)),
      ),
      2 => UseFirstPage(items: pantry),
      3 => ShoppingPage(
        items: _shopping,
        pantry: pantry,
        toggle: _toggleShoppingItem,
        onAddItem: _addShoppingItem,
        onEditItem: _editShoppingItem,
        onDeleteItem: _deleteShoppingItem,
      ),
      _ => throw StateError('Unexpected tab index: $_selected'),
    };
  }

  @override
  Widget build(BuildContext context) {
    // Days remaining on every tab change at midnight or after a resume.
    ref.watch(calendarDayProvider);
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
                child: SizedBox(
                  width: double.infinity,
                  child: _buildPage(context),
                ),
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
