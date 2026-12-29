import 'package:cloud_firestore/cloud_firestore.dart';

import 'baby_event.dart';

/// What was in it. [dry] is a change with nothing in it, logged to say that
/// there was one.
enum DiaperType { wet, dirty, both, dry }

/// How much was in a dirty diaper (#20).
///
/// Optional everywhere. Someone logging a change one-handed at 3am should not
/// be made to answer a second question, so "not saying" is a first-class
/// answer rather than a gap to be filled in later.
enum PoopSize {
  small('Small'),
  medium('Medium'),
  large('Large');

  const PoopSize(this.label);

  final String label;

  /// Tolerant of null and of a value this build does not know, since both
  /// mean the same thing to a reader: no size recorded.
  static PoopSize? fromName(String? name) =>
      name == null ? null : values.asNameMap()[name];
}

/// A diaper change. Stored at `users/{uid}/babies/{babyId}/diapers/{id}`.
/// Full CRUD lands with the Diaper Change Logging epic (KAN-131).
class DiaperEvent implements BabyEvent {
  /// A change with no poop cannot carry a size, so it is dropped here rather
  /// than guarded at every place that reads one. That makes the bad state
  /// unrepresentable instead of merely unlikely — including for a record
  /// already stored that way.
  DiaperEvent({
    required this.id,
    required this.type,
    required this.time,
    this.notes,
    PoopSize? poopSize,
  }) : poopSize = _withPoop(type) ? poopSize : null;

  @override
  final String id;
  final DiaperType type;
  final DateTime time;
  final String? notes;

  /// How big it was, or null when nobody said.
  final PoopSize? poopSize;

  /// Whether this change has a poop component, and so can carry a
  /// [poopSize].
  bool get hasPoop => _withPoop(type);

  /// Whether this change has a pee component.
  bool get hasPee => type == DiaperType.wet || type == DiaperType.both;

  static bool _withPoop(DiaperType type) =>
      type == DiaperType.dirty || type == DiaperType.both;

  factory DiaperEvent.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data()!;
    final type = DiaperType.values.byName(data['type'] as String);
    return DiaperEvent(
      id: doc.id,
      // See [toMap]. Only on a wet one: an older version that has since made
      // it dirty knows nothing of the mark, and leaves it there.
      type: type == DiaperType.wet && data['dry'] == true
          ? DiaperType.dry
          : type,
      time: (data['time'] as Timestamp).toDate(),
      notes: data['notes'] as String?,
      // Absent on every change logged before sizes existed.
      poopSize: PoopSize.fromName(data['poopSize'] as String?),
    );
  }

  /// A dry change is stored as a wet one marked `dry`, not as a type of its
  /// own. A version from before there were any cannot read a type it does not
  /// know, and one it cannot read takes the whole list of changes with it —
  /// so on a phone yet to update it is a wet diaper, and not an empty Home.
  @override
  Map<String, dynamic> toMap() => {
    'type': (type == DiaperType.dry ? DiaperType.wet : type).name,
    // Always written, so that an edit from dry to wet takes the mark off.
    'dry': type == DiaperType.dry,
    'time': Timestamp.fromDate(time),
    'notes': notes,
    'poopSize': poopSize?.name,
  };
}
