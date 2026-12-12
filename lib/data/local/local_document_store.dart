// ignore_for_file: subtype_of_sealed_class

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';

import 'local_persistence.dart';

const _allChanged = '*';
const _tsMicrosKey = '__ts_us';
const _tsMillisKey = '__ts';

/// Lightweight [DocumentSnapshot] adapter over an in-memory local document map
/// so every model's existing `fromDoc` deserializes local records without any
/// parallel model schema (#85).
class LocalDocumentSnapshot implements DocumentSnapshot<Map<String, dynamic>> {
  LocalDocumentSnapshot(this.id, Map<String, dynamic>? raw)
    : _data = raw == null ? null : _cloneMap(raw);

  @override
  final String id;

  final Map<String, dynamic>? _data;

  @override
  bool get exists => _data != null;

  @override
  Map<String, dynamic>? data() => _data == null ? null : _cloneMap(_data);

  @override
  dynamic get(Object field) {
    final map = _data;
    if (map == null) throw StateError('Document "$id" does not exist.');
    if (field is String) {
      if (!map.containsKey(field)) {
        throw StateError('Field "$field" does not exist in "$id".');
      }
      return map[field];
    }
    throw UnsupportedError('FieldPath lookup is not supported locally.');
  }

  @override
  dynamic operator [](Object field) => get(field);

  @override
  SnapshotMetadata get metadata => throw UnimplementedError(
    'LocalDocumentSnapshot has no Firestore metadata',
  );

  @override
  DocumentReference<Map<String, dynamic>> get reference =>
      throw UnimplementedError('LocalDocumentSnapshot has no Firestore ref');
}

/// Atomic batch mutator for [LocalDocumentStore.runBatch].
class LocalStoreBatch {
  LocalStoreBatch._(this._store);

  final LocalDocumentStore _store;
  final Set<String> _touched = {};

  void set(
    String collectionPath,
    String id,
    Map<String, dynamic> data, {
    bool merge = false,
  }) {
    _store._applySet(collectionPath, id, data, merge: merge);
    _touched.add(collectionPath);
  }

  void update(String collectionPath, String id, Map<String, dynamic> patch) {
    _store._applyUpdate(collectionPath, id, patch);
    _touched.add(collectionPath);
  }

  void delete(String collectionPath, String id) {
    _store._applyDelete(collectionPath, id);
    _touched.add(collectionPath);
  }
}

/// On-device document store mirroring Baby App's Firestore collection layout
/// (`babies`, `babies/{id}/{subcollection}`, `notificationPrefs`) (#85).
///
/// Reads are instant from memory; writes update reactive streams immediately
/// and persist serially to [LocalPersistence] (IndexedDB on web).
class LocalDocumentStore {
  LocalDocumentStore(this._persistence);

  final LocalPersistence _persistence;
  final Map<String, Map<String, Map<String, dynamic>>> _collections = {};
  final StreamController<String> _changes =
      StreamController<String>.broadcast();
  final Random _random = Random();

  int _idCounter = 0;
  bool _loaded = false;
  Future<void>? _loading;
  Future<void> _saveQueue = Future.value();

  /// Loads persisted data from storage once; safe to call repeatedly.
  Future<void> ensureLoaded() {
    if (_loaded) return Future.value();
    return _loading ??= _loadNow();
  }

