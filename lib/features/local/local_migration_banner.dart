import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/auth_providers.dart';
import '../../core/local_mode.dart';
import '../../data/local/local_cloud_migration.dart';
import '../../data/repositories/repository_providers.dart';
import '../auth/sign_in_message.dart';

/// Prompts a signed-in caregiver who still has local-only data on this device
/// to upload it to their cloud household or discard the local copy (#85).
///
/// Renders nothing in local-only mode or when no local babies exist.
class LocalMigrationBanner extends ConsumerStatefulWidget {
  const LocalMigrationBanner({super.key});

  @override
  ConsumerState<LocalMigrationBanner> createState() =>
      _LocalMigrationBannerState();
}

class _LocalMigrationBannerState extends ConsumerState<LocalMigrationBanner> {
  bool _busy = false;
  String? _error;

  Future<void> _migrate() async {
    final user = ref.read(authStateProvider).value;
    if (user == null || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });

    final messenger = ScaffoldMessenger.of(context);
    try {
      final allowed = await ref.read(mayStartHouseholdProvider.future);
      if (!allowed) {
        if (mounted) {
          setState(() {
            _busy = false;
            _error =
                'This account is not on the household invite list yet. Your '
                'local data is still safely stored on this device.';
          });
        }
        return;
      }

      final result = await migrateLocalDataToCloud(
        store: ref.read(localDocumentStoreProvider),
        sink: ref.read(cloudMigrationSinkProvider),
        targetUid: user.uid,
        caregiverName: caregiverNameOf(user.displayName, user.email),
      );

      await ref.read(localModeProvider.notifier).disable();
      await ref.read(pendingLocalMigrationProvider.notifier).setPending(false);
      if (result.firstBabyId != null) {
        await ref
            .read(selectedBabyIdProvider.notifier)
            .select(result.firstBabyId!);
      }

      if (mounted) {
        setState(() => _busy = false);
      }
      final summary = LocalMigrationSummary(
        babies: result.babiesMigrated,
        entries: result.entriesMigrated,
      ).describe();
      messenger.showSnackBar(
        SnackBar(content: Text('Moved $summary to cloud sync.')),
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error =
              'Could not finish moving local data ($e). Your local data is '
              'still intact — try again when online.';
        });
      }
    }
  }

  Future<void> _discard() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Discard local-only data?'),
        content: const Text(
          'This removes the data stored locally on this device. Your cloud '
          'account will not be affected.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await ref.read(localDocumentStoreProvider).clearAll();
    await ref.read(localModeProvider.notifier).disable();
    await ref.read(pendingLocalMigrationProvider.notifier).setPending(false);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Local-only data discarded.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authStateProvider).value;
    final hasLocalData = ref.watch(localHasDataProvider).value ?? false;
    if (user == null || !hasLocalData) return const SizedBox.shrink();

    final summary = summarizeLocalData(ref.watch(localDocumentStoreProvider));
    if (summary.isEmpty) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Card(
      key: const ValueKey('local-migration-banner'),
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      color: scheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.cloud_upload_outlined,
                  color: scheme.onSecondaryContainer,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Move local data to your account?',
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: scheme.onSecondaryContainer,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Found ${summary.describe()} saved on this device. '
                        'Move them to cloud sync to back them up and share '
                        'with other caregivers.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSecondaryContainer,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                _error!,
                style: theme.textTheme.bodySmall?.copyWith(color: scheme.error),
              ),
            ],
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  key: const ValueKey('discard-local-data'),
                  onPressed: _busy ? null : _discard,
                  child: const Text('Discard local'),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  key: const ValueKey('migrate-local-to-cloud'),
                  onPressed: _busy ? null : _migrate,
                  child: _busy
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Move to cloud'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Starts Google sign-in from local-only mode to upgrade to cloud sync (#85).
///
/// On desktop (popup sign-in), migrates local babies/events immediately after
/// authentication if permitted. On mobile (redirect sign-in), marks migration
/// pending so [LocalMigrationBanner] picks it up cleanly after reload.
Future<void> startCloudSyncUpgrade(
  BuildContext context,
  WidgetRef ref, {
  bool chooseAccount = false,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  await ref.read(pendingLocalMigrationProvider.notifier).setPending(true);
  try {
    await ref
        .read(authRepositoryProvider)
        .signInWithGoogle(chooseAccount: chooseAccount);
    final user =
        ref.read(authStateProvider).value ??
        ref.read(firebaseAuthProvider).currentUser;
    if (user == null) {
      // Redirect sign-in leaves the page; keep pending flag set for return.
      return;
    }

    final store = ref.read(localDocumentStoreProvider);
    if (!store.hasData) {
      await ref.read(localModeProvider.notifier).disable();
      await ref.read(pendingLocalMigrationProvider.notifier).setPending(false);
      messenger.showSnackBar(
        const SnackBar(content: Text('Cloud sync turned on.')),
      );
      return;
    }

    final allowed = await ref.read(mayStartHouseholdProvider.future);
    if (!allowed) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'Signed in, but this account needs an invite before uploading '
            'local data.',
          ),
        ),
      );
      return;
    }

    final result = await migrateLocalDataToCloud(
      store: store,
      sink: ref.read(cloudMigrationSinkProvider),
      targetUid: user.uid,
      caregiverName: caregiverNameOf(user.displayName, user.email),
    );
    await ref.read(localModeProvider.notifier).disable();
    await ref.read(pendingLocalMigrationProvider.notifier).setPending(false);
    if (result.firstBabyId != null) {
      await ref
          .read(selectedBabyIdProvider.notifier)
          .select(result.firstBabyId!);
    }
    final summary = LocalMigrationSummary(
      babies: result.babiesMigrated,
      entries: result.entriesMigrated,
    ).describe();
    messenger.showSnackBar(
      SnackBar(content: Text('Moved $summary to cloud sync.')),
    );
  } on FirebaseAuthException catch (e) {
    await ref.read(pendingLocalMigrationProvider.notifier).setPending(false);
    messenger.showSnackBar(SnackBar(content: Text(signInMessage(e))));
  } catch (e) {
    await ref.read(pendingLocalMigrationProvider.notifier).setPending(false);
    messenger.showSnackBar(
      SnackBar(content: Text('Could not turn on cloud sync: $e')),
    );
  }
}
