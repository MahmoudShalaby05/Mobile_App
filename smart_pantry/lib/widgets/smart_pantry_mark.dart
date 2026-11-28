import 'package:flutter/material.dart';

class SmartPantryMark extends StatelessWidget {
  const SmartPantryMark({required this.size, super.key});

  static const asset = 'assets/branding/smart_pantry_mark.png';
  static const tagline = 'Eat smarter, waste less.';

  final double size;

  @override
  Widget build(BuildContext context) => Image.asset(
    asset,
    width: size,
    height: size,
    fit: BoxFit.contain,
    excludeFromSemantics: true,
  );
}
