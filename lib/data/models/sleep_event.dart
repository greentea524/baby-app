import 'package:cloud_firestore/cloud_firestore.dart';

import 'baby_event.dart';

/// A stretch of sleep, from falling asleep to waking. Stored at
/// `babies/{babyId}/sleeps/{id}`.
///
/// Open — [end] null — while the baby is still asleep. That open sleep is the
/// timer: it lives in Firestore rather than on the device, as the nursing
/// timer does, because sleep is handed over. One caregiver puts the baby
/// down and the other gets them up, and both have to see the same clock.
class SleepEvent implements BabyEvent {
  const SleepEvent({
    required this.id,
    required this.start,
    this.end,
    this.notes,
  });

  @override
  final String id;

  /// When the baby fell asleep.
  final DateTime start;

  /// When they woke, or null while still asleep.
  final DateTime? end;

  final String? notes;

  bool get isActive => end == null;

  /// How long it lasted, or has lasted so far as of [now].
  Duration duration(DateTime now) {
    final d = (end ?? now).difference(start);
    return d.isNegative ? Duration.zero : d;
  }

  /// Whether this counts as night sleep rather than a nap.
  ///
  /// Worked out rather than asked, so logging stays one tap: a sleep that
  /// begins in the evening or overnight — from [nightStartsHour] to
  /// [nightEndsHour] — is night, and so is one long enough that it can only
  /// have been, however early it began. Everything else is a nap.
  ///
  /// By start time, so the label of a sleep in progress does not change
  /// while it runs, except when it crosses [nightMinimum].
  bool isNight(DateTime now) {
    final h = start.hour;
    if (h >= nightStartsHour || h < nightEndsHour) return true;
    return duration(now) >= nightMinimum;
  }

  /// From 7pm...
  static const nightStartsHour = 19;

  /// ...until 6am.
  static const nightEndsHour = 6;

  /// No nap runs this long.
  static const nightMinimum = Duration(hours: 5);

  SleepEvent copyWith({
    DateTime? start,
    DateTime? end,
    bool clearEnd = false,
    String? notes,
  }) => SleepEvent(
    id: id,
    start: start ?? this.start,
    end: clearEnd ? null : (end ?? this.end),
    notes: notes ?? this.notes,
  );

  factory SleepEvent.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data()!;
    return SleepEvent(
      id: doc.id,
      start: (data['start'] as Timestamp).toDate(),
      end: (data['end'] as Timestamp?)?.toDate(),
      notes: data['notes'] as String?,
    );
  }

  @override
  Map<String, dynamic> toMap() => {
    'start': Timestamp.fromDate(start),
    'end': end == null ? null : Timestamp.fromDate(end!),
    'notes': notes,
  };
}
