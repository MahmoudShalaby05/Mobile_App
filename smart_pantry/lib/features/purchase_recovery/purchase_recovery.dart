import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/food_item.dart' show quantityLabel;
import '../../models/shopping_item.dart';
import '../../providers/shopping_providers.dart';
import '../pantry/pantry.dart' show EditFoodScreen;
import 'purchase_recovery_coordinator.dart';

/// Hosts discovery above tab navigation and retires it on a session change.
class PurchaseRecoveryHost extends ConsumerWidget {
  const PurchaseRecoveryHost({
    required this.uid,
    required this.builder,
    super.key,
  });

  final String uid;
  final Widget Function(Widget? notice, ValueChanged<ShoppingItem>? onPurchased)
  builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(shoppingSessionProvider).asData?.value;
    if (session == null || session.uid != uid) return builder(null, null);
    return _RecoverySession(
      key: ObjectKey(session),
      session: session,
      builder: builder,
    );
  }
}

class _RecoverySession extends ConsumerStatefulWidget {
  const _RecoverySession({
    required this.session,
    required this.builder,
    super.key,
  });

  final ShoppingSession session;
  final Widget Function(Widget? notice, ValueChanged<ShoppingItem>? onPurchased)
  builder;

  @override
  ConsumerState<_RecoverySession> createState() => _RecoverySessionState();
}

class _RecoverySessionState extends ConsumerState<_RecoverySession> {
  late final PurchaseRecoveryCoordinator _recovery;
  ProviderSubscription? _discovery;
  bool _pageOpen = false;
  String? _lastFeedback;

  @override
  void initState() {
    super.initState();
    _recovery = PurchaseRecoveryCoordinator(ref.container, widget.session);
    _recovery.addListener(_showCompletion);
    _listen();
  }

  void _listen() {
    _discovery = ref.listenManual(
      pendingShoppingPurchasesProvider,
      (_, next) => scheduleMicrotask(() => _recovery.observe(next)),
      fireImmediately: true,
    );
  }

  Future<void> _retryDiscovery() async {
    if (!_recovery.isActive || _discovery == null) return;
    _discovery!.close();
    _discovery = null;
    final container = ref.container;
    container.invalidate(pendingShoppingPurchasesProvider);
    // Allow the private auto-disposed session stream to release its listener.
    await container.pump();
    if (mounted && _recovery.isActive) _listen();
  }

  void _showCompletion() {
    final feedback = _recovery.feedback;
    if (feedback == null || feedback == _lastFeedback) return;
    _lastFeedback = feedback;
    if (_pageOpen) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _pageOpen || !_recovery.isActive) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(feedback)));
    });
  }

  void _checkedOff(ShoppingItem item) {
    if (!_recovery.isActive) return;
    final id = item.purchaseId;
    if (id != null) _recovery.checkedOff(id);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          id == null
              ? 'Purchase checked off. Check Pantry before adding it manually.'
              : 'Purchase checked off. Check Purchase recovery for its Pantry status.',
        ),
      ),
    );
  }

  Future<void> _open() async {
    if (_pageOpen || !_recovery.isActive) return;
    _pageOpen = true;
    try {
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => _RecoveryPage(
            recovery: _recovery,
            retryDiscovery: _retryDiscovery,
          ),
        ),
      );
    } finally {
      _pageOpen = false;
    }
  }

  @override
  void dispose() {
    _discovery?.close();
    _recovery.removeListener(_showCompletion);
    _recovery.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _recovery,
    builder: (context, _) => widget.builder(
      _recovery.entries.isNotEmpty || _recovery.discovery.hasError
          ? TextButton.icon(
              onPressed: _open,
              icon: const Icon(Icons.receipt_long_outlined),
              label: const Text('Purchase recovery'),
            )
          : null,
      _checkedOff,
    ),
  );
}

class _RecoveryPage extends StatefulWidget {
  const _RecoveryPage({required this.recovery, required this.retryDiscovery});

