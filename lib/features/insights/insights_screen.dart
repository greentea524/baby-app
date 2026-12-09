import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/format/unit_system.dart';
import '../../core/router/app_router.dart';
import '../../core/format/volume_format.dart';
import '../../data/repositories/repository_providers.dart';
import '../checklist/checklist_insights.dart';
import '../common/retryable_error.dart';
import '../home/home_prefs.dart';
import '../sleep/sleep_format.dart';
import '../timeline/timeline_format.dart';
import 'chart_palette.dart';
import 'day_timeline_strip.dart';
import 'day_view_data.dart';
import 'diaper_mix_bar.dart';
import 'feed_pattern_data.dart';
import 'insights_providers.dart';
import 'insights_topic.dart';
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

  /// The topic in view. Kept across a change of range, and put back to the
  /// overview only when the new range has nothing for it.
  InsightsTopic _topic = InsightsTopic.overview;

  /// What the feeds chart counts, kept across a change of topic or range.
  FeedMeasure _measure = FeedMeasure.count;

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
                        _viewToggleButton(
                          icon: Icons.insights,
                          tooltip: 'Charts',
                          selected: !_asTable,
                          onPressed: () => setState(() => _asTable = false),
                        ),
                        _viewToggleButton(
                          icon: Icons.table_rows_outlined,
                          tooltip: 'Table',
                          selected: _asTable,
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
                    error: (_, _) => RetryableError(
                      message: 'Could not load trends right now.',
                      onRetry: () => ref.invalidate(rangeStatsProvider(_range)),
                    ),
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
                                    data: data,
                                    range: _range,
                                    topic: _topic,
                                    onTopic: (t) => setState(() => _topic = t),
                                    measure: _measure,
                                    onMeasure: (m) =>
                                        setState(() => _measure = m),
                                  ),
                          ),
                  ),
                ),
              ],
            ),
    );
  }

  /// Renders the selected Charts / Table mode with a filled-tonal pill so the
  /// active state stands out clearly against the unselected option (#57).
  Widget _viewToggleButton({
    required IconData icon,
    required String tooltip,
    required bool selected,
    required VoidCallback onPressed,
  }) => selected
      ? IconButton.filledTonal(
          icon: Icon(icon),
          tooltip: tooltip,
          isSelected: true,
          onPressed: onPressed,
        )
      : IconButton(
          icon: Icon(icon),
          tooltip: tooltip,
          isSelected: false,
          onPressed: onPressed,
        );
}

class _Trends extends ConsumerWidget {
  const _Trends({
    required this.data,
    required this.range,
    required this.topic,
    required this.onTopic,
    required this.measure,
    required this.onMeasure,
  });

  final InsightsData data;
  final InsightsRange range;
  final InsightsTopic topic;
  final ValueChanged<InsightsTopic> onTopic;
  final FeedMeasure measure;
  final ValueChanged<FeedMeasure> onMeasure;

  RangeStats get stats => data.stats;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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

    final topics = InsightsTopic.available(
      stats,
      pumpingShown: ref.watch(showPumpingActionProvider),
    );
    // The topic chosen last, if this range has anything for it.
    final shown = topics.contains(topic) ? topic : InsightsTopic.overview;

