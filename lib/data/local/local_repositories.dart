import 'package:cloud_firestore/cloud_firestore.dart';

import '../../features/away/auto_feed.dart';
import '../../features/common/sync_notice.dart';
import '../../features/fridge/fridge_order.dart';
import '../models/appointment.dart';
import '../models/baby.dart';
import '../models/baby_event.dart';
import '../models/care_stay.dart';
import '../models/caregiver_invite.dart';
import '../models/daily_check.dart';
import '../models/diaper_event.dart';
import '../models/feeding_event.dart';
import '../models/fridge_bottle.dart';
import '../models/fridge_log_entry.dart';
import '../models/growth_measurement.dart';
import '../models/medication_event.dart';
import '../models/notification_prefs.dart';
import '../models/pumping_event.dart';
import '../models/sleep_event.dart';
import '../repositories/appointments_repository.dart';
import '../repositories/babies_repository.dart';
import '../repositories/baby_data.dart';
import '../repositories/checks_repository.dart';
import '../repositories/diaper_repository.dart';
import '../repositories/event_repository.dart';
import '../repositories/feeding_repository.dart';
import '../repositories/fridge_repository.dart';
import '../repositories/growth_repository.dart';
import '../repositories/medication_repository.dart';
import '../repositories/notification_prefs_repository.dart';
import '../repositories/pumping_repository.dart';
import '../repositories/sleep_repository.dart';
import '../repositories/stays_repository.dart';
import 'local_document_store.dart';

/// Guard passed to Firestore-typed superclasses so any unoverridden Firestore
/// call fails loudly instead of silently talking to Firebase in local mode.
class _LocalOnlyFirestore implements FirebaseFirestore {
  const _LocalOnlyFirestore();

  @override
  dynamic noSuchMethod(Invocation invocation) => throw StateError(
    'Firestore must not be accessed in local-only mode '
    '(${invocation.memberName}).',
  );
}

const _localOnlyFirestore = _LocalOnlyFirestore();

mixin _LocalEventMixin<T extends BabyEvent> on EventRepository<T> {
  LocalDocumentStore get store;

  String get _path => 'babies/$babyId/$collection';

  @override
  Future<String> add(T event) async {
    final id = store.generateId(collection);
    await store.setDoc(_path, id, {
      ...event.toMap(),
      'createdBy': uid,
      'createdAt': Timestamp.now(),
    });
    return id;
  }

  @override
  ({String id, Future<void> written}) addNow(T event) {
    final id = store.generateId(collection);
    return (
      id: id,
      written: store.setDoc(_path, id, {
        ...event.toMap(),
        'createdBy': uid,
        'createdAt': Timestamp.now(),
      }),
    );
  }

  @override
  Future<void> update(T event) => store.updateDoc(_path, event.id, {
    ...event.toMap(),
    'updatedBy': uid,
    'updatedAt': Timestamp.now(),
  });

  @override
  Future<void> delete(String id) => store.deleteDoc(_path, id);

  @override
  Future<void> putBack(T event) => store.setDoc(_path, event.id, {
    ...event.toMap(),
    'createdBy': uid,
    'createdAt': Timestamp.now(),
  });

  List<T> _queryDocs(
    List<LocalDocumentSnapshot> docs, {
    bool descending = false,
    DateTime? start,
    DateTime? end,
    int? limit,
  }) {
    final matched = <(DateTime, LocalDocumentSnapshot)>[];
    for (final doc in docs) {
      final raw = doc.data()?[timeField];
      if (raw is! Timestamp) continue;
      final at = raw.toDate();
      if (start != null && at.isBefore(start)) continue;
      if (end != null && !at.isBefore(end)) continue;
      matched.add((at, doc));
    }
    matched.sort((a, b) {
      final cmp = descending ? b.$1.compareTo(a.$1) : a.$1.compareTo(b.$1);
      if (cmp != 0) return cmp;
      return a.$2.id.compareTo(b.$2.id);
    });
    final capped = limit != null && matched.length > limit
        ? matched.sublist(0, limit)
        : matched;
    return [for (final entry in capped) fromDoc(entry.$2)];
  }
}

