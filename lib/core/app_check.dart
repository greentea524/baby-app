import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Public reCAPTCHA site key (v3 or Enterprise) for Firebase App Check on Web
/// (#78). Left empty in local dev and unconfigured builds so App Check stays a
/// clean no-op until registered in Firebase Console.
const String appCheckRecaptchaSiteKey = String.fromEnvironment(
  'APP_CHECK_RECAPTCHA_SITE_KEY',
);

/// Which Web reCAPTCHA provider to use: `v3` (default, free tier on Spark) or
/// `enterprise`.
const String appCheckRecaptchaProvider = String.fromEnvironment(
  'APP_CHECK_RECAPTCHA_PROVIDER',
  defaultValue: 'v3',
);

/// Opt-in flag for App Check debug providers during local development
/// (`--dart-define=APP_CHECK_DEBUG=true`). Ignored in release builds.
const bool appCheckDebugEnabled = bool.fromEnvironment('APP_CHECK_DEBUG');

/// Optional pre-registered App Check debug token for local development.
const String appCheckDebugToken = String.fromEnvironment(
  'APP_CHECK_DEBUG_TOKEN',
);

/// Supported Web reCAPTCHA provider variants for Firebase App Check.
enum AppCheckWebProviderKind { v3, enterprise }

/// Parses [raw] into an [AppCheckWebProviderKind], defaulting to v3.
AppCheckWebProviderKind parseAppCheckWebProvider(String raw) =>
    raw.trim().toLowerCase() == 'enterprise'
    ? AppCheckWebProviderKind.enterprise
    : AppCheckWebProviderKind.v3;

/// Whether this web build carries a reCAPTCHA site key for App Check.
///
/// Overridable in tests so [RecaptchaNotice] can be verified cleanly.
final webAppCheckActiveProvider = Provider<bool>(
  (ref) => kIsWeb && appCheckRecaptchaSiteKey.trim().isNotEmpty,
);

/// Resolved platform providers passed to `FirebaseAppCheck.activate`.
class AppCheckConfig {
  const AppCheckConfig({
    this.providerWeb,
    this.providerAndroid = const AndroidPlayIntegrityProvider(),
    this.providerApple = const AppleAppAttestWithDeviceCheckFallbackProvider(),
  });

  final WebProvider? providerWeb;
  final AndroidAppCheckProvider providerAndroid;
  final AppleAppCheckProvider providerApple;
}

/// Resolves the App Check provider configuration for the current platform and
/// build flags, or returns `null` when App Check should be skipped.
///
/// Pure so every branch can be tested without a live browser or Firebase app.
AppCheckConfig? resolveAppCheckConfig({
  required bool isWeb,
  required bool debugMode,
  String recaptchaSiteKey = appCheckRecaptchaSiteKey,
  String recaptchaProvider = appCheckRecaptchaProvider,
  bool useDebugProvider = appCheckDebugEnabled,
  String debugToken = appCheckDebugToken,
}) {
  final trimmedToken = debugToken.trim();
  final tokenOrNull = trimmedToken.isEmpty ? null : trimmedToken;

  if (isWeb) {
    if (debugMode && useDebugProvider) {
      return AppCheckConfig(
        providerWeb: WebDebugProvider(debugToken: tokenOrNull),
      );
    }
    final trimmedKey = recaptchaSiteKey.trim();
    if (trimmedKey.isEmpty) return null;

    final provider = switch (parseAppCheckWebProvider(recaptchaProvider)) {
      AppCheckWebProviderKind.enterprise => ReCaptchaEnterpriseProvider(
        trimmedKey,
      ),
      AppCheckWebProviderKind.v3 => ReCaptchaV3Provider(trimmedKey),
    };
    return AppCheckConfig(providerWeb: provider);
  }

  if (debugMode) {
    if (!useDebugProvider) return null;
    return AppCheckConfig(
      providerAndroid: AndroidDebugProvider(debugToken: tokenOrNull),
      providerApple: AppleDebugProvider(debugToken: tokenOrNull),
    );
  }

  return const AppCheckConfig(
    providerAndroid: AndroidPlayIntegrityProvider(),
    providerApple: AppleAppAttestWithDeviceCheckFallbackProvider(),
  );
}

/// Activates Firebase App Check when configured for this build (#78).
///
/// Never throws: offline cold starts or browser privacy extensions blocking
/// reCAPTCHA must not stall app boot behind the loading screen.
Future<bool> activateAppCheck({
  FirebaseAppCheck? instance,
  bool isWeb = kIsWeb,
  bool debugMode = kDebugMode,
  String recaptchaSiteKey = appCheckRecaptchaSiteKey,
  String recaptchaProvider = appCheckRecaptchaProvider,
  bool useDebugProvider = appCheckDebugEnabled,
  String debugToken = appCheckDebugToken,
}) async {
  final config = resolveAppCheckConfig(
    isWeb: isWeb,
    debugMode: debugMode,
    recaptchaSiteKey: recaptchaSiteKey,
    recaptchaProvider: recaptchaProvider,
    useDebugProvider: useDebugProvider,
    debugToken: debugToken,
  );
  if (config == null) return false;

  try {
    final appCheck = instance ?? FirebaseAppCheck.instance;
    await appCheck.activate(
      providerWeb: config.providerWeb,
      providerAndroid: config.providerAndroid,
      providerApple: config.providerApple,
    );
    return true;
  } catch (e) {
    debugPrint('Firebase App Check activation skipped: $e');
    return false;
  }
}
