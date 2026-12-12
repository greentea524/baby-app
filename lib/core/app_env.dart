import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Deployment environment selected at compile time (`--dart-define=APP_ENV=public`).
///
/// Defaults to `private` so local dev builds and `main` pushes remain locked
/// to the invite-only family project (`baby-6f5b0`) unless explicitly built for
/// the public `a-baby-app` release (#67).
const String kAppEnv = String.fromEnvironment(
  'APP_ENV',
  defaultValue: 'private',
);

/// True when compiled for the public self-serve project (`a-baby-app`).
bool get isPublicAppBuild => kAppEnv.trim().toLowerCase() == 'public';

/// Whether creating a new household requires an `allowedUsers` allowlist entry.
///
/// True on private (`baby-6f5b0`), false on public (`a-baby-app`).
bool get kInviteOnly => !isPublicAppBuild;

/// Riverpod provider exposing [kInviteOnly] so widget and provider tests can
/// verify both private (invite-only) and public (self-serve) behavior (#67).
final inviteOnlyProvider = Provider<bool>((ref) => kInviteOnly);
