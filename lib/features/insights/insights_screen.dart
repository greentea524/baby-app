import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/format/unit_system.dart';
import '../../core/router/app_router.dart';
import '../../core/format/volume_format.dart';
import '../../data/models/feeding_event.dart';
import '../../data/models/sleep_event.dart';
import '../../data/repositories/repository_providers.dart';
import '../checklist/checklist_insights.dart';
import '../home/home_prefs.dart';
import '../sleep/sleep_format.dart';
import '../timeline/timeline_format.dart';
import 'chart_palette.dart';
import 'day_timeline_strip.dart';
import 'day_view_data.dart';
import 'diaper_mix_bar.dart';
import 'feed_pattern_data.dart';
import 'insights_providers.dart';
import 'milk_charts.dart';
import 'milk_mix.dart';
import 'range_stats.dart';
import 'sleep_pattern_chart.dart';
import 'weekly_summary_card.dart';
import 'report_tables.dart';
import 'trend_chart.dart';

/// Trends over a week or a month (KAN-166): how feeding, diapers, and
/// pumping move day to day, rather than the single-day view the timeline
/// already gives.
class InsightsScreen extends ConsumerStatefulWidget {
  const InsightsScreen({super.key});

  @override
  ConsumerState<InsightsScreen> createState() => _InsightsScreenState();
}

class _InsightsScreenState extends ConsumerState<InsightsScreen> {
  InsightsRange _range = InsightsRange.week;

  /// Charts or the report tables. Two ways of reading the same window, so
  /// this sits beside the range picker rather than replacing it (#30).
  bool _asTable = false;

  @override
  Widget build(BuildContext context) {
    final baby = ref.watch(currentBabyProvider);
    final statsAsync = ref.watch(rangeStatsProvider(_range));

    return Scaffold(
      appBar: AppBar(
        title: const Text('Insights'),
        actions: [
          // Pull-to-refresh below needs a touch drag, which a mouse cannot
          // do — and this app is web-first.
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh',
            onPressed: baby == null
                ? null
                : () => ref.invalidate(rangeStatsProvider(_range)),
          ),
        ],
      ),
      body: baby == null
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text('Add a baby on the Home tab to see trends.'),
              ),
            )
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 4, 16),
                  child: Row(
                    children: [
                      Flexible(
                        child: SegmentedButton<InsightsRange>(
                          segments: [
                            for (final r in InsightsRange.values)
                              ButtonSegment(value: r, label: Text(r.label)),
                          ],
                          selected: {_range},
                          onSelectionChanged: (s) =>
                              setState(() => _range = s.first),
                        ),
                      ),
                      // Icons rather than a second segmented row: three
                      // ranges leave room beside them, and this is the same
                      // trade _RecentHeader makes on Home.
                      //
                      // Hidden for a single day, where the table would be one
                      // row and the screen shows a different set of charts
                      // anyway.
                      if (!_range.isSingleDay) ...[
                        IconButton(
                          icon: const Icon(Icons.insights),
                          tooltip: 'Charts',
                          isSelected: !_asTable,
                          onPressed: () => setState(() => _asTable = false),
                        ),
                        IconButton(
                          icon: const Icon(Icons.table_rows_outlined),
                          tooltip: 'Table',
                          isSelected: _asTable,
                          onPressed: () => setState(() => _asTable = true),
                        ),
                      ],
                    ],
                  ),
                ),
                Expanded(
                  child: statsAsync.when(
                    loading: () =>
                        const Center(child: CircularProgressIndicator()),
                    error: (e, _) => Center(child: Text('Could not load: $e')),
                    data: (data) => data == null
                        ? const SizedBox.shrink()
                        : RefreshIndicator(
                            onRefresh: () async =>
                                ref.invalidate(rangeStatsProvider(_range)),
                            // A day is a different question from a trend, so
                            // it gets different charts rather than the same
                            // ones with one bar in them.
                            child: _range.isSingleDay
                                ? _Today(data: data)
                                : _asTable
                                // The same stats the charts are drawn from,
                                // so switching costs no fetch and no
                                // recompute.
                                ? ListView(
                                    children: [
                                      ReportTables(
                                        stats: data.stats,
                                        units: ref.watch(unitSystemProvider),
                                        // As a chart's bar does (#32).
                                        onOpenDay: (day) {
                                          ref
                                              .read(
                                                selectedDayProvider.notifier,
                                              )
                                              .setDay(day);
                                          context.push(AppRoutes.timeline);
                                        },
                                      ),
                                    ],
                                  )
                                : _Trends(
                                    stats: data.stats,
                                    feedings: data.feedings,
                                    sleeps: data.sleeps,
                                    range: _range,
                                  ),
                          ),
                  ),
                ),
              ],
            ),
    );
  }
}