  Future<void> _loadNow() async {
    try {
      final raw = await _persistence.load();
      if (raw != null && raw.trim().isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          final cols = decoded['collections'];
          if (cols is Map<String, dynamic>) {
            _collections.clear();
            for (final colEntry in cols.entries) {
              final docs = colEntry.value;
              if (docs is! Map<String, dynamic>) continue;
              final parsedDocs = <String, Map<String, dynamic>>{};
              for (final docEntry in docs.entries) {
                final docVal = docEntry.value;
                if (docVal is Map<String, dynamic>) {
                  parsedDocs[docEntry.key] = _decodeMap(docVal);
                }
              }
              if (parsedDocs.isNotEmpty) {
                _collections[colEntry.key] = parsedDocs;
              }
            }
          }
        }
      }
    } catch (_) {
      // Corrupt or unreadable blob: start clean rather than crashing boot.
    } finally {
      _loaded = true;
      _notify(_allChanged);
    }
  }

  /// Generates a unique, Firestore-safe document ID.
  String generateId([String prefix = 'loc']) {
    _idCounter++;
    final ts = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
    final rand = _random.nextInt(1 << 20).toRadixString(36).padLeft(4, '0');
    return '${prefix}_${ts}_${_idCounter.toRadixString(36)}_$rand';
  }

  /// Whether at least one baby profile is stored locally.
  bool get hasData => (_collections['babies']?.isNotEmpty ?? false);

  /// Emits [hasData] immediately and whenever local babies change.
  Stream<bool> watchHasData() =>
      watchCollection('babies').map((docs) => docs.isNotEmpty);

  /// All collection paths currently holding at least one document.
  List<String> get collectionPaths => _collections.keys.toList();

  Map<String, dynamic>? getDoc(String collectionPath, String id) {
    final doc = _collections[collectionPath]?[id];
    return doc == null ? null : _cloneMap(doc);
  }

  LocalDocumentSnapshot getSnapshot(String collectionPath, String id) =>
      LocalDocumentSnapshot(id, _collections[collectionPath]?[id]);

  List<LocalDocumentSnapshot> getCollection(String collectionPath) {
    final col = _collections[collectionPath];
    if (col == null || col.isEmpty) return const [];
    return [
      for (final entry in col.entries)
        LocalDocumentSnapshot(entry.key, entry.value),
    ];
  }

  int countCollection(String collectionPath) =>
      _collections[collectionPath]?.length ?? 0;

  /// Emits all documents in [collectionPath] immediately on subscribe and on
  /// every mutation touching [collectionPath].
  Stream<List<LocalDocumentSnapshot>> watchCollection(String collectionPath) {
    late final StreamController<List<LocalDocumentSnapshot>> controller;
    StreamSubscription<String>? sub;
    controller = StreamController<List<LocalDocumentSnapshot>>(
      onListen: () {
        if (!controller.isClosed) {
          controller.add(getCollection(collectionPath));
        }
        sub = _changes.stream.listen((changed) {
          if (changed == collectionPath || changed == _allChanged) {
            if (!controller.isClosed) {
              controller.add(getCollection(collectionPath));
            }
          }
        });
      },
      onCancel: () => sub?.cancel(),
    );
    return controller.stream;
  }

  /// Emits the snapshot for [id] in [collectionPath] immediately and on updates.
  Stream<LocalDocumentSnapshot> watchDoc(String collectionPath, String id) {
    late final StreamController<LocalDocumentSnapshot> controller;
    StreamSubscription<String>? sub;
    controller = StreamController<LocalDocumentSnapshot>(
      onListen: () {
        if (!controller.isClosed) {
          controller.add(getSnapshot(collectionPath, id));
        }
        sub = _changes.stream.listen((changed) {
          if (changed == collectionPath || changed == _allChanged) {
            if (!controller.isClosed) {
              controller.add(getSnapshot(collectionPath, id));
            }
          }
        });
      },
      onCancel: () => sub?.cancel(),
    );
    return controller.stream;
  }

  Future<void> setDoc(
    String collectionPath,
    String id,
    Map<String, dynamic> data, {
    bool merge = false,
  }) {
    _applySet(collectionPath, id, data, merge: merge);
    _notify(collectionPath);
    return _enqueueSave();
  }

  Future<void> updateDoc(
    String collectionPath,
    String id,
    Map<String, dynamic> patch,
  ) {
    _applyUpdate(collectionPath, id, patch);
    _notify(collectionPath);
    return _enqueueSave();
  }

  Future<void> deleteDoc(String collectionPath, String id) {
    _applyDelete(collectionPath, id);
    _notify(collectionPath);
    return _enqueueSave();
  }

  /// Applies multiple mutations atomically in memory with one persisted save.
  Future<void> runBatch(void Function(LocalStoreBatch batch) action) {
    final batch = LocalStoreBatch._(this);
    action(batch);
    for (final col in batch._touched) {
      _notify(col);
    }
    return _enqueueSave();
  }

  /// Deletes every local collection and clears durable storage.
  Future<void> clearAll() {
    _collections.clear();
    _notify(_allChanged);
    _saveQueue = _saveQueue.then((_) => _persistence.clear());
    return _saveQueue;
  }

  /// Waits for any queued writes to finish persisting.
  Future<void> flush() => _saveQueue;

  void dispose() {
    _changes.close();
  }

  void _applySet(
    String collectionPath,
    String id,
    Map<String, dynamic> data, {
    required bool merge,
  }) {
    final col = _collections.putIfAbsent(collectionPath, () => {});
    final normalized = _cloneMap(data);
    if (merge && col.containsKey(id)) {
      col[id] = {...col[id]!, ...normalized};
    } else {
      col[id] = normalized;
    }
  }

  void _applyUpdate(
    String collectionPath,
    String id,
    Map<String, dynamic> patch,
  ) {
    final col = _collections[collectionPath];
    final existing = col?[id];
    if (existing == null) return;
    final next = _cloneMap(existing);
    for (final entry in patch.entries) {
      final key = entry.key;
      final value = entry.value;
      if (key.contains('.')) {
        final parts = key.split('.');
        var target = next;
        for (var i = 0; i < parts.length - 1; i++) {
          final current = target[parts[i]];
          if (current is Map<String, dynamic>) {
            target = current;
          } else {
            final nested = <String, dynamic>{};
            target[parts[i]] = nested;
            target = nested;
          }
        }
        target[parts.last] = _cloneValue(value);
      } else {
        next[key] = _cloneValue(value);
      }
    }
    col![id] = next;
  }

  void _applyDelete(String collectionPath, String id) {
    final col = _collections[collectionPath];
    if (col == null) return;
    col.remove(id);
    if (col.isEmpty) _collections.remove(collectionPath);
  }

  void _notify(String collectionPath) {
    if (!_changes.isClosed) _changes.add(collectionPath);
  }

  Future<void> _enqueueSave() {
    final payload = jsonEncode({
      'version': 1,
      'collections': {
        for (final colEntry in _collections.entries)
          colEntry.key: {
            for (final docEntry in colEntry.value.entries)
              docEntry.key: _encodeMap(docEntry.value),
          },
      },
    });
    _saveQueue = _saveQueue.then((_) => _persistence.save(payload));
    return _saveQueue;
  }
}

