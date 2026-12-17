import 'package:flutter/material.dart';

import '../../models/food_item.dart';
import '../../theme/pantry_theme.dart';
import '../recipes/recipe_matcher.dart';
import '../recipes/recipe_presentation.dart';

class DashboardPage extends StatelessWidget {
  const DashboardPage({
    required this.pantryCount,
    required this.urgent,
    required this.shoppingCount,
    required this.recommendations,
    required this.openRecipe,
    required this.open,
    this.displayName,
    this.isDemo = true,
    this.onAddFood,
    this.pantryStatus,
    this.shoppingStatus,
    this.recommendationStatus,
    super.key,
  });

  final String? displayName;
  final bool isDemo;
  final VoidCallback? onAddFood;
  final int? pantryCount;
  final DashboardSectionStatus? pantryStatus;
  final List<FoodItem> urgent;
  final int? shoppingCount;
  final DashboardSectionStatus? shoppingStatus;
  final List<RecipeMatch> recommendations;
  final Widget? recommendationStatus;
  final ValueChanged<RecipeMatch> openRecipe;
  final ValueChanged<int> open;

  @override
  Widget build(BuildContext context) {
    final name = displayName?.trim() ?? '';
    final firstName = name.isEmpty ? null : name.split(RegExp(r'\s+')).first;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            firstName == null
                ? 'Welcome to Smart Pantry!'
                : 'Welcome back, $firstName!',
            style: editorial.copyWith(fontSize: 30),
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'Use what you have and make more meals with less waste.',
          style: TextStyle(color: leaf),
        ),
        const SizedBox(height: 18),
        if (onAddFood case final addFood?) ...[
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: addFood,
              icon: const Icon(Icons.add),
              label: const Text('Add food'),
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (isDemo)
          const Text(
            'Demo data for this session',
            style: TextStyle(
              color: leaf,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        const SizedBox(height: 8),
        _DashboardStats(
          pantryCount: pantryCount,
          pantryStatus: pantryStatus,
          expiringCount: urgent.length,
          shoppingCount: shoppingCount,
          shoppingStatus: shoppingStatus,
          open: open,
        ),
        const SizedBox(height: 20),
        _HomeHero(
          recommendation: recommendations.firstOrNull,
          onBrowse: () => open(4),
          onFeatured: recommendations.isEmpty
              ? null
              : () => openRecipe(recommendations.first),
        ),
        if (pantryCount != null) ...[
          const SizedBox(height: 20),
          _DashboardSectionHeading(
            title: 'Use first',
            action: 'View all',
            onPressed: () => open(2),
          ),
          const SizedBox(height: 8),
          if (urgent.isEmpty)
            const DashboardSectionStatus.empty(
              message: 'Nothing expires in the next three days.',
            ),
          for (final item in urgent.take(3)) _UseFirstPreview(item),
        ],
        const SizedBox(height: 20),
        _DashboardSectionHeading(
          title: 'Cook from your pantry',
          action: 'See recipes',
          onPressed: () => open(4),
        ),
        const SizedBox(height: 8),
        if (recommendationStatus case final status?)
          status
        else if (recommendations.isEmpty)
          const DashboardSectionStatus.empty(
            message: 'No recipe matches yet. Browse recipes for ideas.',
          )
        else
          _DashboardRecipePreviews(
            matches: recommendations,
            onOpen: openRecipe,
          ),
      ],
    );
  }
}

class _DashboardSectionHeading extends StatelessWidget {
  const _DashboardSectionHeading({
    required this.title,
    required this.action,
    required this.onPressed,
  });

  final String title;
  final String action;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final heading = Semantics(
        header: true,
        child: Text(title, style: editorial.copyWith(fontSize: 25)),
      );
      final button = TextButton(
        style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
        onPressed: onPressed,
        child: Text(action),
      );
      final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;

      if (constraints.maxWidth < 304 * textScale) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [heading, button],
        );
      }
      return Row(
        children: [
          Expanded(child: heading),
          button,
        ],
      );
    },
  );
}