mixin _LocalTimelineMixin<T extends BabyEvent>
    on TimelineRepository<T>, _LocalEventMixin<T> {
  @override
  Stream<List<T>> watchRecent({int limit = 50}) => store
      .watchCollection(_path)
      .map((docs) => _queryDocs(docs, descending: true, limit: limit));

  @override
  Stream<SyncStatus> watchSync({int limit = 50}) =>
      Stream.value((fromCache: false, pending: false));

  @override
  Stream<List<T>> watchForDay(DateTime day) {
    final start = DateTime(day.year, day.month, day.day);
    return watchBetween(start, start.add(const Duration(days: 1)));
  }

  @override
  Stream<List<T>> watchSince(DateTime start) => store
      .watchCollection(_path)
      .map((docs) => _queryDocs(docs, start: start));

  @override
  Stream<List<T>> watchBetween(DateTime start, DateTime end) => store
      .watchCollection(_path)
      .map((docs) => _queryDocs(docs, start: start, end: end));

  @override
  Future<List<T>> fetchRange(DateTime start, DateTime end) async =>
      _queryDocs(store.getCollection(_path), start: start, end: end);
}

class LocalFeedingRepository extends FeedingRepository
    with _LocalEventMixin<FeedingEvent>, _LocalTimelineMixin<FeedingEvent> {
  LocalFeedingRepository(this.store, String babyId, String uid)
    : super(_localOnlyFirestore, babyId, uid);

  @override
  final LocalDocumentStore store;
}

class LocalDiaperRepository extends DiaperRepository
    with _LocalEventMixin<DiaperEvent>, _LocalTimelineMixin<DiaperEvent> {
  LocalDiaperRepository(this.store, String babyId, String uid)
    : super(_localOnlyFirestore, babyId, uid);

  @override
  final LocalDocumentStore store;
}

class LocalPumpingRepository extends PumpingRepository
    with _LocalEventMixin<PumpingEvent>, _LocalTimelineMixin<PumpingEvent> {
  LocalPumpingRepository(this.store, String babyId, String uid)
    : super(_localOnlyFirestore, babyId, uid);

  @override
  final LocalDocumentStore store;
}

class LocalMedicationRepository extends MedicationRepository
    with
        _LocalEventMixin<MedicationEvent>,
        _LocalTimelineMixin<MedicationEvent> {
  LocalMedicationRepository(this.store, String babyId, String uid)
    : super(_localOnlyFirestore, babyId, uid);

  @override
  final LocalDocumentStore store;
}

class LocalChecksRepository extends ChecksRepository
    with _LocalEventMixin<DailyCheck>, _LocalTimelineMixin<DailyCheck> {
  LocalChecksRepository(this.store, String babyId, String uid)
    : super(_localOnlyFirestore, babyId, uid);

  @override
  final LocalDocumentStore store;
}

class LocalSleepRepository extends SleepRepository
    with _LocalEventMixin<SleepEvent>, _LocalTimelineMixin<SleepEvent> {
  LocalSleepRepository(this.store, String babyId, String uid)
    : super(_localOnlyFirestore, babyId, uid);

  @override
  final LocalDocumentStore store;

  @override
  Future<void> setEnd(String id, DateTime? at) => store.updateDoc(_path, id, {
    'end': at == null ? null : Timestamp.fromDate(at),
    'updatedBy': uid,
    'updatedAt': Timestamp.now(),
  });
}

class LocalStaysRepository extends StaysRepository
    with _LocalEventMixin<CareStay>, _LocalTimelineMixin<CareStay> {
  LocalStaysRepository(this.store, String babyId, String uid)
    : super(_localOnlyFirestore, babyId, uid);

  @override
  final LocalDocumentStore store;

  @override
  Future<void> setPickedUp(String id, DateTime? at) =>
      store.updateDoc(_path, id, {
        'pickedUpAt': at == null ? null : Timestamp.fromDate(at),
        'updatedBy': uid,
        'updatedAt': Timestamp.now(),
      });
}

class LocalGrowthRepository extends GrowthRepository
    with _LocalEventMixin<GrowthMeasurement> {
  LocalGrowthRepository(this.store, String babyId, String uid)
    : super(_localOnlyFirestore, babyId, uid);

  @override
  final LocalDocumentStore store;

  @override
  Stream<List<GrowthMeasurement>> watchAll() =>
      store.watchCollection(_path).map(_queryDocs);

  @override
  Future<List<GrowthMeasurement>> fetchAll() async =>
      _queryDocs(store.getCollection(_path));
}

