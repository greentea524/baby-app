import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'auth/auth_providers.dart';
import 'theme/theme_mode_provider.dart';
import '../data/local/local_document_store.dart';
import '../data/local/local_persistence.dart';

/// Caregiver UID stamped onto records created while running in local-only mode.
const String localCaregiverUid = 'local';

const _localModeKey = 'local_only_mode';
const _pendingMigrationKey = 'pending_local_cloud_migration';

/// Persistent local document store (#85).
///
/// Overridden in `main()` with an IndexedDB-backed store (web) or
/// SharedPreferences-backed store (native). Falls back to in-memory storage
/// inside tests that don't override it.
final localDocumentStoreProvider = Provider<LocalDocumentStore>((ref) {
  final store = LocalDocumentStore(MemoryLocalPersistence());
  ref.onDispose(store.dispose);
  return store;
});

/// Whether the user has chosen to use the app on this device without signing in.
final localModeProvider = NotifierProvider<LocalModeNotifier, bool>(
  LocalModeNotifier.new,
);

class LocalModeNotifier extends Notifier<bool> {
  @override
  bool build() {
    try {
      return ref.read(sharedPreferencesProvider).getBool(_localModeKey) ??
          false;
    } on UnimplementedError {
      return false;
    }
  }

  Future<void> enable() async {
    state = true;
    try {
      await ref.read(sharedPreferencesProvider).setBool(_localModeKey, true);
    } on UnimplementedError {
      // Tests without SharedPreferences override keep state in memory.
    }
  }

  Future<void> disable() async {
    state = false;
    try {
      await ref.read(sharedPreferencesProvider).setBool(_localModeKey, false);
    } on UnimplementedError {
      // Tests without SharedPreferences override keep state in memory.
    }
  }
}

/// True when the user tapped "Turn on cloud sync" from local mode and may
/// return after a mobile OAuth redirect to finish migrating local data.
final pendingLocalMigrationProvider =
    NotifierProvider<PendingLocalMigrationNotifier, bool>(
      PendingLocalMigrationNotifier.new,
    );

class PendingLocalMigrationNotifier extends Notifier<bool> {
  @override
  bool build() {
    try {
      return ref
              .read(sharedPreferencesProvider)
              .getBool(_pendingMigrationKey) ??
          false;
    } on UnimplementedError {
      return false;
    }
  }

  Future<void> setPending(bool value) async {
    state = value;
    try {
      await ref
          .read(sharedPreferencesProvider)
          .setBool(_pendingMigrationKey, value);
    } on UnimplementedError {
      // Ignore in tests without SharedPreferences override.
    }
  }
}

/// True when the app is actively running in local-only mode (no Firebase user
/// signed in, and local mode enabled).
final isLocalModeProvider = Provider<bool>((ref) {
  final user = ref.watch(authStateProvider).value;
  return user == null && ref.watch(localModeProvider);
});

/// Reactive indicator of whether local-only babies exist in on-device storage
/// (used to offer cloud migration after signing in).
final localHasDataProvider = StreamProvider<bool>((ref) {
  return ref.watch(localDocumentStoreProvider).watchHasData();
});