class _DashboardStats extends StatelessWidget {
  const _DashboardStats({
    required this.pantryCount,
    required this.pantryStatus,
    required this.expiringCount,
    required this.shoppingCount,
    required this.shoppingStatus,
    required this.open,
  });

  final int? pantryCount;
  final DashboardSectionStatus? pantryStatus;
  final int expiringCount;
  final int? shoppingCount;
  final DashboardSectionStatus? shoppingStatus;
  final ValueChanged<int> open;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      const gap = 8.0;
      final textScale = MediaQuery.textScalerOf(context).scale(12) / 12;
      final stacked = constraints.maxWidth < 3 * 96 * textScale + 2 * gap;
      final cards = [
        if (pantryCount case final count?) ...[
          _StatCard(
            count: count,
            label: 'In pantry',
            emptyLabel: 'Your pantry is empty.',
            icon: Icons.kitchen_outlined,
            background: lime,
            foreground: pine,
            stacked: stacked,
            onTap: () => open(1),
          ),
          _StatCard(
            count: expiringCount,
            label: 'Expiring soon',
            icon: Icons.schedule,
            background: const Color(0xfff3e8d2),
            foreground: const Color(0xff65451f),
            stacked: stacked,
            onTap: () => open(2),
          ),
        ] else
          ?pantryStatus,
        if (shoppingCount case final count?)
          _StatCard(
            count: count,
            label: 'To buy',
            emptyLabel: 'Nothing left to buy.',
            icon: Icons.shopping_basket_outlined,
            background: const Color(0xffedf1e8),
            foreground: pine,
            stacked: stacked,
            onTap: () => open(3),
          )
        else
          ?shoppingStatus,
      ];

