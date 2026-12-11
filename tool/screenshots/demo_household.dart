// The household the marketing screenshots show: one baby, three caregivers,
// two weeks of feeds, sleeps, diapers and pumping, growth since birth, a few
// bottles in the fridge.
//
// Every time is relative to the clock the screenshots are taken at, so the
// Home card always reads "2 hr ago" rather than drifting into "3 days ago".
// The pattern repeats day to day with a little jitter, the way a real log
// does; the jitter is seeded, so two runs at the same clock time agree.

import 'dart:math';

import 'package:flutter_test/flutter_test.dart';

import 'package:baby_app/data/models/appointment.dart';
import 'package:baby_app/data/models/baby.dart';
import 'package:baby_app/data/models/baby_event.dart';
import 'package:baby_app/data/models/care_stay.dart';
import 'package:baby_app/data/models/daily_check.dart';
import 'package:baby_app/data/models/diaper_event.dart';
import 'package:baby_app/data/models/feeding_event.dart';
import 'package:baby_app/data/models/fridge_bottle.dart';
import 'package:baby_app/data/models/fridge_log_entry.dart';
import 'package:baby_app/data/models/growth_measurement.dart';
import 'package:baby_app/data/models/medication_event.dart';
import 'package:baby_app/data/models/pumping_event.dart';
import 'package:baby_app/data/models/sleep_event.dart';
import 'package:baby_app/data/repositories/appointments_repository.dart';
import 'package:baby_app/data/repositories/checks_repository.dart';
import 'package:baby_app/data/repositories/diaper_repository.dart';
import 'package:baby_app/data/repositories/feeding_repository.dart';
import 'package:baby_app/data/repositories/fridge_repository.dart';
import 'package:baby_app/data/repositories/growth_repository.dart';
import 'package:baby_app/data/repositories/medication_repository.dart';
import 'package:baby_app/data/repositories/pumping_repository.dart';
import 'package:baby_app/data/repositories/sleep_repository.dart';
import 'package:baby_app/data/repositories/stays_repository.dart';
import 'package:baby_app/features/common/sync_notice.dart';

/// Everything one demo household holds, built against [now].
class DemoHousehold {
  DemoHousehold(this.now) {
    _build();
  }

  final DateTime now;
  final _rand = Random(7);

  late final Baby baby;
  final feeds = <FeedingEvent>[];
  final diapers = <DiaperEvent>[];
  final sleeps = <SleepEvent>[];
  final pumps = <PumpingEvent>[];
  final meds = <MedicationEvent>[];
  final checks = <DailyCheck>[];
  final growth = <GrowthMeasurement>[];
  final appointments = <Appointment>[];
  final fridge = <FridgeBottle>[];

  static const days = 15;

  DateTime get _midnight => DateTime(now.year, now.month, now.day);

  /// [hour]:[minute] on the day [daysAgo] before today, nudged by up to
  /// [jitter] minutes either way. Null when that is still in the future.
  DateTime? _at(int daysAgo, int hour, int minute, {int jitter = 12}) {
    final day = _midnight.subtract(Duration(days: daysAgo));
    final shift = jitter == 0 ? 0 : _rand.nextInt(jitter * 2 + 1) - jitter;
    final t = DateTime(day.year, day.month, day.day, hour, minute + shift);
    return t.isAfter(now) ? null : t;
  }

  /// [hours] into the day [days] before today.
  DateTime _daysAgo(int days, {int hours = 0}) =>
      _midnight.subtract(Duration(days: days)).add(Duration(hours: hours));

  int _id = 0;
  String _next(String prefix) => '$prefix${_id++}';

