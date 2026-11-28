import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_pantry/features/dashboard/dashboard_page.dart';
import 'package:smart_pantry/theme/pantry_theme.dart';

void main() {
  testWidgets('Empty demo dashboard stays readable and links to its features', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const longName = 'Alexandriacassandraelizabethmontgomery';
    final destinations = <int>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: pantryTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: const TextScaler.linear(2),
            padding: const EdgeInsets.only(top: 24, bottom: 20),
          ),
          child: child!,
        ),
        home: Scaffold(
          body: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: DashboardPage(
                displayName: '  $longName Rivera ',
                pantryCount: 0,
                urgent: const [],
                shoppingCount: 0,
                recommendations: const [],
                openRecipe: (_) => fail('Empty dashboard opened a recipe'),
                open: destinations.add,
              ),
            ),
          ),
        ),
      ),
    );

    final greeting = find.text('Welcome back, $longName!');
    expect(greeting, findsOneWidget);
    expect(tester.getTopLeft(greeting).dy, greaterThanOrEqualTo(24));
    expect(find.text('Demo data for this session'), findsOneWidget);
    expect(
      find.text('Nothing expires in the next three days.'),
      findsOneWidget,
    );
    expect(
      find.text('No recipe matches yet. Browse recipes for ideas.'),
      findsOneWidget,
    );
    expect(find.byType(Card), findsNothing);
    expect(find.byType(LinearProgressIndicator), findsNothing);

    for (final action in [
      'Your pantry is empty.',
      'Nothing left to buy.',
      'Explore recipes',
      'View all',
      'See recipes',
    ]) {
      final target = find.text(action);
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
    }
    expect(destinations, [1, 3, 4, 2, 4]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Loading and error can coexist with loaded section content', (
    tester,
  ) async {
    var retries = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: pantryTheme(),
        home: Scaffold(
          body: Column(
            children: [
              const Text('2 items in your pantry'),
              const DashboardSectionStatus.loading(
                message: 'Checking expiration dates…',
              ),
              const DashboardSectionStatus.error(
                message: 'Shopping could not load.',
              ),
              DashboardSectionStatus.error(
                message: 'Recipes could not load.',
                onRetry: () => retries++,
              ),
            ],
          ),
        ),
      ),
    );

    expect(find.text('2 items in your pantry'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.text('Checking expiration dates…'), findsOneWidget);
    expect(find.text('Shopping could not load.'), findsOneWidget);
    expect(find.text('Recipes could not load.'), findsOneWidget);
    final retry = find.widgetWithText(TextButton, 'Retry');
    expect(retry, findsOneWidget);
    expect(tester.getSize(retry).height, greaterThanOrEqualTo(48));
    expect(retries, 0);
    await tester.tap(retry);
    expect(retries, 1);
  });
}
