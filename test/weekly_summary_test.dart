import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:baby_app/core/theme/theme_mode_provider.dart';
import 'package:baby_app/data/models/care_stay.dart';
import 'package:baby_app/data/models/diaper_event.dart';
import 'package:baby_app/data/models/feeding_event.dart';
import 'package:baby_app/data/models/milk_kind.dart';
import 'package:baby_app/data/models/pumping_event.dart';
import 'package:baby_app/features/away/auto_feed.dart';
import 'package:baby_app/features/insights/insights_providers.dart';
import 'package:baby_app/features/insights/weekly_summary.dart';
import 'package:baby_app/features/insights/weekly_summary_card.dart';

/// The weekly summary (#49), over fixed weeks.
void main() {
  // Wednesday 2 December: "this week" is Wed 25 Nov – Tue 1 Dec, and the
  // week before is Wed 18 – Tue 24 Nov.
  final today = DateTime(2026, 12, 2, 9);
  DateTime nov(int d, int h, [int m = 0]) => DateTime(2026, 11, d, h, m);
  DateTime dec(int d, int h, [int m = 0]) => DateTime(2026, 12, d, h, m);

  var n = 0;
  FeedingEvent bottle(
    DateTime t, {
    double ml = 120,
    MilkKind? milk = MilkKind.expressed,
    bool snack = false,
    String? id,
  }) => FeedingEvent(
    id: id ?? 'f${n++}',
    type: FeedingType.bottle,
    startTime: t,
    amountMl: ml,
    milk: milk,
    isSnack: snack,
  );
  DiaperEvent diaper(DateTime t, DiaperType type) =>
      DiaperEvent(id: 'd${n++}', type: type, time: t);

  /// Every 3 hours from 6 am to 9 pm, plus 2 am: six feeds a day.
  List<FeedingEvent> steadyDays(List<DateTime> days, {double ml = 120}) => [
    for (final d in days)
      for (final h in [2, 6, 9, 12, 15, 18])
        bottle(DateTime(d.year, d.month, d.day, h), ml: ml),
  ];
  List<DateTime> range(DateTime from, int count) => [
    for (var i = 0; i < count; i++)
      DateTime(from.year, from.month, from.day + i),
  ];

  test('takes the last seven whole days, not part of today', () {
    final s = weeklySummary(
      today: today,
      feedings: [...steadyDays(range(nov(25, 0), 7)), bottle(dec(2, 6))],
      diapers: const [],
      pumps: const [],
      stays: const [],
    );
    expect(s.thisWeek.start, nov(25, 0));
    expect(s.thisWeek.end, dec(2, 0));
    expect(s.lastWeek.start, nov(18, 0));
    // Today's 6 am feed is not in it.
    expect(s.thisWeek.feedsPerDay, 6);
  });

  test('feeds a day leave out top-ups and solids; milk counts top-ups', () {
    final feeds = [
      ...steadyDays(range(nov(25, 0), 7)),
      for (final d in range(nov(25, 0), 7)) ...[
        bottle(DateTime(d.year, d.month, d.day, 20), ml: 30, snack: true),
        FeedingEvent(
          id: 'solid${d.day}',
          type: FeedingType.solids,
          startTime: DateTime(d.year, d.month, d.day, 17),
        ),
      ],
    ];
    final w = weeklySummary(
      today: today,
      feedings: feeds,
      diapers: const [],
      pumps: const [],
      stays: const [],
    ).thisWeek;
    expect(w.feedsPerDay, 6);
    expect(w.mlPerDay, 6 * 120 + 30);
  });

  test('milk is split by kind where the bottle says', () {
    final w = weekFigures(
      start: nov(25, 0),
      feedings: [
        bottle(nov(25, 9), ml: 140, milk: MilkKind.expressed),
        bottle(nov(26, 9), ml: 70, milk: MilkKind.formula),
        bottle(nov(27, 9), ml: 70, milk: null),
      ],
      diapers: const [],
      pumps: const [],
      stays: const [],
    );
    expect(w.mlPerDay, 40);
    expect(w.mlPerDayByMilk, {MilkKind.expressed: 20, MilkKind.formula: 10});
  });

  test('diapers: a both counts as wet and dirty, and dirty-free days', () {
    final w = weekFigures(
      start: nov(25, 0),
      feedings: const [],
      diapers: [
        diaper(nov(25, 8), DiaperType.wet),
        diaper(nov(25, 12), DiaperType.both),
        diaper(nov(26, 8), DiaperType.dirty),
        diaper(nov(28, 8), DiaperType.wet),
        // Neither wet nor dirty, so in neither figure.
        diaper(nov(27, 8), DiaperType.dry),
        // Outside the week.
        diaper(dec(2, 8), DiaperType.dirty),
      ],
      pumps: const [],
      stays: const [],
    );
    expect(w.wetPerDay, closeTo(3 / 7, 1e-9));
    expect(w.dirtyPerDay, closeTo(2 / 7, 1e-9));
    // Dirty on the 25th and 26th only.
    expect(w.daysWithoutDirty, 5);
  });

  test('the longest night stretch, including the night into today', () {
    final feeds = [
      ...steadyDays(range(nov(25, 0), 7)),
      // The last night of the week: 9 pm on the 1st to 5:30 am today, once
      // the 2 am feed is taken out.
      bottle(dec(1, 21)),
      bottle(dec(2, 5, 30)),
    ]..removeWhere((f) => f.startTime == dec(2, 2));
    final w = weeklySummary(
      today: today,
      feedings: feeds,
      diapers: const [],
      pumps: const [],
      stays: const [],
    ).thisWeek;
    expect(w.longestNightMinutes, 8 * 60 + 30);
  });

  group('a week with gaps', () {
    // Only three of the seven days logged at all.
    final feeds = steadyDays([nov(25, 0), nov(27, 0), dec(1, 0)]);
    final w = weekFigures(
      start: nov(25, 0),
      feedings: feeds,
      diapers: [diaper(nov(25, 9), DiaperType.dirty)],
      pumps: const [],
      stays: const [],
    );

    test('averages over the whole week, as a week is', () {
      expect(w.feedsPerDay, closeTo(18 / 7, 1e-9));
    });

    test('counts the unlogged days as days without a dirty diaper', () {
      expect(w.daysWithoutDirty, 6);
    });

    test('an empty week is empty, and compares with nothing', () {
      final empty = weekFigures(
        start: nov(18, 0),
        feedings: feeds,
        diapers: const [],
        pumps: const [],
        stays: const [],
      );
      expect(empty.isEmpty, isTrue);
      // With no feeds at all there is no night to measure. (The feeds of
      // the 25th do measure the night of the 24th, the last of this week:
      // a night belongs to the evening it starts on.)
      expect(
        weekFigures(
          start: nov(18, 0),
          feedings: const [],
          diapers: const [],
          pumps: const [],
          stays: const [],
        ).longestNightMinutes,
        isNull,
      );
    });
  });

  group('a week with a drop-off', () {
    final stay = CareStay(
      id: 's1',
      droppedAt: nov(27, 8),
      pickedUpAt: nov(28, 17),
      carer: 'Grandparents',
      amountMl: 120,
      milk: MilkKind.expressed,
      intervalMinutes: 180,
    );
    final autos = [
      for (final t in [nov(27, 11), nov(27, 14), nov(28, 11), nov(28, 14)])
        bottle(t, id: autoFeedId(stay, t)),
    ];
    final w = weekFigures(
      start: nov(25, 0),
      feedings: [
        ...steadyDays([nov(25, 0), nov(26, 0)]),
        ...autos,
      ],
      diapers: const [],
      pumps: const [],
      stays: [stay],
    );

    test('counts each day away once', () {
      expect(w.daysAway, 2);
    });

    test('counts the automatic feeds, and in the totals', () {
      expect(w.autoFeeds, 4);
      expect(w.feedsPerDay, closeTo(16 / 7, 1e-9));
    });

    test('a stay still open counts up to the end of the week', () {
      final open = CareStay(
        id: 's2',
        droppedAt: nov(30, 18),
        carer: 'Sitter',
        intervalMinutes: 180,
      );
      final w = weekFigures(
        start: nov(25, 0),
        feedings: const [],
        diapers: const [],
        pumps: const [],
        stays: [open],
      );
      expect(w.daysAway, 2); // 30 Nov and 1 Dec.
    });
  });

  test('pumping per day', () {
    final w = weekFigures(
      start: nov(25, 0),
      feedings: const [],
      diapers: const [],
      pumps: [
        for (final d in range(nov(25, 0), 7)) ...[
          PumpingEvent(
            id: 'p${d.day}a',
            time: d.add(const Duration(hours: 7)),
            amountMl: 100,
          ),
          PumpingEvent(
            id: 'p${d.day}b',
            time: d.add(const Duration(hours: 19)),
            amountMl: 80,
          ),
        ],
      ],
      stays: const [],
    );
    expect(w.pumpsPerDay, 2);
    expect(w.pumpedMlPerDay, 180);
  });

  group('the card', () {
    Future<void> pump(
      WidgetTester tester,
      WeeklySummary? s, {
      String units = 'metric',
    }) async {
      SharedPreferences.setMockInitialValues({'unit_system': units});
      final stored = await SharedPreferences.getInstance();
      tester.view.physicalSize = const Size(390, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(stored),
            weeklySummaryProvider.overrideWith((ref) async => s),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(child: WeeklySummaryCard()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    WeeklySummary sample() => weeklySummary(
      today: today,
      feedings: [
        ...steadyDays(range(nov(18, 0), 7), ml: 100),
        ...steadyDays(range(nov(25, 0), 7), ml: 120),
        // An extra feed a day this week.
        for (final d in range(nov(25, 0), 7))
          bottle(DateTime(d.year, d.month, d.day, 21)),
      ],
      diapers: const [],
      pumps: const [],
      stays: const [],
    );

    testWidgets('shows the week and which way it moved', (tester) async {
      await pump(tester, sample());
      expect(find.text('This week'), findsOneWidget);
      expect(find.textContaining('Nov 25 – Dec 1'), findsOneWidget);
      expect(find.text('7.0'), findsOneWidget); // feeds a day
      expect(find.byIcon(Icons.arrow_upward), findsWidgets);
      // 6 × 100 → 7 × 120 a day: up 240 ml.
      expect(find.text('240 ml'), findsOneWidget);
    });

    testWidgets('with US units, leads with ml and puts ounces under (#81)', (
      tester,
    ) async {
      // Every other screen leads with ml, the unit typed and the one on the
      // bottle. This card alone used to give only ounces.
      await pump(tester, sample(), units: 'us');
      // 7 × 120 ml a day.
      expect(find.text('840 ml'), findsOneWidget);
      expect(find.text('28.4 fl oz'), findsOneWidget);
      // The change stays in the unit the figure is in.
      expect(find.text('240 ml'), findsOneWidget);
      expect(find.textContaining('fl oz', findRichText: true), findsOneWidget);
    });

    testWidgets('is not shown with nothing logged', (tester) async {
      await pump(tester, null);
      expect(find.byKey(const ValueKey('weekly-summary')), findsNothing);
    });
  });
}
