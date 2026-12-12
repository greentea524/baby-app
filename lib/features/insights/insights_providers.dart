import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/baby_event.dart';
import '../../data/models/diaper_event.dart';
import '../../data/models/feeding_event.dart';
import '../../data/models/pumping_event.dart';
import '../../data/models/sleep_event.dart';
import '../../data/repositories/repository_providers.dart';
import 'range_stats.dart';
import 'weekly_summary.dart';

/// Matches [TimelineRepository.watchRecent]'s default limit so providers know
/// when the live stream holds the entire collection.
const int _recentLimit = 50;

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

/// Cached 30-day baseline fetched once per baby (or explicit refresh) and
/// shared by both [rangeStatsProvider] and [weeklySummaryProvider] (#84).
typedef _InsightsHistory = ({
  DateTime anchorDay,
  List<FeedingEvent> feedings,
  List<DiaperEvent> diapers,
  List<PumpingEvent> pumps,
  List<SleepEvent> sleeps,
});

/// Merges a one-shot historical [baseline] window with live [recent] events
/// (from `watchRecent(limit: recentLimit)`), keeping entries inside
/// `[start, end)` sorted earliest-first without re-fetching Firestore on every
/// log (#84).
///
/// When [recent] is available with fewer than [recentLimit] entries, that live
/// stream already holds the whole collection, so edits and deletions apply
/// straight from [recent]. Once [recent] reaches [recentLimit], [recent] is
/// authoritative from its oldest timestamp onward while [baseline] supplies
/// earlier entries (deduplicated by `id`).
List<T> mergeRangeEvents<T extends BabyEvent>({
  required List<T> baseline,
  required List<T>? recent,
  required DateTime start,
  required DateTime end,
  required DateTime Function(T) timeOf,
  int recentLimit = _recentLimit,
}) {
  bool inWindow(DateTime t) => !t.isBefore(start) && t.isBefore(end);

  if (recent == null) {
    return [
      for (final e in baseline)
        if (inWindow(timeOf(e))) e,
    ]..sort((a, b) => timeOf(a).compareTo(timeOf(b)));
  }

  if (recent.length < recentLimit) {
    return [
      for (final e in recent)
        if (inWindow(timeOf(e))) e,
    ]..sort((a, b) => timeOf(a).compareTo(timeOf(b)));
  }

  var oldestRecent = timeOf(recent.first);
  final recentIds = <String>{};
  final merged = <T>[];
  for (final e in recent) {
    final t = timeOf(e);
    if (t.isBefore(oldestRecent)) oldestRecent = t;
    recentIds.add(e.id);
    if (inWindow(t)) merged.add(e);
  }
  for (final e in baseline) {
    final t = timeOf(e);
    if (!recentIds.contains(e.id) && t.isBefore(oldestRecent) && inWindow(t)) {
      merged.add(e);
    }
  }
  merged.sort((a, b) => timeOf(a).compareTo(timeOf(b)));
  return merged;
}

bool _needsBaselineFetch<T>(AsyncValue<List<T>> recent) =>
    !recent.hasValue || recent.value!.length >= _recentLimit;

/// One-shot 30-day historical baseline, shared across all [InsightsRange]
/// tabs and [weeklySummaryProvider] (#84).
///
/// Re-fetches only when repositories change, on an explicit [refreshInsights],
/// across a calendar midnight, or when a collection first reaches
/// [_recentLimit] entries. Normal logging updates the UI live in memory via
/// [mergeRangeEvents] with zero extra Firestore `.get()` reads.
final insightsHistoryProvider = FutureProvider<_InsightsHistory?>((ref) async {
  final feedingRepo = ref.watch(feedingRepositoryProvider);
  final diaperRepo = ref.watch(diaperRepositoryProvider);
  final pumpingRepo = ref.watch(pumpingRepositoryProvider);
  final sleepRepo = ref.watch(sleepRepositoryProvider);
  if (feedingRepo == null || diaperRepo == null) return null;

  final needFeeds = ref.watch(
    recentFeedingsProvider.select(_needsBaselineFetch),
  );
  final needDiapers = ref.watch(
    recentDiapersProvider.select(_needsBaselineFetch),
  );
  final needPumps = ref.watch(
    recentPumpingProvider.select(_needsBaselineFetch),
  );
  final needSleeps = ref.watch(
    recentSleepsProvider.select(_needsBaselineFetch),
  );

  final now = DateTime.now();
  final anchorDay = DateTime(now.year, now.month, now.day);
  final end = DateTime(anchorDay.year, anchorDay.month, anchorDay.day + 1);
  final monthStart = DateTime(
    anchorDay.year,
    anchorDay.month,
    anchorDay.day + 1 - InsightsRange.month.days,
  );

  final feedingsFuture = needFeeds
      ? feedingRepo.fetchRange(monthStart, end)
      : Future.value(const <FeedingEvent>[]);
  final diapersFuture = needDiapers
      ? diaperRepo.fetchRange(monthStart, end)
      : Future.value(const <DiaperEvent>[]);
  final pumpsFuture = pumpingRepo != null && needPumps
      ? pumpingRepo.fetchRange(monthStart, end)
      : Future.value(const <PumpingEvent>[]);
  final sleepsFuture = sleepRepo != null && needSleeps
      ? sleepRepo.fetchRange(_dayBefore(monthStart), end)
      : Future.value(const <SleepEvent>[]);

  final feedings = await feedingsFuture;
  final diapers = await diapersFuture;
  final pumps = await pumpsFuture;
  final sleeps = await sleepsFuture;

  return (
    anchorDay: anchorDay,
    feedings: feedings,
    diapers: diapers,
    pumps: pumps,
    sleeps: sleeps,
  );
});