class _Trends extends ConsumerWidget {
  const _Trends({
    required this.stats,
    required this.feedings,
    required this.range,
    this.sleeps = const [],
  });

  final RangeStats stats;
  final List<FeedingEvent> feedings;
  final List<SleepEvent> sleeps;
  final InsightsRange range;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final units = ref.watch(unitSystemProvider);
    if (stats.isEmpty) {
      return ListView(
        children: [
          Padding(
            padding: const EdgeInsets.all(32),
            child: Center(
              child: Text(
                'Nothing logged in the last ${range.days} days.',
                style: Theme.of(context).textTheme.bodyMedium,
                textAlign: TextAlign.center,
              ),
            ),
          ),
          _ChecklistSection(days: range.days),
        ],
      );
    }

    final labels = [for (final d in stats.days) '${d.day.month}/${d.day.day}'];
    final nights = nightStretchMinutes(
      days: [for (final d in stats.days) d.day],
      feedings: feedings,
    );
    final byHour = feedsByHour(feedings);

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        // The week against the one before, ahead of the week's own charts
        // (#49).
        if (range == InsightsRange.week) const WeeklySummaryCard(),
        _SummaryGrid(
          stats: stats,
          bestNightMinutes: stats.hasSleep || nights.isEmpty
              ? null
              : nights.reduce((a, b) => a > b ? a : b),
        ),
        const SizedBox(height: 8),
        if (stats.hasSleep)
          _ChartSection(
            title: 'Sleep per day',
            subtitle:
                'Each day midnight to midnight, so a night counts on '
                'both days it touches',
            values: [
              for (final d in stats.days)
                d.stats.sleep.total.inMinutes.toDouble(),
            ],
            labels: labels,
            valueFormat: (v) =>
                SleepFormat.length(Duration(minutes: v.round())),
            axisFormat: (v) => '${(v / 60).toStringAsFixed(0)}h',
            days: [for (final d in stats.days) d.day],
            segments: [
              TrendSegment(
                label: 'Night',
                colour: DayColours.of(context).sleepNight,
                values: [
                  for (final d in stats.days)
                    d.stats.sleep.night.inMinutes.toDouble(),
                ],
              ),
              TrendSegment(
                label: 'Naps',
                colour: DayColours.of(context).sleep,
                values: [
                  for (final d in stats.days)
                    d.stats.sleep.naps.inMinutes.toDouble(),
                ],
              ),
            ],
          ),
        if (stats.hasSleep)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'When they slept',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                Text(
                  'One row a day, midnight to midnight. Tap a day to open it',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
                SleepPatternChart(
                  key: const ValueKey('sleep-pattern'),
                  days: [for (final d in stats.days) d.day],
                  sleeps: sleeps,
                  now: DateTime.now(),
                  onOpenDay: (day) {
                    ref.read(selectedDayProvider.notifier).setDay(day);
                    context.push(AppRoutes.timeline);
                  },
                ),
              ],
            ),
          ),
        if (stats.totalFeeds > 0) ...[
          // The gap between night feeds was the nearest thing to sleep the
          // app had. Once sleep itself is logged the chart above answers the
          // question directly, and two charts of almost the same thing is
          // one too many.
          if (!stats.hasSleep)
            _ChartSection(
              title: 'Longest night stretch',
              subtitle:
                  'Between milk feeds, '
                  '${hourLabel(nightStartHour)}–${hourLabel(nightEndHour)}',
              values: [for (final m in nights) m.toDouble()],
              labels: labels,
              valueFormat: (v) => TimelineFormat.interval(v.round()),
              // "13h 12m" does not fit the axis gutter; the caption still
              // spells the tapped night out in full.
              axisFormat: (v) => '${(v / 60).toStringAsFixed(1)}h',
              days: [for (final d in stats.days) d.day],
            ),
          _ChartSection(
            title: 'Feeds by hour of day',
            subtitle: 'All ${range.days} days stacked together',
            values: [for (final c in byHour) c.toDouble()],
            labels: [for (var h = 0; h < 24; h++) hourLabel(h)],
          ),
        ],
        _ChartSection(
          title: 'Feeds per day',
          values: [for (final d in stats.days) d.stats.feedCount.toDouble()],
          labels: labels,
          days: [for (final d in stats.days) d.day],
        ),
        _ChartSection(
          title: 'Diapers per day',
          values: [for (final d in stats.days) d.stats.diaperCount.toDouble()],
          labels: labels,
          days: [for (final d in stats.days) d.day],
        ),
        if (stats.totalBottleMl > 0) ...[
          _ChartSection(
            title: units.isMetric
                ? 'Bottle per day (ml)'
                : 'Bottle per day (ml · fl oz)',
            values: [for (final d in stats.days) d.stats.bottleMl],
            labels: labels,
            secondaryFormat: units.isMetric ? null : formatFlOz,
            days: [for (final d in stats.days) d.day],
            // Split by milk, so a move from breast milk to formula, or on to
            // whole milk, shows as the colours changing up the bars.
            segments: [
              for (final k in milkOrder)
                TrendSegment(
                  label: milkLabel(k),
                  colour: DayColours.of(
                    context,
                  ).milk(k, Theme.of(context).colorScheme),
                  values: [
                    for (final d in stats.days) d.stats.bottleMlByMilk[k] ?? 0,
                  ],
                ),
            ],
          ),
          _MilkSections(
            mix: MilkMix.of(stats.totalBottleMlByMilk),
            pumpedMl: stats.totalPumpedMl,
            scope: 'over these ${range.days} days',
          ),
        ],
        if (stats.totalBreastMinutes > 0)
          _ChartSection(
            title: 'Breastfeeding per day (min)',
            values: [
              for (final d in stats.days) d.stats.breastMinutes.toDouble(),
            ],
            labels: labels,
            days: [for (final d in stats.days) d.day],
          ),
        if (stats.totalPumpedMl > 0)
          _ChartSection(
            title: units.isMetric
                ? 'Pumped per day (ml)'
                : 'Pumped per day (ml · fl oz)',
            values: [for (final d in stats.days) d.stats.pumpedMl],
            labels: labels,
            secondaryFormat: units.isMetric ? null : formatFlOz,
            days: [for (final d in stats.days) d.day],
          ),
        _ChecklistSection(days: range.days),
      ],
    );
  }
}

