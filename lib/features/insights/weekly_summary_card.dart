import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format/unit_system.dart';
import '../../core/format/volume_format.dart';
import '../../data/models/milk_kind.dart';
import '../home/home_prefs.dart';
import '../sleep/sleep_format.dart';
import '../timeline/timeline_format.dart';
import 'insights_providers.dart';

/// "This week", against the week before (#49): the question at a check-up,
/// and whenever the routine changes, which a day at a time does not answer.
///
/// The last seven whole days, each figure with an arrow for which way it
/// moved. The arrows say which way, not whether that is good: more feeds a
/// day is right in a growth spurt and wrong otherwise, and the app does not
/// know which week this is.
class WeeklySummaryCard extends ConsumerWidget {
  const WeeklySummaryCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final summary = ref.watch(weeklySummaryProvider).value;
    if (summary == null || summary.thisWeek.isEmpty) {
      return const SizedBox.shrink();
    }
    final units = ref.watch(unitSystemProvider);
    final pumping = ref.watch(showPumpingActionProvider);
    final now = summary.thisWeek;
    final before = summary.lastWeek;
    final compare = !before.isEmpty;
    final theme = Theme.of(context);

    // Millilitres whatever the units, as on every other screen: the unit an
    // amount is typed in and the one printed on the bottle (see
    // `VolumeUnit.initial`). With US units the ounces go under the figure,
    // as on the Insights tiles. This card alone used to give only ounces,
    // so a week logged as "120 ml" came back as "17.3 fl oz" (#81).
    String volume(double ml) => '${formatMl(ml.roundToDouble())} ml';
    String? ounces(double ml) =>
        units.isMetric ? null : '${formatFlOz(ml)} fl oz';
    String perDay(double v) => v.toStringAsFixed(1);
    final last = DateTime(now.end.year, now.end.month, now.end.day - 1);

    final milkSplit = [
      for (final k in MilkKind.values)
        if ((now.mlPerDayByMilk[k] ?? 0) > 0)
          '${k.label} ${volume(now.mlPerDayByMilk[k]!)}',
    ];