  final PurchaseRecoveryCoordinator recovery;
  final VoidCallback retryDiscovery;

  @override
  State<_RecoveryPage> createState() => _RecoveryPageState();
}

class _RecoveryPageState extends State<_RecoveryPage> {
  bool _reviewing = false;

  Future<void> _review(String id) async {
    final recovery = widget.recovery;
    if (_reviewing || !recovery.isActive) return;
    _reviewing = true;
    try {
      final event = await recovery.reconcile(id);
      if (!mounted || !recovery.isActive || event == null) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          title: Text(event.item.name),
          content: const Text(
            'Smart Pantry cannot confirm whether this purchase was previously '
            'added to your pantry. Only add it if the food has not already '
            'been transferred.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Not now'),
            ),
            FilledButton(
              onPressed: () {
                if (recovery.isActive) Navigator.pop(context, true);
              },
              child: const Text('Confirm and add to Pantry'),
            ),
          ],
        ),
      );
      if (mounted && recovery.isActive && confirmed == true) {
        await recovery.reconcile(id, allowCreate: true);
      }
    } finally {
      _reviewing = false;
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Purchase recovery')),
    body: SafeArea(
      child: ListenableBuilder(
        listenable: widget.recovery,
        builder: (context, _) {
          final recovery = widget.recovery;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (recovery.feedback case final feedback?) ...[
                Semantics(liveRegion: true, child: Text(feedback)),
                if (recovery.confirmedItem case final item?)
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton(
                      onPressed: () {
                        if (!recovery.isActive) return;
                        Navigator.of(context).push<void>(
                          MaterialPageRoute(
                            builder: (_) => EditFoodScreen(item: item),
                          ),
                        );
                      },
                      child: const Text('Edit Pantry batch'),
                    ),
                  ),
                const SizedBox(height: 12),
              ],
              if (recovery.discovery.isLoading)
                const Text('Waiting for purchase records…'),
              if (recovery.discovery.hasError) ...[
                const Text('Purchase records are unavailable.'),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton(
                    onPressed: widget.retryDiscovery,
                    child: const Text('Reload purchases'),
                  ),
                ),
              ],
              if (recovery.entries.isEmpty &&
                  !recovery.discovery.hasError &&
                  !recovery.discovery.isLoading)
                const Text('No outstanding purchases.'),
              for (final row in recovery.entries.entries)
                _RecoveryCard(
                  entry: row.value,
                  review: () => _review(row.key),
                  retry: () => recovery.reconcile(
                    row.key,
                    allowCreate: row.value.allowCreate,
                  ),
                ),
            ],
          );
        },
      ),
    ),
  );
}

class _RecoveryCard extends StatelessWidget {
  const _RecoveryCard({
    required this.entry,
    required this.review,
    required this.retry,
  });

  final RecoveryEntry entry;
  final VoidCallback review;
  final VoidCallback retry;

  @override
  Widget build(BuildContext context) {
    final item = entry.event?.item;
    final status = switch (entry.status) {
      RecoveryStatus.working => 'Transfer in progress…',
      RecoveryStatus.review => 'Needs your review',
      RecoveryStatus.waiting => 'Waiting for connection',
      RecoveryStatus.failed => 'Transfer needs attention',
    };
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              item?.name ?? 'Purchase',
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (item != null)
              Text('${quantityLabel(item.quantity)} ${item.unit}'),
            const SizedBox(height: 8),
            Semantics(liveRegion: true, child: Text(status)),
            if (entry.message case final message?) Text(message),
            if (entry.status == RecoveryStatus.review)
              TextButton(
                onPressed: review,
                child: const Text('Review purchase'),
              )
            else if (entry.status == RecoveryStatus.waiting ||
                entry.status == RecoveryStatus.failed)
              TextButton(onPressed: retry, child: const Text('Retry')),
          ],
        ),
      ),
    );
  }
}