  void _build() {
    final birth = _midnight.subtract(const Duration(days: 138));
    baby = Baby(
      id: 'ada',
      name: 'Ada',
      birthDate: birth,
      ownerUid: 'alex',
      sex: BabySex.female,
      avatar: BabyAvatar.bunny,
      members: const {
        'alex': CaregiverRole.owner,
        'sam': CaregiverRole.editor,
        'joan': CaregiverRole.editor,
      },
      memberNames: const {'alex': 'Alex', 'sam': 'Sam', 'joan': 'Joan'},
      checklist: const [
        ChecklistItem(
          id: 'vitd',
          label: 'Vitamin D',
          icon: ChecklistIcon.vitamin,
        ),
        ChecklistItem(
          id: 'tummy',
          label: 'Tummy time',
          icon: ChecklistIcon.tummyTime,
          minutes: 30,
        ),
        ChecklistItem(
          id: 'walk',
          label: 'Outside',
          icon: ChecklistIcon.outside,
        ),
      ],
    );

    const solids = [
      'Sweet potato',
      'Banana',
      'Avocado',
      'Pear',
      'Carrot',
      'Oatmeal',
    ];

    for (var d = days - 1; d >= 0; d--) {
      // Feeds: breast and bottle in turn, every three hours or so, a little
      // longer apart overnight.
      void breast(int h, int m, int minutes, BreastSide side) {
        final t = _at(d, h, m);
        if (t == null) return;
        feeds.add(
          FeedingEvent(
            id: _next('f'),
            type: FeedingType.breast,
            startTime: t,
            durationMinutes: minutes + _rand.nextInt(5) - 2,
            side: side,
          ),
        );
      }

      void bottle(int h, int m, double ml, MilkKind milk) {
        final t = _at(d, h, m);
        if (t == null) return;
        feeds.add(
          FeedingEvent(
            id: _next('f'),
            type: FeedingType.bottle,
            startTime: t,
            amountMl: ml + (_rand.nextInt(3) - 1) * 10,
            milk: milk,
          ),
        );
      }

      breast(0, 40, 14, BreastSide.left);
      bottle(4, 0, 120, MilkKind.expressed);
      breast(7, 0, 18, BreastSide.both);
      bottle(10, 5, 140, MilkKind.formula);
      breast(13, 20, 16, BreastSide.right);
      bottle(16, 30, 140, MilkKind.expressed);
      // A cluster feed some evenings; some nights she sleeps through the
      // dream feed.
      if (d % 4 == 1) breast(18, 5, 10, BreastSide.left);
      breast(19, 30, 20, BreastSide.both);
      if (d % 3 != 2) bottle(22, 15, 120, MilkKind.expressed);

      // Solids have started this week: one taste a day, late morning.
      if (d < solids.length) {
        final t = _at(d, 11, 30);
        if (t != null) {
          feeds.add(
            FeedingEvent(
              id: _next('f'),
              type: FeedingType.solids,
              startTime: t,
              notes: solids[d],
            ),
          );
        }
      }

      // Diapers, mostly wet, a dirty one or two a day.
      const changes = [
        (1, 5),
        (4, 15),
        (7, 20),
        (10, 25),
        (13, 40),
        (16, 45),
        (19, 50),
        (22, 30),
      ];
      for (final (i, (h, m)) in changes.indexed) {
        final t = _at(d, h, m);
        if (t == null) continue;
        // One dirty change every morning, a second on some afternoons.
        final roll = _rand.nextInt(10);
        final type = i == 2 || (i == 5 && roll < 4)
            ? (roll.isEven ? DiaperType.both : DiaperType.dirty)
            : DiaperType.wet;
        diapers.add(
          DiaperEvent(
            id: _next('d'),
            type: type,
            time: t,
            poopSize: type == DiaperType.wet
                ? null
                : PoopSize.values[_rand.nextInt(3)],
          ),
        );
      }

      // Sleep: the night in three stretches around the night feeds, then
      // three naps.
      void sleep(int h1, int m1, int h2, int m2, {int dayOfEnd = 0}) {
        final start = _at(d + dayOfEnd, h1, m1, jitter: 10);
        if (start == null) return;
        final end = _at(d, h2, m2, jitter: 10);
        sleeps.add(SleepEvent(id: _next('s'), start: start, end: end));
      }

      if (d < days - 1) sleep(20, 0, 0, 30, dayOfEnd: 1);
      sleep(0, 58, 3, 50);
      sleep(4, 18, 6, 45);
      sleep(8, 30, 9, 45);
      sleep(11, 50, 13, 5);
      sleep(14, 40, 15, 25);
      sleep(17, 20, 17, 55);

      // Pumping, three times a day.
      for (final (h, m, ml) in const [
        (7, 40, 130),
        (12, 10, 110),
        (21, 0, 100),
      ]) {
        final t = _at(d, h, m);
        if (t == null) continue;
        pumps.add(
          PumpingEvent(
            id: _next('p'),
            time: t,
            amountMl: ml + (_rand.nextInt(5) - 2) * 5.0,
            durationMinutes: 15 + _rand.nextInt(4),
            side: BreastSide.both,
          ),
        );
      }

      // The checklist: vitamin D in the morning, tummy time in short goes,
      // a walk most days.
      if (d != 9) _check(d, 'vitd', 8, 45);
      for (final (h, m) in const [(9, 50), (12, 30), (15, 0), (18, 10)]) {
        _check(d, 'tummy', h, m, minutes: 8 + _rand.nextInt(5));
      }
      if (d % 3 != 1) _check(d, 'walk', 15, 30);
    }

    // Growth since birth, a little above the WHO median for a girl.
    for (final (days, kg, cm, head) in const [
      (0, 3.35, 49.8, 34.1),
      (14, 3.72, 51.9, 35.3),
      (31, 4.45, 54.2, 36.8),
      (62, 5.55, 57.9, 38.6),
      (96, 6.35, 60.8, 39.9),
      (124, 6.85, 62.6, 40.7),
    ]) {
      growth.add(
        GrowthMeasurement(
          id: _next('g'),
          date: birth.add(Duration(days: days)),
          weightKg: kg,
          heightCm: cm,
          headCm: head,
        ),
      );
    }

    // A fever after the four-month shots, and the dose that went with it.
    meds.add(
      MedicationEvent(
        id: _next('m'),
        time: _daysAgo(13, hours: 19),
        name: 'Infant acetaminophen',
        dose: 2.5,
        unit: DoseUnit.ml,
        waitHours: 6,
      ),
    );

    appointments.addAll([
      Appointment(
        id: _next('a'),
        at: birth.add(const Duration(days: 61, hours: 10)),
        kind: AppointmentKind.vaccination,
        title: '2-month checkup and shots',
        provider: 'Dr. Patel',
        location: 'Riverside Pediatrics',
        completedAt: birth.add(const Duration(days: 61, hours: 11)),
      ),
      Appointment(
        id: _next('a'),
        at: _daysAgo(13, hours: 10),
        kind: AppointmentKind.vaccination,
        title: '4-month checkup and shots',
        provider: 'Dr. Patel',
        location: 'Riverside Pediatrics',
        completedAt: _daysAgo(13, hours: 11),
      ),
      Appointment(
        id: _next('a'),
        at: _midnight.add(const Duration(days: 4, hours: 9, minutes: 30)),
        kind: AppointmentKind.specialist,
        title: 'Lactation consult',
        provider: 'Maya Chen, IBCLC',
        location: 'Riverside Pediatrics',
      ),
      Appointment(
        id: _next('a'),
        at: _midnight.add(const Duration(days: 46, hours: 10)),
        kind: AppointmentKind.checkup,
        title: '6-month checkup',
        provider: 'Dr. Patel',
        location: 'Riverside Pediatrics',
      ),
    ]);

    // Today's and yesterday's pumping, waiting in the fridge.
    final recentPumps = pumps.reversed.take(4).toList();
    for (final p in recentPumps) {
      fridge.add(
        FridgeBottle(
          id: _next('b'),
          filledAt: p.time,
          amountMl: p.amountMl ?? 100,
          pumpId: p.id,
        ),
      );
    }
    fridge.add(
      FridgeBottle(
        id: _next('b'),
        filledAt: now.subtract(const Duration(hours: 5)),
        amountMl: 150,
        kind: MilkKind.formula,
      ),
    );
  }

