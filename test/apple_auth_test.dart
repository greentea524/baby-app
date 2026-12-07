import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:baby_app/core/auth/auth_repository.dart';

void main() {
  test('Sign in with Apple defaults to disabled without build flag', () {
    expect(kAppleSignInEnabled, isFalse);
  });

  group('reauthProviderFor', () {
    test('returns AppleAuthProvider for Apple-only accounts', () {
      expect(reauthProviderFor(['apple.com']), isA<AppleAuthProvider>());
    });

    test('returns GoogleAuthProvider for Google or fallback accounts', () {
      expect(reauthProviderFor(['google.com']), isA<GoogleAuthProvider>());
      expect(reauthProviderFor(const []), isA<GoogleAuthProvider>());
      expect(
        reauthProviderFor(['apple.com', 'google.com']),
        isA<GoogleAuthProvider>(),
      );
    });
  });
}