Map<String, dynamic> _cloneMap(Map<String, dynamic> map) => {
  for (final entry in map.entries) entry.key: _cloneValue(entry.value),
};

dynamic _cloneValue(dynamic value) {
  if (value is Timestamp) {
    return Timestamp.fromMicrosecondsSinceEpoch(value.microsecondsSinceEpoch);
  }
  if (value is DateTime) return Timestamp.fromDate(value);
  if (value is Map<String, dynamic>) return _cloneMap(value);
  if (value is Map) {
    return {
      for (final entry in value.entries)
        entry.key.toString(): _cloneValue(entry.value),
    };
  }
  if (value is List) return [for (final item in value) _cloneValue(item)];
  return value;
}

Map<String, dynamic> _encodeMap(Map<String, dynamic> map) => {
  for (final entry in map.entries) entry.key: _encodeValue(entry.value),
};

dynamic _encodeValue(dynamic value) {
  if (value is Timestamp) {
    return {_tsMicrosKey: value.microsecondsSinceEpoch};
  }
  if (value is DateTime) {
    return {_tsMicrosKey: value.microsecondsSinceEpoch};
  }
  if (value is Map<String, dynamic>) return _encodeMap(value);
  if (value is Map) {
    return {
      for (final entry in value.entries)
        entry.key.toString(): _encodeValue(entry.value),
    };
  }
  if (value is List) return [for (final item in value) _encodeValue(item)];
  return value;
}

Map<String, dynamic> _decodeMap(Map<String, dynamic> map) => {
  for (final entry in map.entries) entry.key: _decodeValue(entry.value),
};

dynamic _decodeValue(dynamic value) {
  if (value is Map<String, dynamic>) {
    if (value.length == 1 && value[_tsMicrosKey] is int) {
      return Timestamp.fromMicrosecondsSinceEpoch(value[_tsMicrosKey] as int);
    }
    if (value.length == 1 && value[_tsMillisKey] is int) {
      return Timestamp.fromMillisecondsSinceEpoch(value[_tsMillisKey] as int);
    }
    return _decodeMap(value);
  }
  if (value is List) return [for (final item in value) _decodeValue(item)];
  return value;
}
