import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_pantry/app.dart';
import 'package:smart_pantry/features/authentication/login_page.dart';
import 'package:smart_pantry/theme/pantry_theme.dart';
import 'package:smart_pantry/widgets/smart_pantry_mark.dart';

void _expectBrand() {
  final mark = find.descendant(
    of: find.byType(SmartPantryMark),
    matching: find.byType(Image),
  );
  expect(mark, findsOneWidget);
  final image = mark.evaluate().single.widget as Image;
  expect((image.image as AssetImage).assetName, SmartPantryMark.asset);
  expect(image.fit, BoxFit.contain);
  expect(image.width, image.height);
}

void main() {
  testWidgets('All signed-out routes use the same square approved mark', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      MaterialApp(
        theme: pantryTheme(),
        home: LoginPage(
          onLogin: ({required email, required password}) async => null,
          onSignup: ({
            required fullName,
            required email,
            required password,
          }) async => null,
          onPasswordReset: (_) async => null,
        ),
      ),
    );
    await tester.pumpAndSettle();
    _expectBrand();

    for (final (action, exit) in [
      ('Sign up', 'Log in'),
      ('Forgot password?', 'Cancel'),
    ]) {
      final link = find.widgetWithText(TextButton, action);
      await tester.ensureVisible(link);
      await tester.tap(link);
      await tester.pumpAndSettle();
      _expectBrand();
      final back = find.widgetWithText(TextButton, exit);
      await tester.ensureVisible(back);
      await tester.tap(back);
      await tester.pumpAndSettle();
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Home and Account About use the mark without replacing tab icons',
    (tester) async {
      await tester.pumpWidget(const SmartPantryApp());
      await tester.pumpAndSettle();
      _expectBrand();
      expect(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.byIcon(Icons.restaurant_menu),
        ),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip('Account'));
      await tester.pumpAndSettle();
      _expectBrand();
      expect(find.text(SmartPantryMark.tagline), findsOneWidget);
    },
  );
}
