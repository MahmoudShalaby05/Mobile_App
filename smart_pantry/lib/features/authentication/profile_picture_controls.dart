import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../theme/pantry_theme.dart';
import 'profile_picture_image.dart';
import 'profile_picture_store.dart';

class ProfilePictureControls extends ConsumerStatefulWidget {
  const ProfilePictureControls({
    required this.uid,
    required this.picture,
    super.key,
  });

  final String uid;
  final AsyncValue<Uint8List?> picture;

  @override
  ConsumerState<ProfilePictureControls> createState() =>
      _ProfilePictureControlsState();
}

class _ProfilePictureControlsState
    extends ConsumerState<ProfilePictureControls> {
  String? _status;
  String? _error;

  Future<void> _choose() => _perform('Preparing picture…', () async {
    final thumbnail = await ref.read(pickProfilePictureProvider)();
    if (!mounted || thumbnail == null) return null;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('Preview profile picture'),
        content: SizedBox.square(
          dimension: 160,
          child: Image.memory(
            thumbnail,
            fit: BoxFit.contain,
            semanticLabel: 'Selected profile picture',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Save picture'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return null;
    setState(() => _status = 'Waiting for Firebase to save…');
    await ref.read(profilePictureStoreProvider).save(widget.uid, thumbnail);
    return 'Profile picture saved.';
  });

  Future<void> _remove() => _perform('Removing picture…', () async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove profile picture?'),
        content: const Text('Your initials will appear instead.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return null;
    setState(() => _status = 'Waiting for Firebase to remove…');
    await ref.read(profilePictureStoreProvider).remove(widget.uid);
    return 'Profile picture removed.';
  });

  Future<void> _perform(
    String status,
    Future<String?> Function() operation,
  ) async {
    if (_status != null) return;
    setState(() {
      _status = status;
      _error = null;
    });
    try {
      final message = await operation();
      if (!mounted || message == null) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
    } catch (error) {
      if (mounted) setState(() => _error = _pictureError(error));
    } finally {
      if (mounted) setState(() => _status = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasPicture = widget.picture.value != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 6,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            OutlinedButton(
              style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: _status == null ? _choose : null,
              child: Text(hasPicture ? 'Replace picture' : 'Choose picture'),
            ),
            if (hasPicture)
              TextButton(
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: _status == null ? _remove : null,
                child: const Text('Remove picture'),
              ),
          ],
        ),
        if (_status case final status?)
          Semantics(liveRegion: true, child: Text(status))
        else if (widget.picture.isLoading)
          Semantics(
            liveRegion: true,
            child: const Text('Loading profile picture…'),
          ),
        if (_error case final error?)
          Semantics(
            liveRegion: true,
            child: Text(error, style: const TextStyle(color: clay)),
          )
        else if (widget.picture.hasError) ...[
          const Text('Could not load your profile picture.'),
          TextButton(
            onPressed: () => ref.invalidate(profilePictureProvider(widget.uid)),
            child: const Text('Retry picture'),
          ),
        ],
      ],
    );
  }
}

String _pictureError(Object error) {
  if (error is FormatException) return error.message;
  if (error is PlatformException) {
    return switch (error.code) {
      'photo_access_denied' ||
      'photo_access_restricted' ||
      'gallery_access_denied' =>
        'Photo access was denied. Choose a picture again to continue.',
      _ => 'Could not open the gallery. Please try again.',
    };
  }
  if (error is FirebaseException) {
    return switch (error.code) {
      'permission-denied' =>
        'Firebase denied the picture change. Please try again.',
      'unauthenticated' =>
        'Your session changed. Log in again to change your picture.',
      'unavailable' || 'deadline-exceeded' =>
        'Could not reach Firebase. Check your connection and try again.',
      'picture-pending' => 'A picture change is already waiting to finish.',
      _ => 'Could not update your picture. Please try again.',
    };
  }
  return 'Could not update your picture. Please try again.';
}
