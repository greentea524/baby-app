import 'package:baby_app/core/app_check.dart';
import 'package:baby_app/features/auth/login_screen.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('resolveAppCheckConfig (#78)', () {
    test('returns null on web when no site key is configured', () {
      expect(
        resolveAppCheckConfig(
          isWeb: true,
          debugMode: false,
          recaptchaSiteKey: '',
        ),
        isNull,
      );
      expect(
        resolveAppCheckConfig(
          isWeb: true,
          debugMode: true,
          recaptchaSiteKey: '   ',
        ),
        isNull,
      );
    });

    test('uses ReCaptchaV3Provider by default when a web site key is set', () {
      final config = resolveAppCheckConfig(
        isWeb: true,
        debugMode: false,
        recaptchaSiteKey: ' 6LcExampleSiteKey ',
      );
      expect(config, isNotNull);
      expect(config!.providerWeb, isA<ReCaptchaV3Provider>());
      expect(config.providerWeb!.siteKey, '6LcExampleSiteKey');
    });

    test('selects ReCaptchaEnterpriseProvider when configured', () {
      final config = resolveAppCheckConfig(
        isWeb: true,
        debugMode: false,
        recaptchaSiteKey: '6LcEnterpriseKey',
        recaptchaProvider: 'Enterprise',
      );
      expect(config, isNotNull);
      expect(config!.providerWeb, isA<ReCaptchaEnterpriseProvider>());
      expect(config.providerWeb!.siteKey, '6LcEnterpriseKey');
    });

    test('only allows WebDebugProvider in debug builds, never release', () {
      final debugConfig = resolveAppCheckConfig(
        isWeb: true,
        debugMode: true,
        useDebugProvider: true,
        debugToken: 'abc-123',
      );
      expect(debugConfig?.providerWeb, isA<WebDebugProvider>());
      expect(
        (debugConfig!.providerWeb! as WebDebugProvider).debugToken,
        'abc-123',
      );

      // Release build ignores useDebugProvider so a prod build can never ship
      // with the debug provider.
      final releaseWithoutKey = resolveAppCheckConfig(
        isWeb: true,
        debugMode: false,
        useDebugProvider: true,
        recaptchaSiteKey: '',
      );
      expect(releaseWithoutKey, isNull);

      final releaseWithKey = resolveAppCheckConfig(
        isWeb: true,
        debugMode: false,
        useDebugProvider: true,
        recaptchaSiteKey: '6LcProdKey',
      );
      expect(releaseWithKey?.providerWeb, isA<ReCaptchaV3Provider>());
    });

    test(
      'configures Play Integrity and App Attest fallback on native release',
      () {
        final releaseNative = resolveAppCheckConfig(
          isWeb: false,
          debugMode: false,
        );
        expect(releaseNative, isNotNull);
        expect(
          releaseNative!.providerAndroid,
          isA<AndroidPlayIntegrityProvider>(),
        );
        expect(
          releaseNative.providerApple,
          isA<AppleAppAttestWithDeviceCheckFallbackProvider>(),
        );

        // Debug native skips activation unless opted in.
        expect(resolveAppCheckConfig(isWeb: false, debugMode: true), isNull);
        final debugNative = resolveAppCheckConfig(
          isWeb: false,
          debugMode: true,
          useDebugProvider: true,
        );
        expect(debugNative?.providerAndroid, isA<AndroidDebugProvider>());
        expect(debugNative?.providerApple, isA<AppleDebugProvider>());
      },
    );

    test(
      'activateAppCheck returns false without calling SDK when skipped',
      () async {
        final activated = await activateAppCheck(
          isWeb: true,
          debugMode: false,
          recaptchaSiteKey: '',
        );
        expect(activated, isFalse);
      },
    );
  });

  group('RecaptchaNotice on LoginScreen (#78)', () {
    testWidgets('hidden when Web App Check is not active', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [webAppCheckActiveProvider.overrideWithValue(false)],
          child: const MaterialApp(home: LoginScreen()),
        ),
      );
      expect(find.byKey(const ValueKey('recaptcha-notice')), findsNothing);
    });

    testWidgets('shown with Google policy attribution when active', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [webAppCheckActiveProvider.overrideWithValue(true)],
          child: const MaterialApp(home: LoginScreen()),
        ),
      );
      final notice = find.byKey(const ValueKey('recaptcha-notice'));
      expect(notice, findsOneWidget);
      expect(find.textContaining('Protected by reCAPTCHA'), findsOneWidget);
      expect(find.textContaining('Privacy Policy'), findsOneWidget);
      expect(find.textContaining('Terms of Service'), findsOneWidget);
    });
  });
}
