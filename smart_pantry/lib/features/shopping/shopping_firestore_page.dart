import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/food_item.dart';
import '../../models/shopping_item.dart';
import '../../providers/firebase_providers.dart';
import '../../providers/shopping_providers.dart';
import '../../widgets/pantry_widgets.dart';
import 'shopping_page.dart';
import 'shopping_repository.dart';
import 'shopping_stock.dart';

class ShoppingFirestorePage extends ConsumerWidget {
  const ShoppingFirestorePage({
    required List<FoodItem> pantry,
    this.onPurchased,
    super.key,
  }) : _legacyPantry = pantry,
       _stock = null;

  const ShoppingFirestorePage.withStock({
    required ShoppingStock this._stock,
    this.onPurchased,
    super.key,
  }) : _legacyPantry = null;

  final List<FoodItem>? _legacyPantry;
  final ShoppingStock? _stock;

  ShoppingStock get stock => _stock ?? ShoppingStock.known(_legacyPantry!);

  List<FoodItem> get pantry {
    final currentStock = _stock;

    if (currentStock is ShoppingStockKnown) {
      return currentStock.pantry;
    }

    return _legacyPantry ?? const <FoodItem>[];
  }

  /// Called after an item was successfully checked off, with the item as
  /// purchased, carrying its [ShoppingItem.purchaseId].
  final ValueChanged<ShoppingItem>? onPurchased;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sessionState = ref.watch(shoppingSessionProvider);

    return sessionState.when(
      skipLoadingOnRefresh: false,
      skipLoadingOnReload: false,
      skipError: false,

      loading: () => const _ShoppingLoading(message: 'Loading your account...'),

      error: (error, stackTrace) => _ShoppingError(
        message: 'Could not load your account.',
        onRetry: () {
          ref.invalidate(authStateProvider);
        },
      ),

      data: (session) {
        if (session == null) {
          return const Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeading('Shopping list', 'Check off groceries as you shop.'),
              SizedBox(height: 16),
              Text('Sign in to access your shopping list.'),
            ],
          );
        }

        return _AuthenticatedShoppingPage(
          key: ObjectKey(session),
          session: session,
          stock: stock,
          onPurchased: onPurchased,
        );
      },
    );
  }
}

class _AuthenticatedShoppingPage extends ConsumerWidget {
  const _AuthenticatedShoppingPage({
    required this.session,
    required this.stock,
    this.onPurchased,
    super.key,
  });

  final ShoppingSession session;
  final ShoppingStock stock;
  final ValueChanged<ShoppingItem>? onPurchased;

  Future<ShoppingItem?> _handleDuplicate(
    Future<void> Function() operation,
  ) async {
    try {
      await operation();
      return null;
    } on DuplicateShoppingItemException catch (error) {
      return error.duplicateItem;
    }
  }

  /// Creates a callback with its own stable document ID.
  ///
  /// The ID is allocated on the first valid submission
  /// and reused for subsequent retries in the same dialog.
  ShoppingAddCallback _createAddCallback(
    ShoppingMutationController controller,
  ) {
    String? itemId;

    return (name, quantity, unit) {
      return _handleDuplicate(() async {
        itemId ??= controller.allocateItemId();

        await controller.addItem(
          itemId: itemId!,
          name: name,
          quantity: quantity,
          unit: unit,
        );
      });
    };
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final itemsState = ref.watch(shoppingItemsProvider(session));

    final controller = ref.watch(shoppingMutationControllerProvider(session));

    return itemsState.when(
      skipLoadingOnRefresh: false,
      skipLoadingOnReload: false,
      skipError: false,

      loading: () =>
          const _ShoppingLoading(message: 'Loading your shopping list...'),

      error: (error, stackTrace) => _ShoppingError(
        message: 'Could not load your shopping list.',
        onRetry: () {
          ref.invalidate(shoppingItemsProvider(session));
        },
      ),

      data: (snapshot) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (snapshot.isFromCache) ...[
              const _ShoppingStatus(
                icon: Icons.cloud_off_outlined,
                message:
                    'Showing saved data. '
                    'Your shopping list may not be up to date.',
              ),
              const SizedBox(height: 12),
            ],

            if (snapshot.hasPendingWrites) ...[
              const _ShoppingStatus(
                icon: Icons.sync,
                message: 'Synchronizing shopping changes...',
              ),
              const SizedBox(height: 12),
            ],

            ShoppingPage.withStock(
              items: snapshot.items,
              stock: stock,

              onAddItem: (name, quantity, unit) {
                return _createAddCallback(controller)(name, quantity, unit);
              },

              createAddCallback: () {
                return _createAddCallback(controller);
              },

              onEditItem: (item, name, quantity, unit) {
                return _handleDuplicate(() {
                  return controller.updateItem(
                    itemId: item.id,
                    name: name,
                    quantity: quantity,
                    unit: unit,
                    originalItem: item,
                  );
                });
              },

              toggle: (item) {
                return _handleDuplicate(() async {
                  final purchaseId = await controller.setPurchased(
                    itemId: item.id,
                    isPurchased: !item.isPurchased,
                  );

                  if (!item.isPurchased) {
                    // The purchase ID lets Pantry add this purchase once,
                    // however often the transfer is retried.
                    onPurchased?.call(
                      item.copyWith(isPurchased: true, purchaseId: purchaseId),
                    );
                  }
                });
              },

              onDeleteItem: (item) {
                return controller.deleteItem(itemId: item.id);
              },
            ),
          ],
        );
      },
    );
  }
}

class _ShoppingLoading extends StatelessWidget {
  const _ShoppingLoading({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const PageHeading('Shopping list', 'Check off groceries as you shop.'),

        const SizedBox(height: 32),

        const Center(child: CircularProgressIndicator()),

        const SizedBox(height: 16),

        Text(message, textAlign: TextAlign.center),
      ],
    );
  }
}

class _ShoppingError extends StatelessWidget {
  const _ShoppingError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const PageHeading('Shopping list', 'Check off groceries as you shop.'),

        const SizedBox(height: 24),

        Icon(
          Icons.error_outline,
          size: 40,
          color: Theme.of(context).colorScheme.error,
        ),

        const SizedBox(height: 12),

        Text(message, textAlign: TextAlign.center),

        const SizedBox(height: 8),

        const Text(
          'Check your connection and try again.',
          textAlign: TextAlign.center,
        ),

        const SizedBox(height: 16),

        OutlinedButton.icon(
          onPressed: onRetry,
          icon: const Icon(Icons.refresh),
          label: const Text('Try again'),
        ),
      ],
    );
  }
}

class _ShoppingStatus extends StatelessWidget {
  const _ShoppingStatus({required this.icon, required this.message});

  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Card(
      color: colors.secondaryContainer,
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Icon(icon, color: colors.onSecondaryContainer),

            const SizedBox(width: 12),

            Expanded(
              child: Text(
                message,
                style: TextStyle(color: colors.onSecondaryContainer),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