    final labels = [for (final d in stats.days) '${d.day.month}/${d.day.day}'];
    final days = [for (final d in stats.days) d.day];
    final nights = nightStretchMinutes(days: days, feedings: data.feedings);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _TopicTabs(topics: topics, selected: shown, onSelected: onTopic),
        Expanded(
          child: ListView(
            // Each topic keeps its own place: carried over, a tab would open
            // partway down a list it is not.
            key: PageStorageKey('insights-${shown.name}'),
            padding: const EdgeInsets.only(bottom: 24),
            children: switch (shown) {
              InsightsTopic.overview => [
                const SizedBox(height: 12),
                // The week against the one before, ahead of the week's
                // figures (#49).
                if (range == InsightsRange.week) const WeeklySummaryCard(),
                _SummaryGrid(
                  stats: stats,
                  bestNightMinutes: stats.hasSleep || nights.isEmpty
                      ? null
                      : nights.reduce((a, b) => a > b ? a : b),
                  onOpen: (t) {
                    if (topics.contains(t)) onTopic(t);
                  },
                ),
                _ChecklistSection(days: range.days),
              ],
              InsightsTopic.sleep => _sleep(context, ref, labels, days),
              InsightsTopic.feeds => _feeds(context, ref, labels, days, nights),
              InsightsTopic.diapers => _diapers(ref, labels, days),
              InsightsTopic.pumping => _pumping(ref, labels, days),
            },
          ),
        ),
      ],
    );
  }

  List<Widget> _sleep(
    BuildContext context,
    WidgetRef ref,
    List<String> labels,
    List<DateTime> days,
  ) => [
    _ChartSection(
      title: 'Sleep per day',
      subtitle:
          'Each day midnight to midnight, so a night counts on '
          'both days it touches',
      values: [
        for (final d in stats.days) d.stats.sleep.total.inMinutes.toDouble(),
      ],
      labels: labels,
      valueFormat: (v) => SleepFormat.length(Duration(minutes: v.round())),
      axisFormat: (v) => '${(v / 60).toStringAsFixed(0)}h',
      days: days,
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
            for (final d in stats.days) d.stats.sleep.naps.inMinutes.toDouble(),
          ],
        ),
      ],
    ),
    _DaySection(
      title: 'When they slept',
      subtitle: 'One row a day, midnight to midnight. Tap a day to open it',
      child: SleepPatternChart(
        key: const ValueKey('sleep-pattern'),
        days: days,
        sleeps: data.sleeps,
        now: DateTime.now(),
        onOpenDay: (day) {
          ref.read(selectedDayProvider.notifier).setDay(day);
          context.push(AppRoutes.timeline);
        },
      ),
    ),
  ];

  List<Widget> _feeds(
    BuildContext context,
    WidgetRef ref,
    List<String> labels,
    List<DateTime> days,
    List<int> nights,
  ) {
    final units = ref.watch(unitSystemProvider);
    final measures = FeedMeasure.available(stats);
    final shown = measures.contains(measure) ? measure : FeedMeasure.count;
    final byHour = feedsByHour(data.feedings);

    final chart = switch (shown) {
      FeedMeasure.count => _ChartSection(
        title: 'Feeds per day',
        values: [for (final d in stats.days) d.stats.feedCount.toDouble()],
        labels: labels,
        days: days,
      ),
      FeedMeasure.bottle => _ChartSection(
        title: units.isMetric
            ? 'Bottle per day (ml)'
            : 'Bottle per day (ml · fl oz)',
        values: [for (final d in stats.days) d.stats.bottleMl],
        labels: labels,
        secondaryFormat: units.isMetric ? null : formatFlOz,
        days: days,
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
      FeedMeasure.breast => _ChartSection(
        title: 'Breastfeeding per day (min)',
        values: [for (final d in stats.days) d.stats.breastMinutes.toDouble()],
        labels: labels,
        days: days,
      ),
    };

    return [
      // Count, bottle volume or minutes at the breast: the same days three
      // ways, which were three charts one under another.
      if (measures.length > 1)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: Align(
            alignment: Alignment.centerLeft,
            child: SegmentedButton<FeedMeasure>(
              key: const ValueKey('feed-measure'),
              style: const ButtonStyle(
                visualDensity: VisualDensity(horizontal: -2, vertical: -2),
              ),
              showSelectedIcon: false,
              segments: [
                for (final m in measures)
                  ButtonSegment(value: m, label: Text(m.label)),
              ],
              selected: {shown},
              onSelectionChanged: (s) => onMeasure(s.first),
            ),
          ),
        ),
      chart,
      if (stats.totalBottleMl > 0)
        _MilkSections(
          mix: MilkMix.of(stats.totalBottleMlByMilk),
          pumpedMl: stats.totalPumpedMl,
          scope: 'over these ${range.days} days',
          pumped: false,
        ),
      _ChartSection(
        title: 'Feeds by hour of day',
        subtitle: 'All ${range.days} days stacked together',
        values: [for (final c in byHour) c.toDouble()],
        labels: [for (var h = 0; h < 24; h++) hourLabel(h)],
      ),
      // The gap between night feeds was the nearest thing to sleep the app
      // had. Once sleep itself is logged its own tab answers the question
      // directly, and two charts of almost the same thing is one too many.
      if (!stats.hasSleep)
        _ChartSection(
          title: 'Longest night stretch',
          subtitle:
              'Between milk feeds, '
              '${hourLabel(nightStartHour)}–${hourLabel(nightEndHour)}',
          values: [for (final m in nights) m.toDouble()],
          labels: labels,
          valueFormat: (v) => TimelineFormat.interval(v.round()),
          // "13h 12m" does not fit the axis gutter; the caption still spells
          // the tapped night out in full.
          axisFormat: (v) => '${(v / 60).toStringAsFixed(1)}h',
          days: days,
        ),
    ];
  }

  List<Widget> _diapers(
    WidgetRef ref,
    List<String> labels,
    List<DateTime> days,
  ) => [
    _ChartSection(
      title: 'Diapers per day',
      values: [for (final d in stats.days) d.stats.diaperCount.toDouble()],
      labels: labels,
      days: days,
    ),
    // What was in them over the range, as the day view shows for a day.
    _DaySection(
      title: 'What was in them',
      child: DiaperMixBar(
        mix: diaperMix(data.diapers),
        lastWithPoop: lastWithPoop([
          ...data.diapers,
          ...ref.watch(recentDiapersProvider).value ?? const [],
        ]),
        now: DateTime.now(),
        days: range.days,
      ),
    ),
  ];

  List<Widget> _pumping(
    WidgetRef ref,
    List<String> labels,
    List<DateTime> days,
  ) {
    final units = ref.watch(unitSystemProvider);
    return [
      if (stats.totalPumpedMl > 0)
        _ChartSection(
          title: units.isMetric
              ? 'Pumped per day (ml)'
              : 'Pumped per day (ml · fl oz)',
          values: [for (final d in stats.days) d.stats.pumpedMl],
          labels: labels,
          secondaryFormat: units.isMetric ? null : formatFlOz,
          days: days,
        ),
      _MilkSections(
        mix: MilkMix.of(stats.totalBottleMlByMilk),
        pumpedMl: stats.totalPumpedMl,
        scope: 'over these ${range.days} days',
        byMilk: false,
      ),
    ];
  }
}

