import '../../data/models/sleep_event.dart';

/// What one calendar day held of sleep: the figure behind Home's "Today",
/// the timeline's chip, each bar on Insights and each row of the report.
///
/// Time is clipped to the day. A night from 8pm to 6am gives four hours to
/// the evening it began on and six to the morning it ended on, so no day
/// ever holds more than the 24 hours it has, and a week's days add up to the
/// week. A sleep still running counts up to now and no further.
///
/// Naps belong to the day they began: a nap is one event, and splitting the
/// count of one across midnight would be counting halves. The longest sleep
/// belongs to the day it ended, because "how long did they sleep?" is asked
/// the morning after — last night's ten hours are this morning's answer,
/// not yesterday's. A sleep still running ends, for now, today.
class SleepDay {
  const SleepDay({
    required this.total,
    required this.night,
    required this.naps,
    required this.napCount,
    this.longest,
  });

  static const empty = SleepDay(
    total: Duration.zero,
    night: Duration.zero,
    naps: Duration.zero,
    napCount: 0,
  );

  /// All the sleep inside the day.
  final Duration total;

  /// The part of [total] from night sleeps, and the part from naps. See
  /// [SleepEvent.isNight].
  final Duration night;
  final Duration naps;

  /// Naps that began on the day.
  final int napCount;

  /// The longest single sleep that ended on the day, measured whole — not
  /// clipped, since a ten-hour night is ten hours however midnight cut it.
  /// Null when none ended on it.
  final Duration? longest;

  /// Whether any sleep touched the day at all.
  bool get isEmpty => total == Duration.zero && longest == null;

  /// The day [day] falls on, from [sleeps], as of [now].
  ///
  /// [sleeps] may hold anything: those that do not touch the day are
  /// ignored, so one list fetched a day early can serve every day of a
  /// range.
  factory SleepDay.of(
    List<SleepEvent> sleeps,
    DateTime day, {
    required DateTime now,
  }) {
    final start = DateTime(day.year, day.month, day.day);
    final end = DateTime(day.year, day.month, day.day + 1);
    var night = Duration.zero;
    var naps = Duration.zero;
    var napCount = 0;
    Duration? longest;
    for (final s in sleeps) {
      final isNight = s.isNight(now);
      final began = !s.start.isBefore(start) && s.start.isBefore(end);
      if (began && !isNight) napCount++;
      final ended = s.end ?? now;
      if (!ended.isBefore(start) && ended.isBefore(end)) {
        final whole = s.duration(now);
        if (longest == null || whole > longest) longest = whole;
      }
      final inside = _overlap(s, start, end, now);
      if (inside == Duration.zero) continue;
      if (isNight) {
        night += inside;
      } else {
        naps += inside;
      }
    }
    return SleepDay(
      total: night + naps,
      night: night,
      naps: naps,
      napCount: napCount,
      longest: longest,
    );
  }

  /// How much of [s] falls in `[from, to)`, counting a running sleep up to
  /// [now].
  static Duration _overlap(
    SleepEvent s,
    DateTime from,
    DateTime to,
    DateTime now,
  ) {
    final sleepEnd = s.end ?? now;
    final a = s.start.isAfter(from) ? s.start : from;
    var b = sleepEnd.isBefore(to) ? sleepEnd : to;
    if (b.isAfter(now)) b = now;
    return b.isAfter(a) ? b.difference(a) : Duration.zero;
  }
}

/// Figures for several days at once: the average day, and the longest sleep
/// of them all.
///
/// Averaged over the days that have any sleep on them, not over every day
/// in the window. Sleep is newer to the app than feeds, and a household that
/// started logging it on Thursday should not see a week of half-nights.
/// Today, while it is still under way, is left out of the averages unless it
/// is the only day there is: a day that has had nine hours is not a short
/// day yet.
class SleepSpan {
  const SleepSpan({
    required this.days,
    required this.perDay,
    required this.napsPerDay,
    this.longest,
  });

  /// How many days the averages are over.
  final int days;

  /// The average day's sleep, and its naps.
  final Duration perDay;
  final double napsPerDay;

  /// The longest single sleep that ended in the window.
  final Duration? longest;

  bool get isEmpty => days == 0;

  /// From [byDay], one [SleepDay] per calendar day, keyed by its midnight.
  factory SleepSpan.of(Map<DateTime, SleepDay> byDay, {required DateTime now}) {
    final today = DateTime(now.year, now.month, now.day);
    final logged = {
      for (final e in byDay.entries)
        if (e.value.total > Duration.zero) e.key: e.value,
    };
    final whole = {
      for (final e in logged.entries)
        if (e.key.isBefore(today)) e.key: e.value,
    };
    final counted = whole.isEmpty ? logged : whole;

    Duration? longest;
    for (final d in byDay.values) {
      if (d.longest case final l? when longest == null || l > longest) {
        longest = l;
      }
    }
    if (counted.isEmpty) {
      return SleepSpan(
        days: 0,
        perDay: Duration.zero,
        napsPerDay: 0,
        longest: longest,
      );
    }
    final total = counted.values.fold(Duration.zero, (a, d) => a + d.total);
    final naps = counted.values.fold(0, (a, d) => a + d.napCount);
    return SleepSpan(
      days: counted.length,
      perDay: total ~/ counted.length,
      napsPerDay: naps / counted.length,
      longest: longest,
    );
  }
}
