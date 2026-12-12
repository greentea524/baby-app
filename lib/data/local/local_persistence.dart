import 'package:shared_preferences/shared_preferences.dart';

import 'local_persistence_stub.dart'
    if (dart.library.js_interop) 'local_persistence_web.dart'
    as impl;

/// Key/value blob persistence backing [LocalDocumentStore] (#85).
///
/// Web uses browser IndexedDB (with a SharedPreferences fallback if IndexedDB
/// is blocked); non-web platforms and tests use SharedPreferences or in-memory
/// storage.
abstract class LocalPersistence {
  Future<String?> load();
  Future<void> save(String json);
  Future<void> clear();
}

/// Creates the platform-appropriate persistence backend for local-only mode.
LocalPersistence createLocalPersistence(SharedPreferences prefs) =>
    impl.createPlatformLocalPersistence(prefs);

/// In-memory persistence for fast, isolated unit and widget tests.
class MemoryLocalPersistence implements LocalPersistence {
  MemoryLocalPersistence([this._data]);

  String? _data;

  @override
  Future<String?> load() async => _data;

  @override
  Future<void> save(String json) async {
    _data = json;
  }

  @override
  Future<void> clear() async {
    _data = null;
  }
}

/// SharedPreferences-backed persistence used on non-web platforms and as a
/// fallback when browser IndexedDB is unavailable.
class SharedPreferencesLocalPersistence implements LocalPersistence {
  SharedPreferencesLocalPersistence(this._prefs);

  static const storageKey = 'baby_app_local_store_v1';

  final SharedPreferences _prefs;

  @override
  Future<String?> load() async => _prefs.getString(storageKey);

  @override
  Future<void> save(String json) async {
    await _prefs.setString(storageKey, json);
  }

  @override
  Future<void> clear() async {
    await _prefs.remove(storageKey);
  }
}