/// The topics, as tabs under the range picker.
///
/// Scrolls sideways when there are more than fit, as at a large text size;
/// the one selected is brought into view.
class _TopicTabs extends StatelessWidget {
  const _TopicTabs({
    required this.topics,
    required this.selected,
    required this.onSelected,
  });

  final List<InsightsTopic> topics;
  final InsightsTopic selected;
  final ValueChanged<InsightsTopic> onSelected;

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      // A new controller when the set of tabs changes, as between a week
      // with pumping and a month without.
      key: ValueKey(topics.map((t) => t.name).join(',')),
      length: topics.length,
      initialIndex: topics.indexOf(selected),
      child: Builder(
        builder: (context) {
          // Follows a change made from outside the tabs: a summary tile.
          final controller = DefaultTabController.of(context);
          final i = topics.indexOf(selected);
          if (controller.index != i) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (controller.index != i) controller.animateTo(i);
            });
          }
          return TabBar(
            key: const ValueKey('insights-topics'),
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            labelPadding: const EdgeInsets.symmetric(horizontal: 12),
            padding: const EdgeInsets.symmetric(horizontal: 4),
            onTap: (i) => onSelected(topics[i]),
            tabs: [
              for (final t in topics)
                Tab(key: ValueKey('topic-${t.name}'), text: t.label),
            ],
          );
        },
      ),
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
    this.byMilk = true,
    this.pumped = true,
  });

  /// Whether to show "Bottles by milk", and "Pumped vs fed": the range view
  /// puts the first under Feeds and the second under Pumping.
  final bool byMilk;
  final bool pumped;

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
        if (byMilk && mix.totalMl > 0)
          _DaySection(
            title: 'Bottles by milk',
            // Bottles only: a breastfeed has minutes and no volume, so it
            // cannot be a share of millilitres.
            subtitle: 'Bottle feeds $scope, by volume',
            child: MilkMixBar(mix: mix, units: units),
          ),
        if (pumped && pumping && (pumpedMl > 0 || mix.breastMilkMl > 0))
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
  const _SummaryGrid({required this.stats, this.bestNightMinutes, this.onOpen});

  final RangeStats stats;

  /// Opens the topic a tile is about: Sleep / day the sleep charts, and so
  /// on. Null on the day view, which has no topics, and where the tiles are
  /// only figures.
  final ValueChanged<InsightsTopic>? onOpen;

  /// The best night in the range, kept as a tile because it is the one figure
  /// people want without reading a chart.
  final int? bestNightMinutes;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final units = ref.watch(unitSystemProvider);
    final tiles = <_Tile>[
      (
        label: 'Feeds / day',
        topic: InsightsTopic.feeds,
        value: stats.feedsPerDay.toStringAsFixed(1),
        detail: '${stats.totalFeeds} total',
      ),
      (
        label: 'Avg interval',
        topic: InsightsTopic.feeds,
        value: TimelineFormat.interval(stats.avgFeedIntervalMinutes),
        detail: null,
      ),
      if (bestNightMinutes != null && bestNightMinutes! > 0)
        (
          label: 'Best night',
          topic: InsightsTopic.feeds,
          value: TimelineFormat.interval(bestNightMinutes),
          detail: null,
        ),
      // Sleep, once there is any: the average day of those with sleep on
      // them, and the longest single stretch, which takes the place of the
      // "best night" between feeds that stood in for it.
      if (!stats.sleep.isEmpty)
        (
          label: stats.days.length == 1 ? 'Sleep' : 'Sleep / day',
          topic: InsightsTopic.sleep,
          value: SleepFormat.length(stats.sleep.perDay),
          detail: switch (stats.sleep.napsPerDay) {
            0 => null,
            final n when stats.days.length == 1 =>
              n == 1 ? '1 nap' : '${n.round()} naps',
            final n => '${n.toStringAsFixed(1)} naps a day',
          },
        ),
      if (stats.sleep.longest case final l? when l > Duration.zero)
        (
          label: 'Longest sleep',
          topic: InsightsTopic.sleep,
          value: SleepFormat.length(l),
          detail: null,
        ),
      (
        label: 'Diapers / day',
        topic: InsightsTopic.diapers,
        value: stats.diapersPerDay.toStringAsFixed(1),
        detail: '${stats.totalDiapers} total',
      ),
      if (stats.totalBottleMl > 0)
        (
          label: 'Bottle total',
          topic: InsightsTopic.feeds,
          value: '${TimelineFormat.ml(stats.totalBottleMl)} ml',
          detail: units.isMetric
              ? null
              : '${formatFlOz(stats.totalBottleMl)} fl oz',
        ),
      if (stats.totalBreastMinutes > 0)
        (
          label: 'Breast total',
          topic: InsightsTopic.feeds,
          value: '${stats.totalBreastMinutes} min',
          detail: null,
        ),
      if (stats.totalPumpedMl > 0)
        (
          label: 'Pumped total',
          topic: InsightsTopic.pumping,
          value: '${TimelineFormat.ml(stats.totalPumpedMl)} ml',
          detail: units.isMetric
              ? null
              : '${formatFlOz(stats.totalPumpedMl)} fl oz',
        ),
    ];

    final theme = Theme.of(context);
    Widget tile(_Tile t) {
      final open = onOpen;
      final body = Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(t.label, style: theme.textTheme.labelSmall),
                ),
                // Says the tile leads somewhere, as a row's chevron does.
                if (open != null)
                  Icon(
                    Icons.chevron_right,
                    size: 16,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
              ],
            ),
            const SizedBox(height: 2),
            Text(t.value, style: theme.textTheme.titleMedium),
            if (t.detail != null)
              Text(t.detail!, style: theme.textTheme.bodySmall),
          ],
        ),
      );
      return Material(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: open == null
            ? body
            : InkWell(
                key: ValueKey('tile-${t.label}'),
                onTap: () => open(t.topic),
                child: Semantics(
                  button: true,
                  hint: 'Opens ${t.topic.label}',
                  child: body,
                ),
              ),
      );
    }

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

/// A figure on the summary grid, and the topic whose charts it heads.
typedef _Tile = ({
  String label,
  String value,
  String? detail,
  InsightsTopic topic,
});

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
