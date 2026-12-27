import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/food_item.dart';
import '../../providers/firebase_providers.dart';
import '../../theme/pantry_theme.dart';
import '../../widgets/pantry_widgets.dart';
import '../pantry/providers/pantry_provider.dart';
import '../pantry/services/pantry_service.dart';
import 'recipe.dart';
import 'recipe_matcher.dart';
import 'recipe_note_section.dart';
import 'recipe_note_store.dart';
import 'recipe_presentation.dart';

typedef AddRecipeIngredients = FutureOr<void> Function(List<Ingredient>);

class RecipesPage extends StatefulWidget {
  const RecipesPage({
    required this.matches,
    required this.onOpen,
    this.onPlanner,
    this.onAssistant,
    super.key,
  });

  final List<RecipeMatch> matches;
  final ValueChanged<RecipeMatch> onOpen;
  final VoidCallback? onPlanner;
  final VoidCallback? onAssistant;

  @override
  State<RecipesPage> createState() => _RecipesPageState();
}

class _RecipesPageState extends State<RecipesPage> {
  String _query = '';
  bool _readyOnly = false;
  bool _useSoon = false;
  RecipeCategory? _category;

  @override
  Widget build(BuildContext context) {
    final matches = widget.matches.where((match) {
      final recipe = match.recipe;
      return (!_readyOnly || match.ready) &&
          (!_useSoon || match.expiringIngredients > 0) &&
          (_category == null || recipe.category == _category) &&
          (normalizeName(recipe.title).contains(_query) ||
              recipe.ingredients.any(
                (ingredient) =>
                    normalizeName(ingredient.name).contains(_query) ||
                    recipeIngredientKey(ingredient.name)
                        .contains(recipeIngredientKey(_query)),
              ));
    }).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const PageHeading(
          'Explore recipes',
          'Find something to cook with what you have.',
        ),
        if (widget.onAssistant != null) ...[
          FilledButton.icon(
            onPressed: widget.onAssistant,
            icon: const Icon(Icons.chat_bubble_outline),
            label: const Text('Ask Pantry Assistant'),
          ),
          const SizedBox(height: 8),
        ],
        if (widget.onPlanner != null) ...[
          FilledButton.tonalIcon(
            onPressed: widget.onPlanner,
            icon: const Icon(Icons.calendar_month_outlined),
            label: const Text('Weekly meal planner'),
          ),
          const SizedBox(height: 12),
        ],
        TextField(
          onChanged: (query) => setState(() => _query = normalizeName(query)),
          decoration: const InputDecoration(
            labelText: 'Search recipes or ingredients',
            prefixIcon: Icon(Icons.search),
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            FilterChip(
              label: const Text('Ready to cook'),
              selected: _readyOnly,
              onSelected: (selected) => setState(() => _readyOnly = selected),
            ),
            FilterChip(
              label: const Text('Uses expiring food'),
              selected: _useSoon,
              onSelected: (selected) => setState(() => _useSoon = selected),
            ),
            if (widget.onPlanner != null)
              PopupMenuButton<RecipeCategory>(
                tooltip: 'Filter by category',
                onSelected: (category) => setState(() => _category = category),
                itemBuilder: (_) => [
                  for (final category in RecipeCategory.values)
                    PopupMenuItem(value: category, child: Text(category.label)),
                ],
                child: Chip(
                  label: Text(_category?.label ?? 'Category'),
                  avatar: const Icon(Icons.tune, size: 16),
                  onDeleted: _category == null
                      ? null
                      : () => setState(() => _category = null),
                ),
              ),
          ],
        ),
        const SizedBox(height: 14),
        Text(
          '${matches.length} ${matches.length == 1 ? 'recipe' : 'recipes'}',
          style: const TextStyle(fontWeight: FontWeight.w700, color: leaf),
        ),
        const SizedBox(height: 10),
        if (matches.isEmpty)
          const Text('No recipes match your search.')
        else
          RecipeGrid(matches: matches, onOpen: widget.onOpen),
      ],
    );
  }
}

/// Opens recipe details against the signed-in or in-memory guest pantry.
Future<void> showRecipe(
  BuildContext context,
  Recipe recipe,
  AddRecipeIngredients? addMissing, {
  String? sessionUid,
  List<FoodItem>? guestPantry,
  VoidCallback? onShoppingUpdated,
}) async {
  assert((sessionUid == null) != (guestPantry == null));
  final shoppingUpdated = await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      builder: (_) => _RecipeDetail(
        recipe: recipe,
        addMissing: addMissing,
        sessionUid: sessionUid,
        guestPantry: guestPantry,
      ),
    ),
  );
  if (context.mounted && shoppingUpdated == true) onShoppingUpdated?.call();
}

class _RecipeDetail extends ConsumerStatefulWidget {
  const _RecipeDetail({
    required this.recipe,
    required this.addMissing,
    required this.sessionUid,
    required this.guestPantry,
  });

  final Recipe recipe;
  final AddRecipeIngredients? addMissing;
  final String? sessionUid;
  final List<FoodItem>? guestPantry;

