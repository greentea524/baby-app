import 'package:flutter_test/flutter_test.dart';

import 'package:baby_app/data/models/activity_entry.dart';
import 'package:baby_app/data/models/sleep_event.dart';
import 'package:baby_app/features/activity/activity_filter.dart';
import 'package:baby_app/features/sleep/sleep_format.dart';

void main() {
  final day = DateTime(2026, 12, 5);
  DateTime at(int hour, [int minute = 0]) =>
      DateTime(day.year, day.month, day.day, hour, minute);
  String clock(DateTime t) =>
      '${t.hour}:${t.minute.toString().padLeft(2, '0')}';

  group('nap or night', () {
    test('a midday sleep is a nap', () {
      final s = SleepEvent(id: 'a', start: at(13), end: at(14, 30));
      expect(s.isNight(at(15)), isFalse);
      expect(SleepFormat.kind(s, at(15)), 'Nap');
    });

    test('an evening or overnight start is night, however short', () {
      // A waking at 2am splits the night in two; both halves are night.
      for (final h in [19, 22, 0, 2, 5]) {
        final s = SleepEvent(
          id: 'n$h',
          start: at(h),
          end: at(h).add(const Duration(minutes: 40)),
        );
        expect(s.isNight(at(23, 59)), isTrue, reason: 'starting at $h:00');
      }
    });

    test('6am and 6:59pm are the edges of the day', () {
      expect(SleepEvent(id: 'a', start: at(6)).isNight(at(6, 30)), isFalse);
      expect(SleepEvent(id: 'b', start: at(18, 59)).isNight(at(19)), isFalse);
    });

    test('a sleep long enough is night whenever it began', () {
      final s = SleepEvent(id: 'a', start: at(17), end: at(23));
      expect(s.isNight(at(23, 30)), isTrue);
    });

    test('a running sleep becomes night once it runs that long', () {
      final s = SleepEvent(id: 'a', start: at(14));
      expect(s.isNight(at(18, 59)), isFalse);
      expect(s.isNight(at(19)), isTrue);
    });
  });

  group('length', () {
    test('minutes alone under an hour, whole hours alone', () {
      expect(SleepFormat.length(const Duration(minutes: 42)), '42m');
      expect(SleepFormat.length(const Duration(hours: 3)), '3h');
      expect(
        SleepFormat.length(const Duration(hours: 1, minutes: 25)),
        '1h 25m',
      );
      expect(SleepFormat.length(Duration.zero), '0m');
    });

    test('never shows a minute not yet reached', () {
      expect(SleepFormat.length(const Duration(minutes: 9, seconds: 59)), '9m');
    });

    test('a sleep never lasts less than nothing', () {
      // A start stamped ahead by another device's clock.
      final s = SleepEvent(id: 'a', start: at(12, 5));
      expect(s.duration(at(12)), Duration.zero);
    });
  });

  group('details', () {
    test('a finished sleep says how long and until when', () {
      final s = SleepEvent(
        id: 'a',
        start: at(13),
        end: at(14, 25),
        notes: ' Stroller ',
      );
      expect(
        SleepFormat.details(s, at(16), clock: clock),
        '1h 25m · until 14:25 · Stroller',
      );
    });

    test('a night that ran past midnight says so', () {
      final s = SleepEvent(
        id: 'a',
        start: at(21),
        end: at(6, 10).add(const Duration(days: 1)),
      );
      expect(
        SleepFormat.details(
          s,
          at(23).add(const Duration(days: 1)),
          clock: clock,
        ),
        '9h 10m · until 6:10 next day',
      );
    });

    test('a sleep still going says for how long so far', () {
      final s = SleepEvent(id: 'a', start: at(13));
      expect(SleepFormat.title(s, at(13, 42)), 'Asleep');
      expect(SleepFormat.details(s, at(13, 42), clock: clock), '42m so far');
    });
  });

  group("today's total", () {
    test('nothing before any sleep', () {
      expect(SleepFormat.today(const [], at(12)), isNull);
    });

    test('counts only the part of last night that fell today', () {
      final night = SleepEvent(
        id: 'n',
        start: at(20).subtract(const Duration(days: 1)),
        end: at(6),
      );
      final nap = SleepEvent(id: 'p', start: at(10), end: at(11, 30));
      final today = SleepFormat.today([night, nap], at(12))!;
      expect(today.total, const Duration(hours: 7, minutes: 30));
      // Last night is not one of today's naps.
      expect(today.naps, 1);
    });

    test('a sleep in progress counts up to now', () {
      final today = SleepFormat.today([
        SleepEvent(id: 'a', start: at(13)),
      ], at(13, 40))!;
      expect(today.total, const Duration(minutes: 40));
      expect(today.naps, 1);
    });

    test("yesterday's naps are not today's", () {
      final old = SleepEvent(
        id: 'y',
        start: at(13).subtract(const Duration(days: 1)),
        end: at(14).subtract(const Duration(days: 1)),
      );
      expect(SleepFormat.today([old], at(12)), isNull);
    });
  });

  group('a forgotten timer', () {
    test('is one left running past fourteen hours', () {
      final s = SleepEvent(id: 'a', start: at(6));
      expect(SleepFormat.looksForgotten(s, at(19, 59)), isFalse);
      expect(SleepFormat.looksForgotten(s, at(20)), isTrue);
    });

    test('is never one that has ended', () {
      final s = SleepEvent(
        id: 'a',
        start: at(0),
        end: at(0).add(const Duration(hours: 20)),
      );
      expect(
        SleepFormat.looksForgotten(s, at(0).add(const Duration(days: 2))),
        isFalse,
      );
    });
  });

  group('in the activity lists', () {
    final sleep = SleepEvent(id: 's', start: at(13), end: at(14));

    test('sits at the time the baby fell asleep', () {
      expect(SleepEntry(sleep).time, at(13));
    });

    test('is merged in with everything else, in order', () {
      final merged = mergeActivities(const [], const [], sleeps: [sleep]);
      expect(merged.single, isA<SleepEntry>());
    });

    test('the Sleep filter keeps only sleeps', () {
      final entries = mergeActivities(const [], const [], sleeps: [sleep]);
      expect(applyActivityFilter(entries, ActivityFilter.sleep), entries);
      expect(applyActivityFilter(entries, ActivityFilter.feeds), isEmpty);
    });
  });

  group('stored', () {
    test('writes an explicit null end while still asleep', () {
      final map = SleepEvent(id: 'a', start: at(13)).toMap();
      expect(map.containsKey('end'), isTrue);
      expect(map['end'], isNull);
      expect(map['notes'], isNull);
    });
  });
}
