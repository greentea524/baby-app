import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../local_mode.dart';
import 'auth_repository.dart';

final firebaseAuthProvider = Provider<FirebaseAuth>((ref) {
  return FirebaseAuth.instance;
});

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  return AuthRepository(ref.watch(firebaseAuthProvider));
});

/// Streams the signed-in user (or null). The router watches this to gate
/// access to the app shell.
final authStateProvider = StreamProvider<User?>((ref) {
  return ref.watch(authRepositoryProvider).authStateChanges();
});

/// Just the signed-in uid, or null.
///
/// Split from [authStateProvider] because a `User` cannot be constructed
/// without Firebase, so anything that only needs the uid was untestable
/// while it had to go through one. Ownership checks are exactly that (#28).
final currentUidProvider = Provider<String?>((ref) {
  final uid = ref.watch(authStateProvider).value?.uid;
  if (uid != null) return uid;
  return ref.watch(isLocalModeProvider) ? localCaregiverUid : null;
});

/// Whether Sign in with Apple is offered on [LoginScreen].
///
/// Defaults to [kAppleSignInEnabled]; exposed as a provider so widget tests
/// can verify both states.
final appleSignInEnabledProvider = Provider<bool>((ref) => kAppleSignInEnabled);
