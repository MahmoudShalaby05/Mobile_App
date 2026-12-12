import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/food_item.dart';
import '../../providers/firebase_providers.dart';
import '../pantry/providers/pantry_provider.dart';
import 'meal_plan_repository.dart';
import 'recipe_matcher.dart';
import 'recipe_providers.dart';
import 'recipes_page.dart';
import 'weekly_meal_planner_page.dart';

/// Embed in the Recipes tab's scroll view. The shell owns tab navigation.
class RecipesFeature extends ConsumerWidget {
  const RecipesFeature({this.onShoppingUpdated, super.key})
    : _guestPantry = null,
      _guestPlanner = null,
      _guestAddMissing = null;

  const RecipesFeature.guest({
    required List<FoodItem> pantry,
    required MealPlanRepository mealPlanner,
    AddRecipeIngredients? addMissing,
    this.onShoppingUpdated,
    super.key,
  }) : _guestPantry = pantry,
       _guestPlanner = mealPlanner,
       _guestAddMissing = addMissing;

  final List<FoodItem>? _guestPantry;
  final MealPlanRepository? _guestPlanner;
  final AddRecipeIngredients? _guestAddMissing;
  final VoidCallback? onShoppingUpdated;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final guestPantry = _guestPantry;
    if (guestPantry != null) {
      return _browser(
        context,
        matchRecipes(ref.watch(recipeCatalogProvider), guestPantry),
        _guestPlanner!,
        _guestAddMissing,
      );
    }
    return ref
        .watch(authStateProvider)
        .when(
          skipLoadingOnRefresh: false,
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, _) => const Text('Could not check your session.'),
          data: (user) {
            if (user == null) {
              return const Text(
                'Sign in to use your saved pantry and meal plans.',
              );
            }
            final uid = user.uid;
            return ref
                .watch(recipeMatchesProvider)
                .when(
                  skipLoadingOnRefresh: false,
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (_, _) => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Could not load pantry recommendations.'),
                      TextButton(
                        onPressed: () => ref.invalidate(pantryItemsProvider),
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                  data: (matches) {
                    final container = ProviderScope.containerOf(
                      context,
                      listen: false,
                    );
                    return _browser(
                      context,
                      matches,
                      ref.watch(mealPlanRepositoryProvider(uid)),
                      (ingredients) =>
                          addRecipeShortfalls(container, uid, ingredients),
                      sessionUid: uid,
                    );
                  },
                );
          },
        );
  }

  Widget _browser(
    BuildContext context,
    List<RecipeMatch> matches,
    MealPlanRepository repository,
    AddRecipeIngredients? addMissing, {
    String? sessionUid,
  }) {
    Widget guard(Widget child) => sessionUid == null
        ? child
        : _RecipeSessionGuard(uid: sessionUid, child: child);

    return RecipesPage(
      key: ValueKey(sessionUid),
      matches: matches,
      onOpen: (match) async {
        var shoppingUpdated = false;
        await showRecipe(
          context,
          match,
          addMissing == null
              ? null
              : (ingredients) async {
                  await addMissing(ingredients);
                  shoppingUpdated = true;
                },
          guard: guard,
        );
        if (context.mounted && shoppingUpdated) onShoppingUpdated?.call();
      },
      onPlanner: () => Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => guard(
            WeeklyMealPlannerPage(
              repository: repository,
              matches: matches,
              guard: guard,
            ),
          ),
        ),
      ),
    );
  }
}

class _RecipeSessionGuard extends ConsumerWidget {
  const _RecipeSessionGuard({required this.uid, required this.child});

  final String uid;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(authStateProvider);
    if (!session.isLoading && session.asData?.value?.uid == uid) return child;
    return Scaffold(
      appBar: AppBar(),
      body: const Center(child: Text('This recipe session has ended.')),
    );
  }
}
