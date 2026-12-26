import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/accessibility/page_title.dart';
import '../../core/app_env.dart';
import '../../core/app_info.dart';
import '../../core/auth/auth_providers.dart';
import '../../core/local_mode.dart';
import '../../core/web/install_hint.dart';
import '../install/install_guide.dart';
import '../legal/privacy_link.dart';
import 'sign_in_message.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    // A redirect sign-in leaves the page and comes back here. If it failed,
    // this is the only place that ever hears about it — otherwise the screen
    // simply reappears and the button looks like it did nothing.
    WidgetsBinding.instance.addPostFrameCallback((_) => _collectRedirect());
  }

  Future<void> _collectRedirect() async {
    try {
      await ref.read(authRepositoryProvider).completeRedirectSignIn();
    } on FirebaseAuthException catch (e) {
      if (mounted) setState(() => _error = signInMessage(e));
    } catch (e) {
      if (mounted) setState(() => _error = 'Sign-in failed: $e');
    }
  }

  Future<void> _signIn({bool chooseAccount = false}) => _runSignIn(
    () => ref
        .read(authRepositoryProvider)
        .signInWithGoogle(chooseAccount: chooseAccount),
  );

  Future<void> _signInWithApple() =>
      _runSignIn(() => ref.read(authRepositoryProvider).signInWithApple());

  Future<void> _useLocalOnly() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(localDocumentStoreProvider).ensureLoaded();
      await ref.read(localModeProvider.notifier).enable();
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not start local mode: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _runSignIn(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      // The router redirect reacts to auth state; no manual navigation.
    } on FirebaseAuthException catch (e) {
      if (mounted) setState(() => _error = signInMessage(e));
    } catch (e) {
      if (mounted) setState(() => _error = 'Sign-in failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final appleEnabled = ref.watch(appleSignInEnabledProvider);
    final inviteOnly = ref.watch(inviteOnlyProvider);
    final hasIosBanner = ref.watch(iosInstallHintProvider) != null;
    final standalone = ref.watch(isStandaloneAppProvider);
    final installPlatform = ref.watch(installPlatformProvider);
    return Scaffold(
      body: Center(
        // Scrolls so the install banner, on a small iPhone at a large text
        // size, pushes the buttons down rather than off the screen.
        child: SingleChildScrollView(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(22),
                    child: Image.asset(
                      appIconAsset,
                      width: 88,
                      height: 88,
                      excludeFromSemantics: true,
                    ),
                  ),
                  const SizedBox(height: 16),
                  PageTitle(
                    'Sign in',
                    child: Text(appName, style: theme.textTheme.headlineSmall),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Sign in to track feeds, diapers, and growth across devices.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium,
                  ),
                  if (inviteOnly) ...[
                    const SizedBox(height: 8),
                    // Said before sign-in, not after: anyone who has not been
                    // invited would otherwise hand over a Google account only to
                    // be turned away, with no idea why.
                    Text(
                      'Access is by invitation.',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                  const SizedBox(height: 24),
                  // Before the button: on an iPhone, signing in here and then
                  // adding the app means signing in all over again.
                  const InstallBanner(beforeSignIn: true),
                  const SizedBox(height: 8),
                  FilledButton.icon(
                    onPressed: _busy ? null : _signIn,
                    icon: _busy
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.login),
                    label: const Text('Continue with Google'),
                  ),
                  if (appleEnabled) ...[
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      key: const ValueKey('apple-sign-in'),
                      onPressed: _busy ? null : _signInWithApple,
                      icon: const Icon(Icons.apple),
                      label: const Text('Continue with Apple'),
                    ),
                  ],
                  const SizedBox(height: 4),
                  // Signing out of the app ends the Firebase session, not the
                  // browser's Google one — so the button above takes the one
                  // account already signed in and never asks. That is the
                  // right default on a shared tablet, and a dead end for the
                  // second person in the house.
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => _signIn(chooseAccount: true),
                    child: const Text('Use a different account'),
                  ),
                  const SizedBox(height: 8),
                  const Divider(),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    key: const ValueKey('local-mode-button'),
                    onPressed: _busy ? null : _useLocalOnly,
                    icon: const Icon(Icons.phone_android_outlined),
                    label: const Text('Use on this device only (no account)'),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Stored locally on this device — turn on cloud sync '
                    'anytime in Settings.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  if (!hasIosBanner && !standalone) ...[
                    const SizedBox(height: 4),
                    TextButton.icon(
                      key: const ValueKey('login-install-guide'),
                      onPressed: () => openInstallGuide(context),
                      icon: const Icon(Icons.add_to_home_screen, size: 18),
                      label: Text(switch (installPlatform) {
                        InstallPlatform.android =>
                          'Install on Android Home Screen',
                        InstallPlatform.desktop =>
                          'Install on your phone or computer',
                        InstallPlatform.ios => 'How to install on your device',
                      }),
                    ),
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: 16),
                    Text(
                      _error!,
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                  ],
                  const SizedBox(height: 16),
                  const LegalLinks(),
                  const SizedBox(height: 8),
                  const RecaptchaNotice(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
