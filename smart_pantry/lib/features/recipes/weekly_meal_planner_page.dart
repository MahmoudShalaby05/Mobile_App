import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/food_item.dart';
import '../../theme/pantry_theme.dart';
import 'meal_plan_repository.dart';
import 'recipe.dart';
import 'recipe_matcher.dart';
import 'recipe_providers.dart';

class WeeklyMealPlannerPage extends ConsumerStatefulWidget {
  const WeeklyMealPlannerPage({
    required this.repository,
    required this.matches,
    this.guard,
    super.key,
  });

  final Widget Function(Widget)? guard;
  final MealPlanRepository repository;
  final List<RecipeMatch> matches;

  @override
  ConsumerState<WeeklyMealPlannerPage> createState() =>
      _WeeklyMealPlannerState();
}

class _WeeklyMealPlannerState extends ConsumerState<WeeklyMealPlannerPage> {
  late DateTime _monday = mealPlanWeekStart(DateTime.now());
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final week = mealPlanWeekProvider((
      repository: widget.repository,
      monday: _monday,
    ));
    final meals = ref.watch(week);
    final localizations = MaterialLocalizations.of(context);
    final currentWeek = _monday == mealPlanWeekStart(DateTime.now());
    final byId = {
      for (final match in widget.matches) match.recipe.id: match.recipe,
    };
    return Scaffold(
      appBar: AppBar(title: const Text('Weekly meal planner')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: lime,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Previous week',
                    onPressed: _busy ? null : () => _shiftWeek(-7),
                    icon: const Icon(Icons.chevron_left),
                  ),
                  Expanded(
                    child: Column(
                      children: [
                        Text(
                          currentWeek
                              ? 'This week'
                              : 'Week of ${localizations.formatShortDate(_monday)}',
                          textAlign: TextAlign.center,
                          style: editorial.copyWith(fontSize: 21),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${localizations.formatShortDate(_monday)} – ${localizations.formatShortDate(mealPlanDay(_monday, 6))}',
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Next week',
                    onPressed: _busy ? null : () => _shiftWeek(7),
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              ),
            ),
            if (_busy) const LinearProgressIndicator(),
            const SizedBox(height: 16),
            ...meals.when(
              loading: () => const [Center(child: CircularProgressIndicator())],
              error: (_, _) => [
                const Text('Could not load meals for this week.'),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: () => ref.invalidate(week),
                    child: const Text('Retry'),
                  ),
                ),
              ],
              data: (entries) {
                final byDay = {
                  for (final entry in entries)
                    mealPlanDateKey(entry.day): entry,
                };
                return [
                  for (var index = 0; index < 7; index++)
                    _slot(context, mealPlanDay(_monday, index), byDay, byId),
                ];
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _slot(
    BuildContext context,
    DateTime day,
    Map<String, PlannedMeal> byDay,
    Map<String, Recipe> byId,
  ) {
    final entry = byDay[mealPlanDateKey(day)];
    final recipe = byId[entry?.recipeId];
    final label = MaterialLocalizations.of(context).formatMediumDate(day);
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      color: Colors.white,
      elevation: 0,
      child: ListTile(
        leading: Icon(
          entry == null ? Icons.calendar_today_outlined : Icons.restaurant_menu,
          color: leaf,
        ),
        title: Text(label, style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text(
          recipe?.title ??
              (entry == null ? 'Add a meal' : 'Recipe unavailable'),
        ),
        onTap: _busy ? null : () => _chooseMeal(day),
        trailing: entry == null
            ? const Icon(Icons.add)
            : IconButton(
                tooltip: 'Remove meal for $label',
                icon: const Icon(Icons.close),
                onPressed: _busy
                    ? null
                    : () => _write(() => widget.repository.remove(day)),
              ),
      ),
    );
  }

  void _shiftWeek(int days) =>
      setState(() => _monday = mealPlanDay(_monday, days));

  Future<void> _chooseMeal(DateTime day) async {
    final recipe = await showModalBottomSheet<Recipe>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) {
        final picker = _RecipePicker(matches: widget.matches);
        return widget.guard?.call(picker) ?? picker;
      },
    );
    if (!mounted || recipe == null) return;
    await _write(() => widget.repository.save(day, recipe.id));
  }

  Future<void> _write(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not update this meal. Please try again.'),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}

class _RecipePicker extends StatefulWidget {
  const _RecipePicker({required this.matches});

  final List<RecipeMatch> matches;

  @override
  State<_RecipePicker> createState() => _RecipePickerState();
}

class _RecipePickerState extends State<_RecipePicker> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final matches = widget.matches
        .where((match) => normalizeName(match.recipe.title).contains(_query))
        .toList();
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: FractionallySizedBox(
          heightFactor: 0.75,
          child: Column(
            children: [
              Text('Choose a recipe', style: editorial.copyWith(fontSize: 26)),
              Padding(
                padding: const EdgeInsets.all(16),
                child: TextField(
                  onChanged: (value) =>
                      setState(() => _query = normalizeName(value)),
                  decoration: const InputDecoration(
                    labelText: 'Find a meal',
                    prefixIcon: Icon(Icons.search),
                  ),
                ),
              ),
              Expanded(
                child: matches.isEmpty
                    ? const Center(child: Text('No recipes found.'))
                    : ListView.builder(
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        itemCount: matches.length,
                        itemBuilder: (context, index) {
                          final match = matches[index];
                          return ListTile(
                            title: Text(match.recipe.title),
                            subtitle: Text(
                              '${match.recipe.minutes} min · ${match.ready ? 'Ready to cook' : '${match.shortfalls.length} needed'}',
                            ),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () =>
                                Navigator.of(context).pop(match.recipe),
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