  void _check(int daysAgo, String item, int h, int m, {int? minutes}) {
    final t = _at(daysAgo, h, m);
    if (t == null) return;
    checks.add(
      DailyCheck(id: _next('c'), itemId: item, time: t, minutes: minutes),
    );
  }
}

// --- Repositories over the lists above --------------------------------------
//
// The screens read through the app's repositories, which read Firestore. These
// answer the same questions from memory: most recent first, a day at a time, a
// range. Anything a screenshot does not ask for is left to [Fake], which
// throws if it is ever reached.

const _synced = (fromCache: false, pending: false);

class _Timeline<T extends BabyEvent> extends Fake {
  _Timeline(this.items, this.timeOf);

  final List<T> items;
  final DateTime Function(T) timeOf;

  List<T> get _earliestFirst =>
      [...items]..sort((a, b) => timeOf(a).compareTo(timeOf(b)));

  List<T> _between(DateTime start, DateTime end) => _earliestFirst
      .where((e) => !timeOf(e).isBefore(start) && timeOf(e).isBefore(end))
      .toList();

  Stream<List<T>> watchRecent({int limit = 50}) =>
      Stream.value(_earliestFirst.reversed.take(limit).toList());

  Stream<SyncStatus> watchSync({int limit = 50}) => Stream.value(_synced);