/// One day: when things happened, and what was in the diapers.
///
/// The trend charts are deliberately absent. They plot a bar per day, so at a
/// range of one they are a single bar — a number drawn slowly. What a day
/// actually wants answering is *when*, which is what the strip is for.
class _Today extends ConsumerWidget {
  const _Today({required this.data});

  final InsightsData data;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final today = DateTime.now();

    // The range fetch covers only the day being viewed, so the last dirty
    // diaper before today is not in it. The recent stream is already
    // subscribed by Home and reaches back far enough, so this costs nothing.
    final recent = ref.watch(recentDiapersProvider).value ?? const [];

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        _SummaryGrid(stats: data.stats),
        const SizedBox(height: 8),
        _DaySection(
          title: 'Through the day',
          subtitle: 'Every entry, midnight to midnight',
          child: DayTimelineStrip(
            now: today,
            marks: dayMarks(
              day: today,
              feedings: data.feedings,
              diapers: data.diapers,
              pumps: data.pumps,
            ),
            sleeps: daySleepBands(day: today, sleeps: data.sleeps, now: today),
          ),
        ),
        _DaySection(
          title: 'Diapers',
          child: DiaperMixBar(
            mix: diaperMix(data.diapers),
            lastWithPoop: lastWithPoop(recent),
            now: today,
          ),
        ),
        _MilkSections(
          mix: MilkMix.of(data.stats.totalBottleMlByMilk),
          pumpedMl: data.stats.totalPumpedMl,
          scope: 'today',
          // A day is a noisy window for this: milk pumped in the evening is
          // often drunk the next morning. Saying so, and where the steadier
          // figure is, beats letting a 60% morning look like a problem.
          pumpNote:
              'Milk pumped today is often fed tomorrow — the Week view '
              'evens this out.',
        ),
        const _ChecklistSection(days: 1),
        if (data.stats.totalFeeds == 0 &&
            data.diapers.isEmpty &&
            !data.stats.hasSleep)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 24, 16, 0),
            child: Text(
              'Nothing logged today yet.',
              style: theme.textTheme.bodyMedium,
              textAlign: TextAlign.center,
            ),
          ),
      ],
    );
  }
}