    return Card(
      key: const ValueKey('weekly-summary'),
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('This week', style: theme.textTheme.titleMedium),
            Text(
              '${TimelineFormat.shortDate(now.start)} – '
              '${TimelineFormat.shortDate(last)}'
              '${compare ? ', against the 7 days before' : ''}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            _Row(
              label: 'Feeds a day',
              value: perDay(now.feedsPerDay),
              change: compare ? now.feedsPerDay - before.feedsPerDay : null,
              changeText: (d) => d.abs().toStringAsFixed(1),
            ),
            if (now.mlPerDay > 0)
              _Row(
                label: 'Milk a day',
                value: volume(now.mlPerDay),
                aside: ounces(now.mlPerDay),
                detail: milkSplit.length > 1 ? milkSplit.join(' · ') : null,
                change: compare ? now.mlPerDay - before.mlPerDay : null,
                changeText: (d) => volume(d.abs()),
                // Under 5 ml either way is the same week.
                steady: 5,
              ),
            _Row(
              label: 'Wet diapers a day',
              value: perDay(now.wetPerDay),
              change: compare ? now.wetPerDay - before.wetPerDay : null,
              changeText: (d) => d.abs().toStringAsFixed(1),
            ),
            _Row(
              label: 'Dirty diapers a day',
              value: perDay(now.dirtyPerDay),
              detail: switch (now.daysWithoutDirty) {
                0 => null,
                1 => '1 day with none',
                final n => '$n days with none',
              },
              change: compare ? now.dirtyPerDay - before.dirtyPerDay : null,
              changeText: (d) => d.abs().toStringAsFixed(1),
            ),
            // Sleep, once any is logged this week. The comparison only when
            // last week had some too: a first week of logging is not a rise
            // from nothing.
            if (!now.sleep.isEmpty)
              _Row(
                label: 'Sleep a day',
                value: SleepFormat.length(now.sleep.perDay),
                detail: switch ([
                  if (now.sleep.napsPerDay > 0)
                    '${perDay(now.sleep.napsPerDay)} naps a day',
                  // Said when it is not the whole week, since the average
                  // is of the days that have sleep on them.
                  if (now.sleep.days < 7)
                    'from the ${now.sleep.days} '
                        '${now.sleep.days == 1 ? 'day' : 'days'} logged',
                ].join(' · ')) {
                  '' => null,
                  final text => text,
                },
                change: compare && !before.sleep.isEmpty
                    ? (now.sleep.perDay - before.sleep.perDay).inMinutes
                          .toDouble()
                    : null,
                changeText: (d) =>
                    SleepFormat.length(Duration(minutes: d.abs().round())),
                // A quarter of an hour either way is the same week.
                steady: 15,
              ),
            if (now.sleep.longest case final longest?)
              _Row(
                label: 'Longest sleep',
                value: SleepFormat.length(longest),
                change: compare && before.sleep.longest != null
                    ? (longest - before.sleep.longest!).inMinutes.toDouble()
                    : null,
                changeText: (d) =>
                    SleepFormat.length(Duration(minutes: d.abs().round())),
                steady: 10,
              ),
            // The stand-in, only while there is nothing better to show.
            if (now.longestNightMinutes case final night?
                when now.sleep.longest == null)
              _Row(
                label: 'Longest night stretch',
                value: TimelineFormat.interval(night),
                detail: 'Between feeds, the nearest thing to the longest sleep',
                change: compare && before.longestNightMinutes != null
                    ? (night - before.longestNightMinutes!).toDouble()
                    : null,
                changeText: (d) => TimelineFormat.interval(d.abs().round()),
                // Ten minutes either way is noise.
                steady: 10,
              ),
            if (pumping && (now.pumpsPerDay > 0 || before.pumpsPerDay > 0))
              _Row(
                label: 'Pumped a day',
                value: volume(now.pumpedMlPerDay),
                aside: ounces(now.pumpedMlPerDay),
                detail: '${perDay(now.pumpsPerDay)} sessions a day',
                change: compare
                    ? now.pumpedMlPerDay - before.pumpedMlPerDay
                    : null,
                changeText: (d) => volume(d.abs()),
                steady: 5,
              ),
            if (now.daysAway > 0)
              _Row(
                label: 'Time away',
                value: now.daysAway == 1 ? '1 day' : '${now.daysAway} days',
                // Said, because the feed figures above lean on them.
                detail: now.autoFeeds == 0
                    ? null
                    : '${now.autoFeeds} feeds logged automatically — '
                          'estimates, counted in the figures above',
              ),
          ],
        ),
      ),
    );
  }
}

/// One figure: what it is, this week's value, and which way it moved.
class _Row extends StatelessWidget {
  const _Row({
    required this.label,
    required this.value,
    this.aside,
    this.detail,
    this.change,
    this.changeText,
    this.steady = 0.05,
  });

  final String label;
  final String value;

  /// The value again in other units, under it in small type: "17.3 fl oz".
  final String? aside;

  final String? detail;

  /// This week less last week, or null with nothing to compare against.
  final double? change;
  final String Function(double)? changeText;

  /// A change smaller than this reads as no change.
  final double steady;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final d = change;
    final Widget? trend = switch (d) {
      null => null,
      final d when d.abs() < steady => Text(
        'same',
        style: theme.textTheme.bodySmall?.copyWith(color: muted),
      ),
      final d => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            d > 0 ? Icons.arrow_upward : Icons.arrow_downward,
            size: 14,
            color: muted,
          ),
          const SizedBox(width: 2),
          Text(
            changeText!(d),
            style: theme.textTheme.bodySmall?.copyWith(color: muted),
          ),
        ],
      ),
    };
    final spoken = switch (d) {
      null => '',
      final d when d.abs() < steady => ', same as the week before',
      final d =>
        ', ${d > 0 ? 'up' : 'down'} ${changeText!(d)} on the week before',
    };

    return Semantics(
      label:
          '$label: $value${aside == null ? '' : ' ($aside)'}$spoken'
          '${detail == null ? '' : '. $detail'}',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: theme.textTheme.bodyMedium),
                  if (detail != null)
                    Text(
                      detail!,
                      style: theme.textTheme.bodySmall?.copyWith(color: muted),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  value,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (aside != null)
                  Text(
                    aside!,
                    style: theme.textTheme.bodySmall?.copyWith(color: muted),
                  ),
                ?trend,
              ],
            ),
          ],
        ),
      ),
    );
  }
}