  @override
  ConsumerState<_RecipeDetail> createState() => _RecipeDetailState();
}

class _RecipeDetailState extends ConsumerState<_RecipeDetail> {
  bool _saving = false;

  bool _canUsePantry() {
    final uid = widget.sessionUid;
    if (uid == null) return true;
    final session = ref.read(authStateProvider);
    final pantry = ref.read(pantryItemsProvider);
    return !session.isLoading &&
        session.asData?.value?.uid == uid &&
        ref.read(firebaseAuthProvider).currentUser?.uid == uid &&
        !pantry.isLoading &&
        pantry.asData != null;
  }

  Future<void> _addMissing() async {
    if (_saving || !_canUsePantry()) return;
    setState(() => _saving = true);
    try {
      final pantry =
          widget.guestPantry ??
          await ref.read(pantryServiceProvider).getFoodItems();
      if (!mounted ||
          ModalRoute.of(context)?.isCurrent != true ||
          !_canUsePantry()) {
        return;
      }
      final match = matchRecipes([widget.recipe], pantry).single;
      if (match.ready) {
        _notify('You already have all the ingredients for this recipe.');
        return;
      }
      await widget.addMissing!(match.shortfalls);
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.of(context).pop(true);
      }
    } on PantryException {
      _notify('Could not check your pantry. Please try again.');
    } catch (_) {
      _notify(
        'Could not add the ingredients to your shopping list. Please try again.',
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _notify(String message) {
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final uid = widget.sessionUid;
    if (uid != null) {
      final session = ref.watch(authStateProvider);
      if (session.isLoading || session.asData?.value?.uid != uid) {
        return Scaffold(
          appBar: AppBar(title: const Text('Recipe')),
          body: const Center(child: Text('This recipe session has ended.')),
        );
      }
    }

    final guestPantry = widget.guestPantry;
    final pantry = guestPantry == null
        ? ref.watch(pantryItemsProvider)
        : AsyncData(guestPantry);
    final recipe = widget.recipe;
    final items = pantry.isLoading ? null : pantry.asData?.value;
    final match = items == null ? null : matchRecipes([recipe], items).single;
    return Scaffold(
      appBar: AppBar(title: const Text('Recipe')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 740),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (recipe.imageAsset != null) ...[
                      ClipRRect(
                        borderRadius: BorderRadius.circular(16),
                        child: SizedBox(
                          height: 190,
                          child: RecipePhoto(recipe),
                        ),
                      ),
                      const SizedBox(height: 20),
                    ],
                    PageHeading(
                      recipe.title,
                      '${recipe.minutes} min · ${recipe.servings} ${recipe.servings == 1 ? 'serving' : 'servings'} · ${recipe.category.label}',
                    ),
                    Text(
                      'Ingredients',
                      style: editorial.copyWith(fontSize: 25),
                    ),
                    for (final ingredient in recipe.ingredients)
                      _IngredientRow(ingredient),
                    if (match == null) ...[
                      const SizedBox(height: 16),
                      if (pantry.hasError) ...[
                        const Text('Could not check your pantry.'),
                        TextButton(
                          onPressed: () => ref.invalidate(pantryItemsProvider),
                          child: const Text('Retry pantry'),
                        ),
                      ] else
                        const Text('Checking your pantry…'),
                    ] else if (match.ready) ...[
                      const SizedBox(height: 16),
                      const Text('Ready to cook'),
                    ] else ...[
                      const SizedBox(height: 16),
                      Text(
                        'Still needed',
                        style: editorial.copyWith(fontSize: 25, color: clay),
                      ),
                      for (final ingredient in match.shortfalls)
                        _IngredientRow(ingredient),
                      if (widget.addMissing != null)
                        FilledButton.icon(
                          icon: const Icon(Icons.add_shopping_cart),
                          label: Text(
                            _saving
                                ? 'Adding ingredients…'
                                : 'Add missing to shopping list',
                          ),
                          onPressed: _saving ? null : _addMissing,
                        ),
                    ],
                    if (!kIsWeb &&
                        (defaultTargetPlatform == TargetPlatform.android ||
                            defaultTargetPlatform == TargetPlatform.iOS)) ...[
                      const SizedBox(height: 24),
                      RecipeNoteSection(
                        store: RecipeNoteStore(uid: uid, recipeId: recipe.id),
                      ),
                    ],
                    const SizedBox(height: 24),
                    Text('Method', style: editorial.copyWith(fontSize: 25)),
                    for (final (index, step) in recipe.instructions.indexed)
                      ListTile(
                        leading: Text('${index + 1}'),
                        title: Text(step),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _IngredientRow extends StatelessWidget {
  const _IngredientRow(this.ingredient);

  final Ingredient ingredient;

  @override
  Widget build(BuildContext context) => ListTile(
    dense: true,
    contentPadding: EdgeInsets.zero,
    title: Text(ingredient.name),
    trailing: Text(recipeAmountLabel(ingredient.quantity, ingredient.unit)),
  );
}