/// The two milk charts: bottles by milk, and pumped against breast milk fed.
///
/// Shared by the day and the range views, which ask the same two questions
/// of different windows. Each hides when it has nothing to say — the milk
/// split with no bottles, the pump comparison with pumping switched off or
/// neither side logged.
class _MilkSections extends ConsumerWidget {
  const _MilkSections({
    required this.mix,
    required this.pumpedMl,
    required this.scope,
    this.pumpNote,
  });

  final MilkMix mix;
  final double pumpedMl;

  /// "today" or "over these 7 days", for the subtitles.
  final String scope;

  /// A line under the pump comparison's title, when the window needs one.
  final String? pumpNote;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final units = ref.watch(unitSystemProvider);
    final pumping = ref.watch(showPumpingActionProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (mix.totalMl > 0)
          _DaySection(
            title: 'Bottles by milk',
            // Bottles only: a breastfeed has minutes and no volume, so it
            // cannot be a share of millilitres.
            subtitle: 'Bottle feeds $scope, by volume',
            child: MilkMixBar(mix: mix, units: units),
          ),
        if (pumping && (pumpedMl > 0 || mix.breastMilkMl > 0))
          _DaySection(
            title: 'Pumped vs fed',
            subtitle: pumpNote ?? 'Breast milk $scope',
            child: PumpedVsFed(pumpedMl: pumpedMl, mix: mix, units: units),
          ),
      ],
    );
  }
}

/// The daily checklist over the range: each item's days done and streaks.
/// Nothing for a household with no checklist.
class _ChecklistSection extends ConsumerWidget {
  const _ChecklistSection({required this.days});

  final int days;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(currentBabyProvider)?.checklist ?? const [];
    if (items.isEmpty) return const SizedBox.shrink();
    return _DaySection(
      title: 'Daily checklist',
      subtitle: days == 1
          ? 'Today, and the streaks so far'
          : 'The last $days days, and the streaks',
      child: ChecklistInsights(days: days, now: DateTime.now()),
    );
  }
}

/// A titled block on the day view, matching [_ChartSection]'s spacing so the
/// two ranges do not look like different screens.
class _DaySection extends StatelessWidget {
  const _DaySection({required this.title, required this.child, this.subtitle});

  final String title;
  final String? subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: theme.textTheme.titleSmall),
          if (subtitle != null)
            Text(
              subtitle!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );
  }
}

/// The headline figures for the whole range.
class _SummaryGrid extends ConsumerWidget {
  const _SummaryGrid({required this.stats, this.bestNightMinutes});

  final RangeStats stats;

