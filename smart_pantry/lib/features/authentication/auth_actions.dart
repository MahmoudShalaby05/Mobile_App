import 'package:firebase_auth/firebase_auth.dart';

Future<String?> signIn(
  FirebaseAuth auth, {
  required String email,
  required String password,
}) async {
  try {
    await auth.signInWithEmailAndPassword(email: email, password: password);
    return null;
  } on FirebaseAuthException catch (error) {
    return authErrorMessage(error);
  }
}

Future<String?> register(
  FirebaseAuth auth, {
  required String fullName,
  required String email,
  required String password,
}) async {
  final UserCredential credential;
  try {
    credential = await auth.createUserWithEmailAndPassword(
      email: email,
      password: password,
    );
  } on FirebaseAuthException catch (error) {
    return authErrorMessage(error);
  }

  final user = credential.user;
  if (user != null && auth.currentUser?.uid == user.uid) {
    try {
      await user.updateDisplayName(fullName);
    } on FirebaseAuthException {
      // The account already exists. Keep the session and show email in Account.
    }
  }
  return null;
}

/// Sends a reset link without exposing whether the address has an account.
Future<String?> requestPasswordReset(FirebaseAuth auth, String email) async {
  try {
    await auth.sendPasswordResetEmail(email: email);
    return null;
  } on FirebaseAuthException catch (error) {
    return switch (error.code) {
      'user-not-found' || 'user-disabled' => null,
      'invalid-email' => 'Enter a valid email address.',
      'too-many-requests' =>
        'Too many reset requests. Wait a moment and try again.',
      'network-request-failed' => 'Check your connection and try again.',
      _ => 'Could not send a reset link. Please try again.',
    };
  }
}

/// Reauthenticates and updates only the account that opened the dialog.
Future<String?> changePassword(
  FirebaseAuth auth, {
  required String uid,
  required String currentPassword,
  required String newPassword,
}) async {
  const sessionChanged =
      'Your session changed. Log in again to change your password.';
  final user = auth.currentUser;
  if (user == null || user.uid != uid) return sessionChanged;
  final email = user.email;
  if (email == null || email.isEmpty) {
    return 'Password changes require an account with an email address.';
  }

  try {
    final credential = await user.reauthenticateWithCredential(
      EmailAuthProvider.credential(email: email, password: currentPassword),
    );
    final reauthenticated = auth.currentUser;
    if (credential.user?.uid != uid || reauthenticated?.uid != uid) {
      return sessionChanged;
    }

    await reauthenticated!.updatePassword(newPassword);
    return auth.currentUser?.uid == uid ? null : sessionChanged;
  } on FirebaseAuthException catch (error) {
    switch (error.code) {
      case 'invalid-user-token':
      case 'user-token-expired':
      case 'user-disabled':
      case 'user-not-found':
        if (auth.currentUser?.uid == uid) {
          try {
            await auth.signOut();
          } on FirebaseAuthException {
            // The expired session must be refreshed before retrying.
          }
        }
        return 'Your session expired. Log in again to change your password.';
      case 'wrong-password':
      case 'invalid-credential':
      case 'invalid-login-credentials':
        return 'Your current password is incorrect.';
      case 'weak-password':
      case 'password-does-not-meet-requirements':
        return 'Choose a new password that meets the password requirements.';
      case 'network-request-failed':
        return 'Check your connection and try again.';
      case 'too-many-requests':
        return 'Too many attempts. Wait a moment and try again.';
      case 'requires-recent-login':
        return 'Log in again to change your password.';
      case 'user-mismatch':
        return sessionChanged;
      default:
        return 'Could not change your password. Please try again.';
    }
  }
}

String authErrorMessage(FirebaseAuthException error) => switch (error.code) {
  'invalid-email' => 'Enter a valid email address.',
  'invalid-credential' ||
  'invalid-login-credentials' ||
  'wrong-password' ||
  'user-not-found' ||
  'user-disabled' => 'Check your email and password and try again.',
  'email-already-in-use' => 'Unable to create an account with these details. Try logging in if you already have an account.',
  'weak-password' => 'Choose a stronger password and try again.',
  'too-many-requests' => 'Too many attempts. Wait a moment and try again.',
  'network-request-failed' => 'Check your connection and try again.',
  'operation-not-allowed' => 'Email and password sign-in is unavailable.',
  _ => 'Authentication could not be completed. Please try again.',
};
