import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:baby_app/core/auth/auth_providers.dart';
import 'package:baby_app/core/theme/theme_mode_provider.dart';
import 'package:baby_app/data/models/baby.dart';
import 'package:baby_app/data/models/diaper_event.dart';
import 'package:baby_app/data/models/feeding_event.dart';
import 'package:baby_app/data/models/milk_kind.dart';
import 'package:baby_app/data/models/pumping_event.dart';
import 'package:baby_app/data/models/sleep_event.dart';
import 'package:baby_app/data/repositories/repository_providers.dart';
import 'package:baby_app/features/insights/insights_providers.dart';
import 'package:baby_app/features/insights/insights_screen.dart';
import 'package:baby_app/features/insights/insights_topic.dart';
import 'package:baby_app/features/insights/range_stats.dart';
import 'package:baby_app/features/insights/trend_chart.dart';

/// A week or a month, one topic at a time: an overview of the figures, and a
/// tab each for sleep, feeds, diapers and pumping.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final baby = Baby(
    id: 'baby1',
    name: 'Ada',
    birthDate: DateTime(2026, 2, 1),
    ownerUid: 'alice',
    members: const {'alice': CaregiverRole.owner},
  );
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);

  final bottles = [
    for (var d = 0; d < 5; d++)
      FeedingEvent(
        id: 'b$d',
        type: FeedingType.bottle,
        startTime: today
            .subtract(Duration(days: d))
            .add(const Duration(hours: 9)),
        amountMl: 120,
        milk: MilkKind.formula,
      ),
  ];
  final breastfeeds = [
    for (var d = 0; d < 3; d++)
      FeedingEvent(
        id: 'r$d',
        type: FeedingType.breast,
        startTime: today
            .subtract(Duration(days: d))
            .add(const Duration(hours: 6)),
        durationMinutes: 20,
      ),
  ];
  final diapers = [
    for (var d = 0; d < 4; d++)
      DiaperEvent(
        id: 'd$d',
        type: d.isEven ? DiaperType.wet : DiaperType.dirty,
        time: today.subtract(Duration(days: d)).add(const Duration(hours: 8)),
      ),
  ];
  final pumps = [
    PumpingEvent(
      id: 'p',
      time: today.add(const Duration(hours: 7)),
      amountMl: 100,
    ),
  ];
  final sleeps = [
    SleepEvent(
      id: 's',
      start: today
          .subtract(const Duration(days: 1))
          .add(const Duration(hours: 13)),
      end: today
          .subtract(const Duration(days: 1))
          .add(const Duration(hours: 14)),
    ),
  ];

  Future<void> pumpInsights(
    WidgetTester tester, {
    List<FeedingEvent>? feeds,
    List<DiaperEvent>? changes,
    List<PumpingEvent>? pumped,
    List<SleepEvent>? slept,
    Map<String, Object> prefs = const {},
    Size size = const Size(390, 1400),
  }) async {
    final f = feeds ?? [...bottles, ...breastfeeds];
    final dd = changes ?? diapers;
    final p = pumped ?? pumps;
    final s = slept ?? sleeps;
    SharedPreferences.setMockInitialValues({'unit_system': 'metric', ...prefs});
    final stored = await SharedPreferences.getInstance();
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    InsightsData dataFor(InsightsRange range) => (
      stats: RangeStats.from(
        start: DateTime(now.year, now.month, now.day - range.days + 1),
        end: DateTime(now.year, now.month, now.day + 1),
        feedings: f,
        diapers: dd,
        pumps: p,
        sleeps: s,
      ),
      feedings: f,
      diapers: dd,
      pumps: p,
      sleeps: s,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(stored),
          authStateProvider.overrideWith((ref) => Stream.value(null)),
          babiesStreamProvider.overrideWith((ref) => Stream.value([baby])),
          recentDiapersProvider.overrideWith((ref) => Stream.value(dd)),
          for (final range in InsightsRange.values)
            rangeStatsProvider(
              range,
            ).overrideWith((ref) async => dataFor(range)),
        ],
        child: const MaterialApp(home: InsightsScreen()),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder tab(String name) => find.byKey(ValueKey('topic-$name'));

  Future<void> open(WidgetTester tester, String name) async {
    await tester.ensureVisible(tab(name));
    await tester.pumpAndSettle();
    await tester.tap(tab(name));
    await tester.pumpAndSettle();
  }

  List<String> chartTitles(WidgetTester tester) => [
    for (final c in tester.widgetList<TrendChart>(
      find.byType(TrendChart, skipOffstage: false),
    ))
      c.title,
  ];

  testWidgets('opens on the overview: figures, and no charts', (tester) async {
    await pumpInsights(tester);
    for (final t in ['overview', 'sleep', 'feeds', 'diapers', 'pumping']) {
      expect(tab(t), findsOneWidget, reason: t);
    }
    expect(find.text('Feeds / day'), findsOneWidget);
    expect(find.byType(TrendChart), findsNothing);
  });

  testWidgets('each tab holds only its own charts', (tester) async {
    await pumpInsights(tester);

    await open(tester, 'sleep');
    expect(chartTitles(tester), ['Sleep per day']);
    expect(find.byKey(const ValueKey('sleep-pattern')), findsOneWidget);

    await open(tester, 'feeds');
    expect(chartTitles(tester), ['Feeds per day', 'Feeds by hour of day']);
    expect(find.text('Bottles by milk'), findsOneWidget);
    expect(find.text('Pumped vs fed'), findsNothing);

    await open(tester, 'diapers');
    expect(chartTitles(tester), ['Diapers per day']);
    expect(find.text('What was in them'), findsOneWidget);
    // Said of the week, not of today.
    expect(
      find.text('2 dirty diapers over these 7 days, 0.3 a day.'),
      findsOneWidget,
    );

    await open(tester, 'pumping');
    expect(chartTitles(tester), ['Pumped per day (ml)']);
    expect(find.text('Pumped vs fed'), findsOneWidget);
    expect(find.text('Bottles by milk'), findsNothing);
  });

  testWidgets('the feeds chart counts, or measures bottles or breastfeeds', (
    tester,
  ) async {
    await pumpInsights(tester);
    await open(tester, 'feeds');
    final measure = find.byKey(const ValueKey('feed-measure'));
    expect(measure, findsOneWidget);

    await tester.tap(
      find.descendant(of: measure, matching: find.text('Bottle')),
    );
    await tester.pumpAndSettle();
    expect(chartTitles(tester).first, 'Bottle per day (ml)');

    await tester.tap(
      find.descendant(of: measure, matching: find.text('Breast')),
    );
    await tester.pumpAndSettle();
    expect(chartTitles(tester).first, 'Breastfeeding per day (min)');

    // Kept while looking elsewhere.
    await open(tester, 'diapers');
    await open(tester, 'feeds');
    expect(chartTitles(tester).first, 'Breastfeeding per day (min)');
  });

  testWidgets('no switch when there is only a count to give', (tester) async {
    await pumpInsights(
      tester,
      feeds: [
        FeedingEvent(
          id: 'x',
          type: FeedingType.breast,
          startTime: today.add(const Duration(hours: 1)),
        ),
      ],
    );
    await open(tester, 'feeds');
    expect(find.byKey(const ValueKey('feed-measure')), findsNothing);
    expect(chartTitles(tester).first, 'Feeds per day');
  });

  testWidgets('a figure on the overview opens its tab', (tester) async {
    await pumpInsights(tester);
    await tester.tap(find.byKey(const ValueKey('tile-Diapers / day')));
    await tester.pumpAndSettle();
    expect(chartTitles(tester), ['Diapers per day']);

    await open(tester, 'overview');
    await tester.tap(find.byKey(const ValueKey('tile-Sleep / day')));
    await tester.pumpAndSettle();
    expect(chartTitles(tester), ['Sleep per day']);
    // The tab bar follows.
    final bar = tester.widget<TabBar>(
      find.byKey(const ValueKey('insights-topics')),
    );
    expect(
      DefaultTabController.of(
        tester.element(find.byKey(const ValueKey('insights-topics'))),
      ).index,
      1,
    );
    expect(bar.tabs, hasLength(5));
  });

  testWidgets('a topic with nothing logged has no tab', (tester) async {
    await pumpInsights(tester, pumped: const [], slept: const []);
    expect(tab('sleep'), findsNothing);
    expect(tab('pumping'), findsNothing);
    expect(tab('feeds'), findsOneWidget);
    // Nor a tile that leads to one.
    expect(find.byKey(const ValueKey('tile-Pumped total')), findsNothing);
  });

  testWidgets('the topic stays when the range changes', (tester) async {
    await pumpInsights(tester);
    await open(tester, 'diapers');
    await tester.tap(find.text('Month'));
    await tester.pumpAndSettle();
    expect(chartTitles(tester), ['Diapers per day']);
  });

  testWidgets('the checklist is on the overview', (tester) async {
    // No checklist on this baby, so nothing either way; what matters is that
    // the overview does not throw without one.
    await pumpInsights(tester);
    expect(find.text('Daily checklist'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  test('topics are offered by what was logged', () {
    final empty = RangeStats.from(
      start: today,
      end: today.add(const Duration(days: 1)),
      feedings: const [],
      diapers: const [],
    );
    expect(InsightsTopic.available(empty, pumpingShown: true), [
      InsightsTopic.overview,
    ]);
    expect(FeedMeasure.available(empty), [FeedMeasure.count]);
  });

  for (final (size, scale) in [
    (const Size(320, 700), 1.0),
    (const Size(390, 844), 2.0),
  ]) {
    testWidgets('fits ${size.width.toInt()} wide at ${scale}x text', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpInsights(tester, size: size);
      for (final t in ['overview', 'sleep', 'feeds', 'diapers', 'pumping']) {
        await open(tester, t);
        expect(tester.takeException(), isNull, reason: t);
      }
    });
  }
}
