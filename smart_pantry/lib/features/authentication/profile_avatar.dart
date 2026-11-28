import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../theme/pantry_theme.dart';

String? profileInitials(String? displayName) {
  final name = displayName?.trim() ?? '';
  if (name.isEmpty) return null;
  final words = name.split(RegExp(r'\s+'));
  return (words.first.characters.first +
          (words.length > 1 ? words.last.characters.first : ''))
      .toUpperCase();
}

class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar({
    required this.radius,
    this.initials,
    this.picture,
    super.key,
  });

  final double radius;
  final String? initials;
  final Uint8List? picture;

  @override
  Widget build(BuildContext context) {
    final fallback = initials == null
        ? Icon(Icons.person_outline, size: radius * 0.94)
        : SizedBox.square(
            dimension: radius * 1.18,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                initials!,
                style: editorial.copyWith(
                  color: paper,
                  fontSize: radius * 0.75,
                ),
              ),
            ),
          );
    final bytes = picture;

    return ExcludeSemantics(
      child: CircleAvatar(
        radius: radius,
        backgroundColor: pine,
        foregroundColor: paper,
        child: bytes == null
            ? fallback
            : ClipOval(
                child: Image.memory(
                  bytes,
                  width: radius * 2,
                  height: radius * 2,
                  fit: BoxFit.cover,
                  excludeFromSemantics: true,
                  errorBuilder: (context, error, stackTrace) => SizedBox.square(
                    dimension: radius * 2,
                    child: Center(child: fallback),
                  ),
                ),
              ),
      ),
    );
  }
}