  /// The best night in the range, kept as a tile because it is the one figure
  /// people want without reading a chart.
  final int? bestNightMinutes;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final units = ref.watch(unitSystemProvider);
    final tiles = <({String label, String value, String? detail})>[
      (
        label: 'Feeds / day',
        value: stats.feedsPerDay.toStringAsFixed(1),
        detail: '${stats.totalFeeds} total',
      ),
      (
        label: 'Avg interval',
        value: TimelineFormat.interval(stats.avgFeedIntervalMinutes),
        detail: null,
      ),
      if (bestNightMinutes != null && bestNightMinutes! > 0)
        (
          label: 'Best night',
          value: TimelineFormat.interval(bestNightMinutes),
          detail: null,
        ),
      // Sleep, once there is any: the average day of those with sleep on
      // them, and the longest single stretch, which takes the place of the
      // "best night" between feeds that stood in for it.
      if (!stats.sleep.isEmpty)
        (
          label: stats.days.length == 1 ? 'Sleep' : 'Sleep / day',
          value: SleepFormat.length(stats.sleep.perDay),
          detail: switch (stats.sleep.napsPerDay) {
            0 => null,
            final n when stats.days.length == 1 =>
              n == 1 ? '1 nap' : '${n.round()} naps',
            final n => '${n.toStringAsFixed(1)} naps a day',
          },
        ),
      if (stats.sleep.longest case final l? when l > Duration.zero)
        (label: 'Longest sleep', value: SleepFormat.length(l), detail: null),
      (
        label: 'Diapers / day',
        value: stats.diapersPerDay.toStringAsFixed(1),
        detail: '${stats.totalDiapers} total',
      ),
      if (stats.totalBottleMl > 0)
        (
          label: 'Bottle total',
          value: '${TimelineFormat.ml(stats.totalBottleMl)} ml',
          detail: units.isMetric
              ? null
              : '${formatFlOz(stats.totalBottleMl)} fl oz',
        ),
      if (stats.totalBreastMinutes > 0)
        (
          label: 'Breast total',
          value: '${stats.totalBreastMinutes} min',
          detail: null,
        ),
      if (stats.totalPumpedMl > 0)
        (
          label: 'Pumped total',
          value: '${TimelineFormat.ml(stats.totalPumpedMl)} ml',
          detail: units.isMetric
              ? null
              : '${formatFlOz(stats.totalPumpedMl)} fl oz',
        ),
    ];

    final theme = Theme.of(context);
    Widget tile(({String label, String value, String? detail}) t) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(t.label, style: theme.textTheme.labelSmall),
          const SizedBox(height: 2),
          Text(t.value, style: theme.textTheme.titleMedium),
          if (t.detail != null)
            Text(t.detail!, style: theme.textTheme.bodySmall),
        ],
      ),
    );

    // A grid of equal tiles (#46): two across on a phone, three on anything
    // wider. Each row is as tall as its tallest tile, so the tiles line up
    // both ways; a last row that is short stretches its tiles across rather
    // than leaving one stranded at the left.
    const gap = 8.0;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: LayoutBuilder(
        builder: (context, box) {
          final columns = box.maxWidth >= 560 ? 3 : 2;
          return Column(
            key: ValueKey('summary-grid-$columns'),
            children: [
              for (var i = 0; i < tiles.length; i += columns) ...[
                if (i > 0) const SizedBox(height: gap),
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (
                        var j = i;
                        j < i + columns && j < tiles.length;
                        j++
                      ) ...[
                        if (j > i) const SizedBox(width: gap),
                        Expanded(child: tile(tiles[j])),
                      ],
                    ],
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _ChartSection extends ConsumerWidget {
  const _ChartSection({
    required this.title,
    required this.values,
    required this.labels,
    this.subtitle,
    this.valueFormat,
    this.axisFormat,
    this.secondaryFormat,
    this.days,
    this.segments,
  });

  final String title;
  final List<double> values;

  /// See [TrendChart.segments].
  final List<TrendSegment>? segments;
  final List<String> labels;

  /// The date behind each bar, when there is one.
  ///
  /// Null for a chart whose bars are not days — "Feeds by hour of day" packs
  /// the whole range into 24 columns, so no single day sits behind a bar and
  /// there is nothing to open.
  final List<DateTime>? days;

  /// Says what the bars are measured over when the title can't carry it —
  /// the night window, or that the range is stacked rather than daily.
  final String? subtitle;

  final String Function(double)? valueFormat;
  final String Function(double)? axisFormat;
  final String Function(double)? secondaryFormat;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final days = this.days;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: theme.textTheme.titleSmall),
          if (subtitle != null)
            Text(
              subtitle!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          const SizedBox(height: 4),
          TrendChart(
            // The heading above is drawn, not spoken by the chart — passing
            // it in is what lets the chart say what it is a chart *of*.
            title: title,
            subtitle: subtitle,
            values: values,
            labels: labels,
            valueFormat: valueFormat,
            axisFormat: axisFormat,
            secondaryFormat: secondaryFormat,
            segments: segments,
            // A spike in a trend is a question about a day, and the Timeline
            // is where that day is answered. Setting the day before pushing
            // is what makes the two screens meet.
            onOpenBar: days == null
                ? null
                : (i) {
                    if (i >= days.length) return;
                    ref.read(selectedDayProvider.notifier).setDay(days[i]);
                    context.push(AppRoutes.timeline);
                  },
          ),
        ],
      ),
    );
  }
}
