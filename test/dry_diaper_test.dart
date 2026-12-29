import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:baby_app/data/local/local_document_store.dart';
import 'package:baby_app/data/models/diaper_event.dart';
import 'package:baby_app/features/diaper/diaper_format.dart';

/// A change with nothing in it, and how it is stored: in a way that an app
/// from before there were any can still read.
void main() {
  final at = DateTime(2026, 12, 28, 9, 30);

  DiaperEvent change(DiaperType type, [PoopSize? size]) =>
      DiaperEvent(id: 'd', type: type, time: at, poopSize: size);

  DiaperEvent read(Map<String, dynamic> stored) =>
      DiaperEvent.fromDoc(LocalDocumentSnapshot('d', stored));

  test('every kind comes back as it was stored', () {
    for (final type in DiaperType.values) {
      expect(read(change(type).toMap()).type, type);
    }
  });

  test('an app that knows of no dry ones reads it as wet', () {
    final stored = change(DiaperType.dry).toMap();
    // The three it knows. One it does not would cost it the whole list.
    expect(stored['type'], 'wet');
    expect(stored['dry'], isTrue);
  });

  test('one logged before there were any is what it always was', () {
    for (final type in ['wet', 'dirty', 'both']) {
      final event = read({'type': type, 'time': Timestamp.fromDate(at)});
      expect(event.type.name, type);
    }
  });

  test('an edit to wet takes the mark off', () {
    // An update writes over the fields it names and leaves the rest.
    final stored = {
      ...change(DiaperType.dry).toMap(),
      ...change(DiaperType.wet).toMap(),
    };
    expect(read(stored).type, DiaperType.wet);
  });

  test('made dirty by an app that left the mark on, it is dirty', () {
    final event = read({
      ...change(DiaperType.dry).toMap(),
      'type': 'dirty',
      'poopSize': 'small',
    });
    expect((event.type, event.poopSize), (DiaperType.dirty, PoopSize.small));
  });

  test('it has neither pee nor poop, and no size', () {
    final dry = change(DiaperType.dry, PoopSize.large);
    expect((dry.hasPee, dry.hasPoop, dry.poopSize), (false, false, null));
    expect(DiaperFormat.summary(dry), 'Dry');
  });
}
