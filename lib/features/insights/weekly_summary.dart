import '../../data/models/care_stay.dart';
import '../../data/models/diaper_event.dart';
import '../../data/models/feeding_event.dart';
import '../../data/models/milk_kind.dart';
import '../../data/models/pumping_event.dart';
import '../../data/models/sleep_event.dart';
import '../away/auto_feed.dart' show isAutoFeed;
import '../sleep/sleep_stats.dart';
import 'feed_pattern_data.dart';

/// One week's figures for the weekly summary (#49), all per day where it
/// says so, over the seven whole days from [start].
///
/// Whole days only: a week that ended with half of today would read as a
/// week of smaller numbers every morning.
class WeekFigures {
  const WeekFigures({
    required this.start,
    required this.feedsPerDay,
    required this.mlPerDay,
    required this.mlPerDayByMilk,
    required this.wetPerDay,
    required this.dirtyPerDay,
    required this.daysWithoutDirty,
    required this.longestNightMinutes,
    required this.pumpsPerDay,
    required this.pumpedMlPerDay,
    required this.daysAway,
    required this.autoFeeds,
    this.sleep = const SleepSpan(days: 0, perDay: Duration.zero, napsPerDay: 0),
  });

  /// Midnight on the first of the seven days.
  final DateTime start;

  /// Midnight after the last of them.
  DateTime get end => DateTime(start.year, start.month, start.day + days);

  static const days = 7;

  /// Milk feeds: what drives the feed clock, so top-ups and solids are
  /// left out, as they are from the reminders.
  final double feedsPerDay;

  /// Everything bottled, top-ups included: it all went in.
  final double mlPerDay;

  /// [mlPerDay] split by milk, where the bottle says which. A bottle that
  /// does not is in the total and not here.
  final Map<MilkKind, double> mlPerDayByMilk;

  /// Changes with a wee in, and with a poo in. A "both" counts in each.
  final double wetPerDay;
  final double dirtyPerDay;

  /// Days of the seven with no dirty diaper at all.
  final int daysWithoutDirty;

  /// The longest stretch between milk feeds on any night of the week, as a
  /// stand-in for the longest sleep where none is logged. Null with nothing
  /// to measure.
  final int? longestNightMinutes;

  final double pumpsPerDay;
  final double pumpedMlPerDay;

  /// Days on which the baby was dropped off somewhere, for any part of it.
  final int daysAway;

  /// Feeds the app logged by itself while the baby was away: estimates,
  /// counted in the figures above all the same.
  final int autoFeeds;

  /// The week's sleep: the average day of those with any logged, and the
  /// longest single sleep. Empty for a week with none.
  final SleepSpan sleep;

  bool get isEmpty =>
      feedsPerDay == 0 && wetPerDay == 0 && dirtyPerDay == 0 && sleep.isEmpty;
}

/// The last seven whole days, and the seven before them.
typedef WeeklySummary = ({WeekFigures thisWeek, WeekFigures lastWeek});

/// The seven whole days before [today]'s midnight, and the seven before
/// those, from events covering both weeks.
WeeklySummary weeklySummary({
  required DateTime today,
  required List<FeedingEvent> feedings,
  required List<DiaperEvent> diapers,
  required List<PumpingEvent> pumps,
  required List<CareStay> stays,
  List<SleepEvent> sleeps = const [],
}) {
  final midnight = DateTime(today.year, today.month, today.day);
  final thisStart = DateTime(
    midnight.year,
    midnight.month,
    midnight.day - WeekFigures.days,
  );
  final lastStart = DateTime(
    thisStart.year,
    thisStart.month,
    thisStart.day - WeekFigures.days,
  );
  WeekFigures week(DateTime start) => weekFigures(
    start: start,
    feedings: feedings,
    diapers: diapers,
    pumps: pumps,
    stays: stays,
    sleeps: sleeps,
    now: today,
  );
  return (thisWeek: week(thisStart), lastWeek: week(lastStart));
}

/// [WeekFigures] for the seven days from [start]. Events outside them are
/// ignored, so the same lists can serve both weeks.
WeekFigures weekFigures({
  required DateTime start,
  required List<FeedingEvent> feedings,
  required List<DiaperEvent> diapers,
  required List<PumpingEvent> pumps,
  required List<CareStay> stays,
  List<SleepEvent> sleeps = const [],
  DateTime? now,
}) {
  const n = WeekFigures.days;
  final days = [
    for (var i = 0; i < n; i++)
      DateTime(start.year, start.month, start.day + i),
  ];
  final end = DateTime(start.year, start.month, start.day + n);
  bool inWeek(DateTime t) => !t.isBefore(start) && t.isBefore(end);

  final feeds = [
    for (final f in feedings)
      if (inWeek(f.startTime)) f,
  ];
  var milkFeeds = 0;
  var ml = 0.0;
  final byMilk = <MilkKind, double>{};
  var auto = 0;
  for (final f in feeds) {
    if (f.drivesFeedClock) milkFeeds++;
    if (isAutoFeed(f)) auto++;
    if (f.type == FeedingType.bottle && f.amountMl != null) {
      ml += f.amountMl!;
      if (f.milk case final m?) byMilk[m] = (byMilk[m] ?? 0) + f.amountMl!;
    }
  }

  var wet = 0;
  var dirty = 0;
  final dirtyDays = <DateTime>{};
  for (final d in diapers) {
    if (!inWeek(d.time)) continue;
    if (d.type != DiaperType.dirty) wet++;
    if (d.type != DiaperType.wet) {
      dirty++;
      dirtyDays.add(DateTime(d.time.year, d.time.month, d.time.day));
    }
  }

  var pumpCount = 0;
  var pumped = 0.0;
  for (final p in pumps) {
    if (!inWeek(p.time)) continue;
    pumpCount++;
    pumped += p.amountMl ?? 0;
  }

  // A night belongs to the day it starts on, and the last one of the week
  // ends on the next week's first morning — so the feeds a day past the
  // week are needed to measure it.
  final nights = nightStretchMinutes(days: days, feedings: feedings);
  final longest = nights.isEmpty ? 0 : nights.reduce((a, b) => a > b ? a : b);

  var away = 0;
  for (final d in days) {
    final next = DateTime(d.year, d.month, d.day + 1);
    final wasAway = stays.any(
      (s) =>
          s.droppedAt.isBefore(next) &&
          (s.pickedUpAt == null || s.pickedUpAt!.isAfter(d)),
    );
    if (wasAway) away++;
  }

  return WeekFigures(
    start: start,
    feedsPerDay: milkFeeds / n,
    mlPerDay: ml / n,
    mlPerDayByMilk: {for (final e in byMilk.entries) e.key: e.value / n},
    wetPerDay: wet / n,
    dirtyPerDay: dirty / n,
    daysWithoutDirty: n - dirtyDays.length,
    longestNightMinutes: longest == 0 ? null : longest,
    pumpsPerDay: pumpCount / n,
    pumpedMlPerDay: pumped / n,
    daysAway: away,
    autoFeeds: auto,
    // Whole days, each clipped: a night that began the evening before the
    // week gives the week its morning, and the last night gives it only its
    // evening. The longest sleep is whichever began inside the week.
    sleep: SleepSpan.of({
      for (final d in days) d: SleepDay.of(sleeps, d, now: now ?? end),
    }, now: now ?? end),
  );
}
