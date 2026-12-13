import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/food_item.dart';
import '../../theme/pantry_theme.dart';
import '../../widgets/pantry_widgets.dart';
import 'recipe.dart';
import 'recipe_matcher.dart';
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

/// Retains the existing shell callback and accepts asynchronous cart writes.
Future<void> showRecipe(
  BuildContext context,
  RecipeMatch match,
  AddRecipeIngredients? addMissing, {
  Widget Function(Widget)? guard,
  VoidCallback? onShoppingUpdated,
}) async {
  final shoppingUpdated = await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      builder: (_) {
        final page = _RecipeDetail(match: match, addMissing: addMissing);
        return guard?.call(page) ?? page;
      },
    ),
  );
  if (context.mounted && shoppingUpdated == true) onShoppingUpdated?.call();
}

class _RecipeDetail extends StatefulWidget {
  const _RecipeDetail({required this.match, required this.addMissing});

  final RecipeMatch match;
  final AddRecipeIngredients? addMissing;

  @override
  State<_RecipeDetail> createState() => _RecipeDetailState();
}

class _RecipeDetailState extends State<_RecipeDetail> {
  bool _saving = false;

  Future<void> _addMissing() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await widget.addMissing!(widget.match.shortfalls);
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.of(context).pop(true);
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Could not add the ingredients to your shopping list. Please try again.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final match = widget.match;
    final recipe = match.recipe;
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
                    if (!match.ready) ...[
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
