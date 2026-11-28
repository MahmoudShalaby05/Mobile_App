import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/firebase_providers.dart';
import 'profile_picture_image.dart';

const profilePictureField = 'profilePictureThumbnail';

final profilePictureStoreProvider = Provider<ProfilePictureStore>(
  (ref) => ProfilePictureStore(
    ref.watch(firestoreProvider),
    ref.watch(firebaseAuthProvider),
  ),
);

final profilePictureProvider = StreamProvider.autoDispose
    .family<Uint8List?, String>(
      (ref, uid) => ref.watch(profilePictureStoreProvider).watch(uid),
      retry: (_, _) => null,
    );

/// Member 1's single profile field. The Firestore rules enforce owner access.
class ProfilePictureStore {
  ProfilePictureStore(this._firestore, this._auth);

  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;
  final _pending = <String>{};

  DocumentReference<Map<String, dynamic>> _profile(String uid) {
    if (_auth.currentUser?.uid != uid) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'unauthenticated',
      );
    }
    return _firestore.collection('users').doc(uid);
  }

  Stream<Uint8List?> watch(String uid) =>
      _profile(uid)
          .snapshots(includeMetadataChanges: true)
          .where((snapshot) => !snapshot.metadata.hasPendingWrites)
          .map((snapshot) {
            final value = snapshot.data()?[profilePictureField];
            if (value is! Blob || !isProfileThumbnail(value.bytes)) return null;
            return value.bytes;
          })
          .distinct(listEquals);

  Future<void> save(String uid, Uint8List thumbnail) {
    if (!isProfileThumbnail(thumbnail)) {
      throw const FormatException(
        'The profile picture must be a JPEG thumbnail under 64 KiB.',
      );
    }
    return _write(
      uid,
      (profile) => profile.set({
        profilePictureField: Blob(thumbnail),
      }, SetOptions(merge: true)),
    );
  }

  Future<void> remove(String uid) => _write(
    uid,
    (profile) => profile.update({profilePictureField: FieldValue.delete()}),
  );

  Future<void> _write(
    String uid,
    Future<void> Function(DocumentReference<Map<String, dynamic>>) action,
  ) async {
    final profile = _profile(uid);
    if (!_pending.add(uid)) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'picture-pending',
      );
    }
    try {
      await action(profile);
    } finally {
      _pending.remove(uid);
    }
  }
}
