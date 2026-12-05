import 'package:flutter/material.dart';

import '../../data/models/sleep_event.dart';
import '../timeline/timeline_format.dart';

/// Display helpers for sleep.
abstract final class SleepFormat {
  static const label = 'Sleep';
  static const icon = Icons.bedtime_outlined;

  /// "Nap" or "Night sleep". See [SleepEvent.isNight] for which.
  static String kind(SleepEvent e, DateTime now) =>
      e.isNight(now) ? 'Night sleep' : 'Nap';

  /// What a list row calls it: "Asleep" while it runs, otherwise its kind.
  static String title(SleepEvent e, DateTime now) =>
      e.isActive ? 'Asleep' : kind(e, now);

  /// "1h 25m", "42m", "3h". Minutes are whole, rounded down, so a sleep in
  /// progress never shows a minute it has not reached.
  static String length(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60);
    if (h == 0) return '${m}m';
    return m == 0 ? '${h}h' : '${h}h ${m}m';
  }

  /// "1h 25m · until 2:35 PM · in the stroller", or for a sleep still going,
  /// "42m so far", under a title that already says "Asleep". [clock] words
  /// a time, following the device's 12/24h setting; [now] is when "so far"
  /// is.
  static String details(
    SleepEvent e,
    DateTime now, {
    required String Function(DateTime) clock,
  }) {
    final notes = e.notes?.trim() ?? '';
    final end = e.end;
    return [
      if (end == null)
        '${length(e.duration(now))} so far'
      else ...[
        length(e.duration(now)),
        // The day too, when the sleep ran past midnight: "until 6:10 AM"
        // under a 9pm start reads as a nine-hour sleep only once you notice.
        TimelineFormat.isSameDay(end, e.start)
            ? 'until ${clock(end)}'
            : 'until ${clock(end)} next day',
      ],
      if (notes.isNotEmpty) notes,
    ].join(' · ');
  }

  /// "Today: 3h 10m · 2 naps", from [sleeps], counting only the part of each
  /// that falls on [now]'s calendar day, up to [now]. Null before any.
  ///
  /// Clipped to the day rather than counted whole by start, so a night that
  /// began yesterday evening gives today only its morning, and today's total
  /// cannot run past the hours today has had.
  static ({Duration total, int naps})? today(
    List<SleepEvent> sleeps,
    DateTime now,
  ) {
    final midnight = DateTime(now.year, now.month, now.day);
    var total = Duration.zero;
    var naps = 0;
    var any = false;
    for (final s in sleeps) {
      final from = s.start.isBefore(midnight) ? midnight : s.start;
      final to = s.end ?? now;
      final until = to.isAfter(now) ? now : to;
      if (!until.isAfter(from)) continue;
      any = true;
      total += until.difference(from);
      if (!s.isNight(now) && !s.start.isBefore(midnight)) naps++;
    }
    return any ? (total: total, naps: naps) : null;
  }

  /// Whether a sleep still running has gone on long enough that someone
  /// probably forgot to say the baby woke.
  static bool looksForgotten(SleepEvent e, DateTime now) =>
      e.isActive && e.duration(now) >= forgottenAfter;

  /// No sleep, night or nap, runs this long without a waking worth noting.
  static const forgottenAfter = Duration(hours: 14);
}
