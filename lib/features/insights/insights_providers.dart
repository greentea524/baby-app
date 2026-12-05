import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/diaper_event.dart';
import '../../data/models/feeding_event.dart';
import '../../data/models/pumping_event.dart';
import '../../data/models/sleep_event.dart';
import '../../data/repositories/repository_providers.dart';
import 'range_stats.dart';
import 'weekly_summary.dart';

/// How far back the insights trends look (KAN-166).
enum InsightsRange {
  /// Today. Not a short week: the trend charts plot one bar per day, so at
  /// this range they collapse to a single bar and say nothing. The screen
  /// shows a different set of charts instead.
  day('Day', 1),
  week('Week', 7),
  month('Month', 30);

  const InsightsRange(this.label, this.days);

  final String label;
  final int days;

  bool get isSingleDay => this == InsightsRange.day;
}

/// What the insights screen needs for a range: the daily aggregates, plus the
/// feeds they were derived from.
///
/// The raw events are carried alongside rather than discarded because the
/// feed-times chart needs the exact timestamps that aggregation throws away —
/// and re-fetching them would be a second identical query (KAN-185). The day
/// view needs all three for the same reason: it plots when things happened,
/// which is the first thing aggregation loses.
typedef InsightsData = ({
  RangeStats stats,
  List<FeedingEvent> feedings,
  List<DiaperEvent> diapers,
  List<PumpingEvent> pumps,

  /// From a day before the range, so its first morning has the night that
  /// ran into it.
  List<SleepEvent> sleeps,
});

/// Aggregated trends for [range], ending with today. One-shot fetches rather
/// than live streams: a month of events is a lot to keep subscribed, and the
/// screen is a review view, not a logging surface.
///
/// Null when no baby is selected, so the UI can show the empty prompt.
final rangeStatsProvider = FutureProvider.family<InsightsData?, InsightsRange>((
  ref,
  range,
) async {
  // Refetch whenever something is logged.
  //
  // The range fetch below is one-shot, and every tab lives in an IndexedStack
  // (see app_router.dart), so this screen is never rebuilt from scratch on
  // navigation — without a signal the charts stayed on whatever was true when
  // the app started, and only a browser reload fixed them.
  //
  // These recent-activity streams are already subscribed by Home, so watching
  // them costs no extra reads. They are used purely as a "something changed"
  // trigger; the aggregates still come from the range query.
  //
  // They carry only the most recent entries, so editing an event older than
  // that window will not trigger a refetch — pull-to-refresh and the app bar
  // button cover that.
  ref.watch(recentFeedingsProvider);
  ref.watch(recentDiapersProvider);
  ref.watch(recentPumpingProvider);
  ref.watch(recentSleepsProvider);

  final feedingRepo = ref.watch(feedingRepositoryProvider);
  final diaperRepo = ref.watch(diaperRepositoryProvider);
  final pumpingRepo = ref.watch(pumpingRepositoryProvider);
  final sleepRepo = ref.watch(sleepRepositoryProvider);
  if (feedingRepo == null || diaperRepo == null) return null;

  final now = DateTime.now();
  // End is exclusive and covers all of today.
  final end = DateTime(
    now.year,
    now.month,
    now.day,
  ).add(const Duration(days: 1));
  final start = end.subtract(Duration(days: range.days));

  final feedings = await feedingRepo.fetchRange(start, end);
  final diapers = await diaperRepo.fetchRange(start, end);
  final pumps = pumpingRepo == null
      ? const <PumpingEvent>[]
      : await pumpingRepo.fetchRange(start, end);
  final sleeps = sleepRepo == null
      ? const <SleepEvent>[]
      : await sleepRepo.fetchRange(_dayBefore(start), end);

  return (
    stats: RangeStats.from(
      start: start,
      end: end,
      feedings: feedings,
      diapers: diapers,
      pumps: pumps,
      sleeps: sleeps,
      now: now,
    ),
    feedings: feedings,
    diapers: diapers,
    pumps: pumps,
    sleeps: sleeps,
  );
});

/// The last seven whole days against the seven before (#49).
///
/// Fetched up to the end of today rather than last midnight: the last night
/// of the week is measured by the first feed of this morning.
final weeklySummaryProvider = FutureProvider<WeeklySummary?>((ref) async {
  // Refetch when something is logged, as the range charts do.
  ref.watch(recentFeedingsProvider);
  ref.watch(recentDiapersProvider);
  ref.watch(recentPumpingProvider);
  ref.watch(recentSleepsProvider);
  final stays = ref.watch(recentStaysProvider).value ?? const [];

  final feedingRepo = ref.watch(feedingRepositoryProvider);
  final diaperRepo = ref.watch(diaperRepositoryProvider);
  final pumpingRepo = ref.watch(pumpingRepositoryProvider);
  final sleepRepo = ref.watch(sleepRepositoryProvider);
  if (feedingRepo == null || diaperRepo == null) return null;

  final now = DateTime.now();
  final end = DateTime(now.year, now.month, now.day + 1);
  final start = DateTime(now.year, now.month, now.day - 14);
  final feedings = await feedingRepo.fetchRange(start, end);
  final diapers = await diaperRepo.fetchRange(start, end);
  final pumps = pumpingRepo == null
      ? const <PumpingEvent>[]
      : await pumpingRepo.fetchRange(start, end);
  final sleeps = sleepRepo == null
      ? const <SleepEvent>[]
      : await sleepRepo.fetchRange(_dayBefore(start), end);
  return weeklySummary(
    today: now,
    feedings: feedings,
    diapers: diapers,
    pumps: pumps,
    stays: stays,
    sleeps: sleeps,
  );
});

/// Midnight the day before [day]: where a sleep query starts, so a night
/// that began the evening before the window is not missed.
DateTime _dayBefore(DateTime day) => DateTime(day.year, day.month, day.day - 1);