class LocalAppointmentsRepository extends AppointmentsRepository
    with _LocalEventMixin<Appointment> {
  LocalAppointmentsRepository(this.store, String babyId, String uid)
    : super(_localOnlyFirestore, babyId, uid);

  @override
  final LocalDocumentStore store;

  @override
  Stream<List<Appointment>> watchAll({int limit = 200}) => store
      .watchCollection(_path)
      .map((docs) => _queryDocs(docs, limit: limit));
}

class LocalFridgeRepository extends FridgeRepository
    with _LocalEventMixin<FridgeBottle> {
  LocalFridgeRepository(this.store, String babyId, String uid)
    : super(_localOnlyFirestore, babyId, uid);

  @override
  final LocalDocumentStore store;

  String get _logPath => 'babies/$babyId/fridgeLog';

  Map<String, dynamic> _localCreated(FridgeBottle bottle) => {
    ...bottle.toMap(),
    'createdBy': uid,
    'createdAt': Timestamp.now(),
  };

  Map<String, dynamic> _localLogged(FridgeLogEntry entry) => {
    ...entry.toMap(),
    'createdBy': uid,
    'createdAt': Timestamp.now(),
  };

  @override
  Stream<List<FridgeLogEntry>> watchLog({int limit = 100}) =>
      store.watchCollection(_logPath).map((docs) {
        final entries = [for (final doc in docs) ?FridgeLogEntry.fromDoc(doc)]
          ..sort((a, b) => b.at.compareTo(a.at));
        return entries.length > limit ? entries.sublist(0, limit) : entries;
      });

  @override
  Future<String> add(FridgeBottle event) async {
    final id = store.generateId(collection);
    final placed = FridgeBottle(
      id: id,
      filledAt: event.filledAt,
      amountMl: event.amountMl,
      kind: event.kind,
      notes: event.notes,
      pumpId: event.pumpId,
      parts: event.parts,
      placeAt: event.placeAt,
      vessel: event.vessel,
      queuedAt: event.queuedAt,
    );
    await store.runBatch((batch) {
      batch.set(_path, id, _localCreated(placed));
      batch.set(
        _logPath,
        store.generateId('flog'),
        _localLogged(
          FridgeLogEntry.of(FridgeAction.added, placed, at: DateTime.now()),
        ),
      );
    });
    return id;
  }

  @override
  Future<void> remove(FridgeBottle bottle) =>
      _takeOffLocal(bottle, FridgeAction.removed);

  @override
  Future<void> finish(FridgeBottle bottle) =>
      _takeOffLocal(bottle, FridgeAction.fed);

  Future<void> _takeOffLocal(FridgeBottle bottle, FridgeAction why) =>
      store.runBatch((batch) {
        batch.delete(_path, bottle.id);
        batch.set(
          _logPath,
          store.generateId('flog'),
          _localLogged(FridgeLogEntry.of(why, bottle, at: DateTime.now())),
        );
      });

  @override
  Future<void> unqueue(Iterable<FridgeBottle> bottles) async {
    final stale = [
      for (final b in bottles)
        if (b.queuedAt != null) b,
    ];
    if (stale.isEmpty) return;
    await store.runBatch((batch) {
      for (final b in stale) {
        batch.update(_path, b.id, {
          'queuedAt': null,
          'updatedBy': uid,
          'updatedAt': Timestamp.now(),
        });
      }
    });
  }

  @override
  Future<void> restore(FridgeLogEntry removed) {
    final bottle = removed.bottle;
    return store.runBatch((batch) {
      batch.set(_path, bottle.id, _localCreated(bottle));
      batch.set(
        _logPath,
        store.generateId('flog'),
        _localLogged(
          FridgeLogEntry.of(FridgeAction.restored, bottle, at: DateTime.now()),
        ),
      );
    });
  }

  @override
  Stream<List<FridgeBottle>> watchAll() =>
      store.watchCollection(_path).map(_queryDocs);

  @override
  Stream<FridgeSync> watchSync() =>
      Stream.value((fromCache: false, pending: false));

  @override
  Future<void> split(FridgeBottle bottle, double firstMl) {
    final freshId = store.generateId(collection);
    final (:kept, :sibling) = splitBottle(bottle, firstMl, siblingId: freshId);
    return store.runBatch((batch) {
      batch.set(_path, freshId, _localCreated(sibling));
      batch.update(_path, bottle.id, {
        ...kept.toMap(),
        'updatedBy': uid,
        'updatedAt': Timestamp.now(),
      });
      batch.set(
        _logPath,
        store.generateId('flog'),
        _localLogged(
          FridgeLogEntry.of(
            FridgeAction.split,
            bottle,
            at: DateTime.now(),
            otherMl: sibling.amountMl,
          ),
        ),
      );
    });
  }

  @override
  Future<void> combine(
    FridgeBottle kept,
    FridgeBottle poured, {
    double? pourMl,
  }) {
    final pour = pourMl ?? poured.amountMl;
    return store.runBatch((batch) {
      batch.set(
        _logPath,
        store.generateId('flog'),
        _localLogged(
          FridgeLogEntry.of(
            FridgeAction.combined,
            poured,
            at: DateTime.now(),
            otherMl: pour,
          ),
        ),
      );
      batch.update(_path, kept.id, {
        ...combined(kept, poured, pourMl: pour).toMap(),
        'updatedBy': uid,
        'updatedAt': Timestamp.now(),
      });
      switch (pouredRemainder(poured, pour)) {
        case final left?:
          batch.update(_path, poured.id, {
            'amountMl': left.amountMl,
            'notes': left.notes,
            'updatedBy': uid,
            'updatedAt': Timestamp.now(),
          });
        case null:
          batch.delete(_path, poured.id);
      }
    });
  }
}