      if (stacked) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: gap,
          children: cards,
        );
      }
      return IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: gap,
          children: [for (final card in cards) Expanded(child: card)],
        ),
      );
    },
  );
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.count,
    required this.label,
    required this.icon,
    this.emptyLabel,
    required this.background,
    required this.foreground,
    required this.stacked,
    required this.onTap,
  });

  final int count;
  final String label;
  final IconData icon;
  final String? emptyLabel;
  final Color background;
  final Color foreground;
  final bool stacked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final graphic = Icon(icon, size: 20, color: foreground);
    final value = Text(
      '$count',
      style: TextStyle(
        color: foreground,
        fontSize: 27,
        fontWeight: FontWeight.w800,
        height: 1.1,
      ),
    );
    final caption = Text(
      count == 0 ? emptyLabel ?? label : label,
      style: TextStyle(
        color: foreground,
        fontSize: 12,
        fontWeight: FontWeight.w600,
      ),
    );
    return Semantics(
      button: true,
      label: count == 0 && emptyLabel != null
          ? emptyLabel
          : '$count ${label.toLowerCase()}',
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: background,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            child: stacked
                ? Row(
                    spacing: 10,
                    children: [
                      graphic,
                      Expanded(child: caption),
                      Flexible(child: value),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      graphic,
                      const SizedBox(height: 8),
                      value,
                      const SizedBox(height: 3),
                      caption,
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

class _HomeHero extends StatelessWidget {
  const _HomeHero({
    required this.recommendation,
    required this.onBrowse,
    this.onFeatured,
  });

  final RecipeMatch? recommendation;
  final VoidCallback onBrowse;
  final VoidCallback? onFeatured;

  @override
  Widget build(BuildContext context) {
    final featured = recommendation;
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: Stack(
        children: [
          const Positioned.fill(child: ColoredBox(color: pine)),
          if (featured != null)
            Positioned.fill(child: RecipePhoto(featured.recipe)),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xe01b2b20), Color(0xb31b2b20)],
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Cook what you have',
                  style: editorial.copyWith(fontSize: 29, color: Colors.white),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Find recipes for what’s in your kitchen.',
                  style: TextStyle(color: Colors.white),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: paper,
                        foregroundColor: pine,
                        minimumSize: const Size(48, 48),
                      ),
                      onPressed: onBrowse,
                      child: const Text('Explore recipes'),
                    ),
                    if (onFeatured != null)
                      TextButton(
                        style: TextButton.styleFrom(
                          foregroundColor: Colors.white,
                          minimumSize: const Size(48, 48),
                        ),
                        onPressed: onFeatured,
                        child: const Text('View featured recipe'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _UseFirstPreview extends StatelessWidget {
  const _UseFirstPreview(this.item);

  final FoodItem item;

  @override
  Widget build(BuildContext context) {
    final days = item.daysRemaining;
    final expired = days < 0;
    final status = switch (days) {
      < 0 => 'Expired',
      0 => 'Expires today',
      1 => 'Expires tomorrow',
      _ => 'Expires in $days days',
    };
    final accent = expired ? clay : const Color(0xff65451f);
    final tint = expired ? peach : const Color(0xfff3e8d2);

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: line),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 10,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  color: tint,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Icon(
                    expired ? Icons.error_outline : Icons.schedule,
                    size: 18,
                    color: accent,
                  ),
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 3,
                  children: [
                    Text(
                      item.name,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    Text(
                      '${quantityLabel(item.quantity)} ${item.unit} · ${item.location}',
                      style: const TextStyle(fontSize: 13, color: leaf),
                    ),
                    Text(
                      status,
                      style: TextStyle(
                        color: accent,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DashboardRecipePreviews extends StatelessWidget {
  const _DashboardRecipePreviews({required this.matches, required this.onOpen});

  final List<RecipeMatch> matches;
  final ValueChanged<RecipeMatch> onOpen;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      if (matches.length == 1) {
        final match = matches.single;
        return Align(
          alignment: AlignmentDirectional.centerStart,
          child: SizedBox(
            width: constraints.maxWidth.clamp(0.0, 284.0),
            child: _DashboardRecipeCard(
              match: match,
              onTap: () => onOpen(match),
            ),
          ),
        );
      }
      final width = (constraints.maxWidth * 0.8).clamp(0.0, 284.0);
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              for (final match in matches)
                SizedBox(
                  width: width,
                  child: _DashboardRecipeCard(
                    match: match,
                    onTap: () => onOpen(match),
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
}

class _DashboardRecipeCard extends StatelessWidget {
  const _DashboardRecipeCard({required this.match, required this.onTap});

  final RecipeMatch match;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ready = match.shortfalls.isEmpty;
    final recipe = match.recipe;
    final expiring = match.expiringIngredients;
    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: line),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AspectRatio(aspectRatio: 1.65, child: RecipePhoto(recipe)),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 7,
                children: [
                  Text(recipe.title, style: editorial.copyWith(fontSize: 20)),
                  Text(
                    '${recipe.minutes} min',
                    style: const TextStyle(
                      color: pine,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    ready
                        ? 'Ready to cook'
                        : '${match.available}/${recipe.ingredients.length} ingredients',
                    style: TextStyle(
                      color: ready ? leaf : clay,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (expiring > 0)
                    Text(
                      'Uses $expiring expiring ${expiring == 1 ? 'ingredient' : 'ingredients'}',
                      style: const TextStyle(
                        color: Color(0xff65451f),
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A local status message that can replace one dashboard section's content.
class DashboardSectionStatus extends StatelessWidget {
  const DashboardSectionStatus.empty({required this.message, super.key})
    : _loading = false,
      _retry = null;

  const DashboardSectionStatus.loading({required this.message, super.key})
    : _loading = true,
      _retry = null;

  const DashboardSectionStatus.error({
    required this.message,
    VoidCallback? onRetry,
    super.key,
  }) : _loading = false,
       _retry = onRetry;

  final String message;
  final bool _loading;
  final VoidCallback? _retry;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border.all(color: line),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          if (_loading)
            const ExcludeSemantics(child: LinearProgressIndicator()),
          Semantics(
            liveRegion: true,
            child: Text(message, style: const TextStyle(color: pine)),
          ),
          if (_retry != null)
            TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: _retry,
              child: const Text('Retry'),
            ),
        ],
      ),
    ),
  );
}
