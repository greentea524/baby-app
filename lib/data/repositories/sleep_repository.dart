import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/sleep_event.dart';
import 'event_repository.dart';

/// Sleeps for one baby: `babies/{babyId}/sleeps/{id}`.
class SleepRepository extends TimelineRepository<SleepEvent> {
  SleepRepository(super.firestore, super.babyId, super.uid);

  @override
  String get collection => 'sleeps';

  @override
  String get timeField => 'start';

  @override
  SleepEvent fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) =>
      SleepEvent.fromDoc(doc);

  /// Marks the sleep over at [at], or still going after all with null.
  ///
  /// Only that field, as a pick-up is: the other caregiver may have changed
  /// the start or the notes since this device read it.
  Future<void> setEnd(String id, DateTime? at) => col.doc(id).update({
    'end': at == null ? null : Timestamp.fromDate(at),
    'updatedBy': uid,
    'updatedAt': FieldValue.serverTimestamp(),
  });
}