/// Clears the cached historical baseline alongside [rangeStatsProvider] and
/// [weeklySummaryProvider] for manual Refresh / Pull-to-refresh / Try again.
void refreshInsights(WidgetRef ref, InsightsRange range) {
  ref.invalidate(insightsHistoryProvider);
  ref.invalidate(rangeStatsProvider(range));
  ref.invalidate(weeklySummaryProvider);
}

Future<
  ({
    DateTime now,
    List<FeedingEvent> feedings,
    List<DiaperEvent> diapers,
    List<PumpingEvent> pumps,
    List<SleepEvent> sleeps,
  })?
>
_loadMergedWindow(Ref ref, {required int days}) async {
  // Watch Home's already-open streams so newly logged/edited/deleted entries
  // appear immediately without triggering Firestore range re-reads.
  final recentFeeds = ref.watch(recentFeedingsProvider).value;
  final recentDiapers = ref.watch(recentDiapersProvider).value;
  final recentPumps = ref.watch(recentPumpingProvider).value;
  final recentSleeps = ref.watch(recentSleepsProvider).value;

  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final initial = await ref.watch(insightsHistoryProvider.future);
  if (initial == null) return null;
  final _InsightsHistory baseline;
  if (today.isAfter(initial.anchorDay)) {
    ref.invalidate(insightsHistoryProvider);
    final refreshed = await ref.watch(insightsHistoryProvider.future);
    if (refreshed == null) return null;
    baseline = refreshed;
  } else {
    baseline = initial;
  }

  // End is exclusive and covers all of today (calendar arithmetic for DST).
  final end = DateTime(today.year, today.month, today.day + 1);
  final start = DateTime(today.year, today.month, today.day + 1 - days);

  return (
    now: now,
    feedings: mergeRangeEvents(
      baseline: baseline.feedings,
      recent: recentFeeds,
      start: start,
      end: end,
      timeOf: (e) => e.startTime,
    ),
    diapers: mergeRangeEvents(
      baseline: baseline.diapers,
      recent: recentDiapers,
      start: start,
      end: end,
      timeOf: (e) => e.time,
    ),
    pumps: mergeRangeEvents(
      baseline: baseline.pumps,
      recent: recentPumps,
      start: start,
      end: end,
      timeOf: (e) => e.time,
    ),
    sleeps: mergeRangeEvents(
      baseline: baseline.sleeps,
      recent: recentSleeps,
      start: _dayBefore(start),
      end: end,
      timeOf: (e) => e.start,
    ),
  );
}

/// Aggregated trends for [range], ending with today.
///
/// Sourced from the cached 30-day [insightsHistoryProvider] merged in memory with
/// the already-open recent streams (#84). Null when no baby is selected.
final rangeStatsProvider = FutureProvider.family<InsightsData?, InsightsRange>((
  ref,
  range,
) async {
  final window = await _loadMergedWindow(ref, days: range.days);
  if (window == null) return null;

  final today = window.now;
  final end = DateTime(today.year, today.month, today.day + 1);
  final start = DateTime(today.year, today.month, today.day + 1 - range.days);

  return (
    stats: RangeStats.from(
      start: start,
      end: end,
      feedings: window.feedings,
      diapers: window.diapers,
      pumps: window.pumps,
      sleeps: window.sleeps,
      now: window.now,
    ),
    feedings: window.feedings,
    diapers: window.diapers,
    pumps: window.pumps,
    sleeps: window.sleeps,
  );
});

/// The last seven whole days against the seven before (#49).
///
/// Fetched up to the end of today rather than last midnight: the last night
/// of the week is measured by the first feed of this morning.
final weeklySummaryProvider = FutureProvider<WeeklySummary?>((ref) async {
  final stays = ref.watch(recentStaysProvider).value ?? const [];
  final window = await _loadMergedWindow(ref, days: 15);
  if (window == null) return null;

  return weeklySummary(
    today: window.now,
    feedings: window.feedings,
    diapers: window.diapers,
    pumps: window.pumps,
    stays: stays,
    sleeps: window.sleeps,
  );
});

/// Midnight the day before [day]: where a sleep query starts, so a night
/// that began the evening before the window is not missed.
DateTime _dayBefore(DateTime day) => DateTime(day.year, day.month, day.day - 1);
