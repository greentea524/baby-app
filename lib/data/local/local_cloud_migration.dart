import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/local_mode.dart';
import '../models/baby.dart';
import '../repositories/repository_providers.dart';
import 'local_document_store.dart';

/// Subcollections copied when upgrading from local-only storage to Firestore.
/// Excludes `invites` (none locally) and retired `diaperStock`.
const migratedSubcollections = <String>[
  'feedings',
  'diapers',
  'growth',
  'pumps',
  'meds',
  'bottles',
  'fridgeLog',
  'appointments',
  'checks',
  'stays',
  'sleeps',
];

/// Summary of local-only data available to upload to cloud sync.
class LocalMigrationSummary {
  const LocalMigrationSummary({required this.babies, required this.entries});

  final int babies;
  final int entries;

  bool get isEmpty => babies == 0;

  String describe() {
    final babyPart = babies == 1 ? '1 baby' : '$babies babies';
    if (entries == 0) return babyPart;
    final entryPart = entries == 1 ? '1 entry' : '$entries entries';
    return '$babyPart and $entryPart';
  }
}

/// Counts babies and logged entries currently stored in [store].
LocalMigrationSummary summarizeLocalData(LocalDocumentStore store) {
  final babies = store.getCollection('babies');
  var entries = 0;
  for (final baby in babies) {
    for (final col in migratedSubcollections) {
      if (col == 'fridgeLog') continue;
      entries += store.countCollection('babies/${baby.id}/$col');
    }
  }
  return LocalMigrationSummary(babies: babies.length, entries: entries);
}

/// Outcome returned by [migrateLocalDataToCloud].
class LocalMigrationResult {
  const LocalMigrationResult({
    required this.babiesMigrated,
    required this.entriesMigrated,
    required this.firstBabyId,
  });

  final int babiesMigrated;
  final int entriesMigrated;
  final String? firstBabyId;
}

/// Destination abstraction for [migrateLocalDataToCloud] so migration logic can
/// be thoroughly unit-tested without a live Firestore connection.
abstract class CloudMigrationSink {
  Future<void> writeBaby(String babyId, Map<String, dynamic> data);

  /// Existing document IDs in a subcollection, used for create-only
  /// collections (`fridgeLog`) so retrying an interrupted migration never
  /// issues a forbidden update.
  Future<Set<String>> existingDocIds(String babyId, String collection);

  Future<void> writeSubcollectionDocs(
    String babyId,
    String collection,
    List<({String id, Map<String, dynamic> data})> docs,
  );

  Future<void> writeNotificationPrefs(String uid, Map<String, dynamic> data);
}

/// Production [CloudMigrationSink] writing to Cloud Firestore in batches of 400.
class FirestoreCloudMigrationSink implements CloudMigrationSink {
  FirestoreCloudMigrationSink(this._firestore);

  static const _batchSize = 400;

  final FirebaseFirestore _firestore;

  @override
  Future<void> writeBaby(String babyId, Map<String, dynamic> data) =>
      _firestore.collection('babies').doc(babyId).set(data);

  @override
  Future<Set<String>> existingDocIds(String babyId, String collection) async {
    final snap = await _firestore
        .collection('babies')
        .doc(babyId)
        .collection(collection)
        .get();
    return {for (final doc in snap.docs) doc.id};
  }

  @override
  Future<void> writeSubcollectionDocs(
    String babyId,
    String collection,
    List<({String id, Map<String, dynamic> data})> docs,
  ) async {
    final col = _firestore
        .collection('babies')
        .doc(babyId)
        .collection(collection);
    for (var i = 0; i < docs.length; i += _batchSize) {
      final slice = docs.sublist(
        i,
        i + _batchSize > docs.length ? docs.length : i + _batchSize,
      );
      final batch = _firestore.batch();
      for (final entry in slice) {
        batch.set(col.doc(entry.id), entry.data);
      }
      await batch.commit();
    }
  }

  @override
  Future<void> writeNotificationPrefs(String uid, Map<String, dynamic> data) =>
      _firestore
          .collection('notificationPrefs')
          .doc(uid)
          .set(data, SetOptions(merge: true));
}

