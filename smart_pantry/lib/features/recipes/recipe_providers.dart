import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/firebase_providers.dart';
import '../../providers/shopping_providers.dart';
import '../pantry/providers/pantry_provider.dart';
import 'meal_plan_repository.dart';
import 'recipe.dart';
import 'recipe_catalog.dart';
import 'recipe_matcher.dart';

final recipeCatalogProvider = Provider<List<Recipe>>((ref) => recipeCatalog);

/// Signed-in recommendations. Guests supply their own demo pantry to the UI.
final recipeMatchesProvider =
    Provider.autoDispose<AsyncValue<List<RecipeMatch>>>(
      (ref) => ref
          .watch(authStateProvider)
          .when(
            skipLoadingOnRefresh: false,
            data: (user) {
              if (user == null) return const AsyncData([]);
              final catalog = ref.watch(recipeCatalogProvider);
              return ref
                  .watch(pantryItemsProvider)
                  .when(
                    skipLoadingOnRefresh: false,
                    data: (items) => AsyncData(matchRecipes(catalog, items)),
                    error: AsyncError.new,
                    loading: AsyncLoading.new,
                  );
            },
            error: AsyncError.new,
            loading: AsyncLoading.new,
          ),
    );

final mealPlanRepositoryProvider = Provider.family<MealPlanRepository, String>((
  ref,
  uid,
) {
  final firestore = ref.watch(firestoreProvider);
  final auth = ref.watch(firebaseAuthProvider);
  return FirestoreMealPlanRepository(
    firestore: firestore,
    uid: uid,
    isActive: () => auth.currentUser?.uid == uid,
  );
});

typedef MealPlanWeek = ({MealPlanRepository repository, DateTime monday});

final mealPlanWeekProvider = StreamProvider.autoDispose
    .family<List<PlannedMeal>, MealPlanWeek>(
      (ref, week) => week.repository.watchWeek(week.monday),
      retry: (_, _) => null,
    );

/// Reuses Member 4's session guard and retry-safe quantity merge.
Future<void> addRecipeShortfalls(
  ProviderContainer container,
  String uid,
  List<Ingredient> shortfalls,
) async {
  final session = container.read(shoppingSessionProvider);
  final active = session.asData?.value;
  if (session.isLoading || active == null || active.uid != uid) {
    throw const ShoppingSessionInactiveException();
  }
  final mutation = container.listen(
    shoppingMutationControllerProvider(active),
    (_, _) {},
    onError: (error, stackTrace) {
      // An account switch also invalidates this keep-alive listener. The
      // in-flight mutation reports the session failure to its original caller.
      if (error is! ShoppingSessionInactiveException) {
        Zone.current.handleUncaughtError(error, stackTrace);
      }
    },
  );
  try {
    await mutation.read().addMissingIngredients(ingredients: shortfalls);
  } finally {
    mutation.close();
  }
}
