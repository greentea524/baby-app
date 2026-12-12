import 'dart:async';
import 'dart:js_interop';

import 'package:shared_preferences/shared_preferences.dart';

import 'local_persistence.dart';

@JS('indexedDB')
external _IDBFactory? get _indexedDB;

extension type _IDBFactory(JSObject _) implements JSObject {
  external _IDBOpenDBRequest open(JSString name, [JSNumber version]);
}

extension type _IDBRequest(JSObject _) implements JSObject {
  external JSAny? get result;
  external JSAny? get error;
  external set onsuccess(JSFunction? handler);
  external set onerror(JSFunction? handler);
}

extension type _IDBOpenDBRequest(JSObject _) implements _IDBRequest {
  external set onupgradeneeded(JSFunction? handler);
  external set onblocked(JSFunction? handler);
}

extension type _IDBDatabase(JSObject _) implements JSObject {
  external _IDBObjectStore createObjectStore(JSString name);
  external _DOMStringList get objectStoreNames;
  external _IDBTransaction transaction(JSString storeName, JSString mode);
  external void close();
}

extension type _DOMStringList(JSObject _) implements JSObject {
  external bool contains(JSString value);
}

extension type _IDBTransaction(JSObject _) implements JSObject {
  external _IDBObjectStore objectStore(JSString name);
  external set oncomplete(JSFunction? handler);
  external set onerror(JSFunction? handler);
  external set onabort(JSFunction? handler);
}

extension type _IDBObjectStore(JSObject _) implements JSObject {
  external _IDBRequest get(JSAny key);
  external _IDBRequest put(JSAny value, JSAny key);
  external _IDBRequest delete(JSAny key);
}

LocalPersistence createPlatformLocalPersistence(SharedPreferences prefs) =>
    _IndexedDbLocalPersistence(SharedPreferencesLocalPersistence(prefs));

/// Browser IndexedDB persistence for local-only mode (#85).
///
/// Avoids localStorage's ~5 MB cap so years of logged feeds, diapers, sleeps,
/// and growth records stay comfortably on-device, while falling back to
/// SharedPreferences if a browser restricts IndexedDB.
class _IndexedDbLocalPersistence implements LocalPersistence {
  _IndexedDbLocalPersistence(this._fallback);

  static const _dbName = 'baby_app_local_v1';
  static const _storeName = 'kv';
  static const _recordKey = 'store_json';

  final LocalPersistence _fallback;

  Future<_IDBDatabase> _openDb() {
    final factory = _indexedDB;
    if (factory == null) {
      return Future.error(StateError('IndexedDB is unavailable'));
    }
    final completer = Completer<_IDBDatabase>();
    final request = factory.open(_dbName.toJS, 1.toJS);
    request.onupgradeneeded = ((JSAny? _) {
      final db = request.result! as _IDBDatabase;
      if (!db.objectStoreNames.contains(_storeName.toJS)) {
        db.createObjectStore(_storeName.toJS);
      }
    }).toJS;
    request.onsuccess = ((JSAny? _) {
      if (!completer.isCompleted) {
        completer.complete(request.result! as _IDBDatabase);
      }
    }).toJS;
    request.onerror = ((JSAny? _) {
      if (!completer.isCompleted) {
        completer.completeError(
          StateError('Failed to open IndexedDB: ${request.error}'),
        );
      }
    }).toJS;
    request.onblocked = ((JSAny? _) {
      if (!completer.isCompleted) {
        completer.completeError(StateError('IndexedDB open blocked'));
      }
    }).toJS;
    return completer.future;
  }

  @override
  Future<String?> load() async {
    try {
      final db = await _openDb();
      try {
        final tx = db.transaction(_storeName.toJS, 'readonly'.toJS);
        final store = tx.objectStore(_storeName.toJS);
        final req = store.get(_recordKey.toJS);
        final completer = Completer<String?>();
        req.onsuccess = ((JSAny? _) {
          if (!completer.isCompleted) {
            final value = req.result;
            completer.complete(
              value != null && value.isA<JSString>()
                  ? (value as JSString).toDart
                  : null,
            );
          }
        }).toJS;
        req.onerror = ((JSAny? _) {
          if (!completer.isCompleted) {
            completer.completeError(
              StateError('IndexedDB read failed: ${req.error}'),
            );
          }
        }).toJS;
        final result = await completer.future;
        if (result != null) return result;
      } finally {
        db.close();
      }
    } catch (_) {
      // Fall through to SharedPreferences fallback.
    }
    return _fallback.load();
  }

  @override
  Future<void> save(String json) async {
    try {
      final db = await _openDb();
      try {
        final tx = db.transaction(_storeName.toJS, 'readwrite'.toJS);
        final store = tx.objectStore(_storeName.toJS);
        store.put(json.toJS, _recordKey.toJS);
        final completer = Completer<void>();
        tx.oncomplete = ((JSAny? _) {
          if (!completer.isCompleted) completer.complete();
        }).toJS;
        tx.onerror = ((JSAny? _) {
          if (!completer.isCompleted) {
            completer.completeError(StateError('IndexedDB write failed'));
          }
        }).toJS;
        tx.onabort = ((JSAny? _) {
          if (!completer.isCompleted) {
            completer.completeError(StateError('IndexedDB write aborted'));
          }
        }).toJS;
        await completer.future;
        return;
      } finally {
        db.close();
      }
    } catch (_) {
      await _fallback.save(json);
    }
  }

  @override
  Future<void> clear() async {
    try {
      final db = await _openDb();
      try {
        final tx = db.transaction(_storeName.toJS, 'readwrite'.toJS);
        tx.objectStore(_storeName.toJS).delete(_recordKey.toJS);
        final completer = Completer<void>();
        tx.oncomplete = ((JSAny? _) {
          if (!completer.isCompleted) completer.complete();
        }).toJS;
        tx.onerror = ((JSAny? _) {
          if (!completer.isCompleted) completer.complete();
        }).toJS;
        tx.onabort = ((JSAny? _) {
          if (!completer.isCompleted) completer.complete();
        }).toJS;
        await completer.future;
      } finally {
        db.close();
      }
    } catch (_) {
      // Also clear fallback below.
    }
    await _fallback.clear();
  }
}