final cloudMigrationSinkProvider = Provider<CloudMigrationSink>(
  (ref) => FirestoreCloudMigrationSink(ref.watch(firestoreProvider)),
);

/// Copies every baby, logged subcollection record, and notification preference
/// from [store] into [sink] owned by [targetUid], clearing [store] only once
/// every write succeeds (#85).
///
/// Reuses local document IDs so retrying after a network hiccup is idempotent.
Future<LocalMigrationResult> migrateLocalDataToCloud({
  required LocalDocumentStore store,
  required CloudMigrationSink sink,
  required String targetUid,
  String? caregiverName,
  void Function(int done, int total)? onProgress,
}) async {
  await store.ensureLoaded();
  final babyDocs = store.getCollection('babies');
  if (babyDocs.isEmpty) {
    return const LocalMigrationResult(
      babiesMigrated: 0,
      entriesMigrated: 0,
      firstBabyId: null,
    );
  }

  // Keep babies in birth-date order so firstBabyId matches what the user saw.
  final babies = babyDocs.map(Baby.fromDoc).toList()
    ..sort((a, b) => a.birthDate.compareTo(b.birthDate));

  var totalDocs = 0;
  for (final baby in babies) {
    for (final col in migratedSubcollections) {
      totalDocs += store.countCollection('babies/${baby.id}/$col');
    }
  }

  final cleanName = caregiverName?.trim() ?? '';
  final now = Timestamp.now();
  var migratedEntries = 0;
  var processedDocs = 0;

  for (final baby in babies) {
    final rawBaby = store.getDoc('babies', baby.id) ?? const {};
    final createdAt = rawBaby['createdAt'] is Timestamp
        ? rawBaby['createdAt'] as Timestamp
        : now;
    final babyPayload = <String, dynamic>{
      'name': baby.name,
      'birthDate': Timestamp.fromDate(baby.birthDate),
      'sex': baby.sex?.name,
      'avatar': baby.avatar.name,
      'ownerUid': targetUid,
      'members': {targetUid: CaregiverRole.owner.name},
      'memberUids': [targetUid],
      if (baby.checklist.isNotEmpty)
        'checklist': [for (final item in baby.checklist) item.toMap()],
      if (cleanName.isNotEmpty) 'memberNames': {targetUid: cleanName},
      'createdAt': createdAt,
    };
    await sink.writeBaby(baby.id, babyPayload);

    for (final col in migratedSubcollections) {
      final path = 'babies/${baby.id}/$col';
      final docs = store.getCollection(path);
      if (docs.isEmpty) continue;

      final isCreateOnly = col == 'fridgeLog';
      final existing = isCreateOnly
          ? await sink.existingDocIds(baby.id, col)
          : const <String>{};

      final prepared = <({String id, Map<String, dynamic> data})>[];
      for (final doc in docs) {
        if (isCreateOnly && existing.contains(doc.id)) {
          processedDocs++;
          continue;
        }
        final data = doc.data();
        if (data == null) continue;
        final docCreatedAt = data['createdAt'] is Timestamp
            ? data['createdAt'] as Timestamp
            : now;
        final payload = <String, dynamic>{
          ...data,
          'createdBy': targetUid,
          'createdAt': docCreatedAt,
        };
        if (isCreateOnly) {
          payload.remove('updatedBy');
          payload.remove('updatedAt');
        } else {
          payload['updatedBy'] = targetUid;
          payload['updatedAt'] = now;
        }
        prepared.add((id: doc.id, data: payload));
      }

      if (prepared.isNotEmpty) {
        await sink.writeSubcollectionDocs(baby.id, col, prepared);
        processedDocs += prepared.length;
        if (!isCreateOnly) migratedEntries += prepared.length;
        onProgress?.call(processedDocs, totalDocs);
      }
    }
  }

  final localPrefs = store.getDoc('notificationPrefs', localCaregiverUid);
  if (localPrefs != null && localPrefs.isNotEmpty) {
    await sink.writeNotificationPrefs(targetUid, localPrefs);
  }

  await store.clearAll();
  return LocalMigrationResult(
    babiesMigrated: babies.length,
    entriesMigrated: migratedEntries,
    firstBabyId: babies.first.id,
  );
}