class LocalBabiesRepository extends BabiesRepository {
  LocalBabiesRepository(this._store, this._uid)
    : super(_localOnlyFirestore, _uid);

  final LocalDocumentStore _store;
  final String _uid;

  @override
  Stream<List<Baby>> watchBabies() => _store
      .watchCollection('babies')
      .map(
        (docs) =>
            docs.map(Baby.fromDoc).toList()
              ..sort((a, b) => a.birthDate.compareTo(b.birthDate)),
      );

  @override
  ({String id, Future<void> written}) addBaby({
    required String name,
    required DateTime birthDate,
    BabySex? sex,
    BabyAvatar avatar = BabyAvatar.baby,
  }) {
    final id = _store.generateId('baby');
    return (
      id: id,
      written: _store.setDoc('babies', id, {
        'name': name,
        'birthDate': Timestamp.fromDate(birthDate),
        'sex': sex?.name,
        'avatar': avatar.name,
        'ownerUid': _uid,
        'members': {_uid: CaregiverRole.owner.name},
        'memberUids': [_uid],
        'createdAt': Timestamp.now(),
      }),
    );
  }

  @override
  Future<void> updateBaby(Baby baby) =>
      _store.updateDoc('babies', baby.id, baby.toProfileMap());

  @override
  Future<void> updateChecklist(String babyId, List<ChecklistItem> items) =>
      _store.updateDoc('babies', babyId, {
        'checklist': [for (final item in items) item.toMap()],
      });

  @override
  Future<void> setMyName(String babyId, String name) =>
      _store.updateDoc('babies', babyId, {'memberNames.$_uid': name});

  @override
  Stream<List<CaregiverInvite>> watchInvitesForBaby(String babyId) =>
      Stream.value(const []);

  @override
  Stream<List<CaregiverInvite>> watchIncomingInvites(String email) =>
      Stream.value(const []);

  @override
  Future<void> inviteCaregiver({
    required String babyId,
    required String babyName,
    required String email,
    CaregiverRole role = CaregiverRole.editor,
  }) => Future.error(
    UnsupportedError('Turn on cloud sync in Settings to invite caregivers.'),
  );

  @override
  Future<void> revokeInvite(String babyId, String email) => Future.error(
    UnsupportedError('Turn on cloud sync in Settings to manage invites.'),
  );

  @override
  Future<void> removeMember(String babyId, String uid) => Future.error(
    UnsupportedError('Turn on cloud sync in Settings to manage caregivers.'),
  );

