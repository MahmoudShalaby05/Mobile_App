import 'package:flutter/material.dart';

import '../../theme/pantry_theme.dart';
import 'screens/pantry_screen.dart';

/// Isolated Member 2 harness. Wrap with [ProviderScope] in a test or a local
/// entrypoint. Do not import this from `app.dart`.
class PantryFeatureHarness extends StatelessWidget {
  const PantryFeatureHarness({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Smart Pantry — Inventory',
      debugShowCheckedModeBanner: false,
      theme: pantryTheme(),
      home: Scaffold(
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 740),
                child: PantryScreen(),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
