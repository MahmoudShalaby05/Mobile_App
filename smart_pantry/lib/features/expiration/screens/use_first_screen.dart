import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../widgets/pantry_widgets.dart';
import '../../pantry/providers/pantry_provider.dart';
import '../../pantry/services/pantry_service.dart';
import '../use_first_page.dart';

/// Use First screen for the signed-in user.
///
/// Loads the pantry from [pantryItemsProvider] and shows loading, error and
/// empty states. Like `PantryScreen`, it is page content: place it in the app
/// shell's scrolling body. Requires a [ProviderScope].
class UseFirstScreen extends ConsumerWidget {
  const UseFirstScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pantry = ref.watch(pantryItemsProvider);
    return pantry.when(
      // Keep showing the error while Riverpod retries, like the app shell.
      skipLoadingOnReload: pantry.retrying,
      data: (items) => UseFirstPage(items: items),
      loading: () => const _UseFirstStatus(
        key: ValueKey('use-first-loading'),
        child: CircularProgressIndicator(),
      ),
      error: (error, _) => _UseFirstStatus(
        key: const ValueKey('use-first-error'),
        child: Column(
          children: [
            Text(pantryErrorMessage(error), textAlign: TextAlign.center),
            const SizedBox(height: 12),
            TextButton(
              onPressed: () => ref.invalidate(pantryItemsProvider),
              child: const Text('Try again'),
            ),
          ],
        ),
      ),
    );
  }
}

class _UseFirstStatus extends StatelessWidget {
  const _UseFirstStatus({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const PageHeading(
        'Use first',
        'Everything in your pantry, soonest to expire first.',
      ),
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 48),
        child: Center(child: child),
      ),
    ],
  );
}