  @override
  Future<void> leaveBaby(String babyId) => Future.error(
    UnsupportedError('Turn on cloud sync in Settings to manage caregivers.'),
  );

  @override
  Future<void> acceptInvite(CaregiverInvite invite) => Future.error(
    UnsupportedError('Turn on cloud sync in Settings to accept invites.'),
  );

  @override
  Future<void> declineInvite(CaregiverInvite invite) => Future.error(
    UnsupportedError('Turn on cloud sync in Settings to decline invites.'),
  );
}

class LocalNotificationPrefsRepository extends NotificationPrefsRepository {
  LocalNotificationPrefsRepository(this._store, this._uid)
    : super(_localOnlyFirestore, _uid);

  final LocalDocumentStore _store;
  final String _uid;

  @override
  Stream<NotificationPrefs> watch() =>
      _store.watchDoc('notificationPrefs', _uid).map(NotificationPrefs.fromDoc);

  @override
  Future<void> save(NotificationPrefs prefs) =>
      _store.setDoc('notificationPrefs', _uid, prefs.toMap(), merge: true);

  @override
  Future<void> saveReminderCadence({
    required int intervalMinutes,
    required bool remindersOff,
  }) => _store.setDoc('notificationPrefs', _uid, {
    'reminderIntervalMinutes': intervalMinutes,
    'remindersOff': remindersOff,
  }, merge: true);

  @override
  Future<void> savePumpCadence({required int intervalMinutes}) => _store.setDoc(
    'notificationPrefs',
    _uid,
    {'pumpIntervalMinutes': intervalMinutes},
    merge: true,
  );
}

class LocalBabyData extends BabyData {
  LocalBabyData(this._store) : super(_localOnlyFirestore);

  final LocalDocumentStore _store;

  @override
  Future<Map<String, int>> countAll(String babyId) async {
    final counts = <String, int>{};
    for (final name in BabyData.collections) {
      final n = _store.countCollection('babies/$babyId/$name');
      if (n > 0) counts[name] = n;
    }
    return counts;
  }

  @override
  Future<int> clearRetired(String babyId) async {
    var removed = 0;
    await _store.runBatch((batch) {
      for (final name in BabyData.retired) {
        final path = 'babies/$babyId/$name';
        for (final doc in _store.getCollection(path)) {
          batch.delete(path, doc.id);
          removed++;
        }
      }
    });
    return removed;
  }

  @override
  Future<void> deleteAll(
    String babyId, {
    void Function(int)? onProgress,
  }) async {
    var done = 0;
    await _store.runBatch((batch) {
      for (final name in BabyData.collections) {
        final path = 'babies/$babyId/$name';
        for (final doc in _store.getCollection(path)) {
          batch.delete(path, doc.id);
          done++;
        }
      }
      batch.delete('babies', babyId);
    });
    if (done > 0) onProgress?.call(done);
  }
}

/// Local-mode equivalent of [logAutoFeeds] for drop-off automatic feeds (#85).
Future<int> localLogAutoFeeds({
  required LocalDocumentStore store,
  required String babyId,
  required String uid,
  required String stayId,
  required DateTime? lastFeed,
  required DateTime until,
}) async {
  final staysPath = 'babies/$babyId/stays';
  final feedingsPath = 'babies/$babyId/feedings';
  final snap = store.getSnapshot(staysPath, stayId);
  if (!snap.exists) return 0;

  final stay = CareStay.fromDoc(snap);
  final times = autoFeedTimes(stay: stay, lastFeed: lastFeed, until: until);
  if (times.isEmpty) return 0;

  var written = 0;
  await store.runBatch((batch) {
    for (final t in times) {
      final id = autoFeedId(stay, t);
      if (store.getDoc(feedingsPath, id) != null) continue;
      batch.set(feedingsPath, id, {
        ...autoFeedAt(stay, t).toMap(),
        'createdBy': uid,
        'createdAt': Timestamp.now(),
      });
      written++;
    }
    batch.update(staysPath, stayId, {
      'autoUntil': Timestamp.fromDate(times.last),
      'updatedBy': uid,
      'updatedAt': Timestamp.now(),
    });
  });
  return written;
}