  Stream<List<T>> watchForDay(DateTime day) {
    final start = DateTime(day.year, day.month, day.day);
    return Stream.value(_between(start, start.add(const Duration(days: 1))));
  }

  Stream<List<T>> watchSince(DateTime start) =>
      Stream.value(_between(start, DateTime(9999)));

  Stream<List<T>> watchBetween(DateTime start, DateTime end) =>
      Stream.value(_between(start, end));

  Future<List<T>> fetchRange(DateTime start, DateTime end) async =>
      _between(start, end);
}

class DemoFeeds extends _Timeline<FeedingEvent> implements FeedingRepository {
  DemoFeeds(List<FeedingEvent> items) : super(items, (e) => e.startTime);
}

class DemoDiapers extends _Timeline<DiaperEvent> implements DiaperRepository {
  DemoDiapers(List<DiaperEvent> items) : super(items, (e) => e.time);
}

class DemoSleeps extends _Timeline<SleepEvent> implements SleepRepository {
  DemoSleeps(List<SleepEvent> items) : super(items, (e) => e.start);
}

class DemoPumps extends _Timeline<PumpingEvent> implements PumpingRepository {
  DemoPumps(List<PumpingEvent> items) : super(items, (e) => e.time);
}

class DemoMeds extends _Timeline<MedicationEvent>
    implements MedicationRepository {
  DemoMeds(List<MedicationEvent> items) : super(items, (e) => e.time);
}

class DemoChecks extends _Timeline<DailyCheck> implements ChecksRepository {
  DemoChecks(List<DailyCheck> items) : super(items, (e) => e.time);
}

class DemoStays extends _Timeline<CareStay> implements StaysRepository {
  DemoStays() : super(const [], (e) => e.droppedAt);
}

class DemoGrowth extends Fake implements GrowthRepository {
  DemoGrowth(this.items);

  final List<GrowthMeasurement> items;

  @override
  Stream<List<GrowthMeasurement>> watchAll() => Stream.value(items);

  @override
  Future<List<GrowthMeasurement>> fetchAll() async => items;
}

class DemoAppointments extends Fake implements AppointmentsRepository {
  DemoAppointments(this.items);

  final List<Appointment> items;

  @override
  Stream<List<Appointment>> watchAll({int limit = 200}) =>
      Stream.value([...items]..sort((a, b) => a.at.compareTo(b.at)));
}

class DemoFridge extends Fake implements FridgeRepository {
  DemoFridge(this.items);

  final List<FridgeBottle> items;

  @override
  Stream<List<FridgeBottle>> watchAll() => Stream.value(items);

  @override
  Stream<FridgeSync> watchSync() => Stream.value(_synced);

  @override
  Stream<List<FridgeLogEntry>> watchLog({int limit = 100}) =>
      Stream.value(const []);
}
