import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:baby_app/core/auth/auth_providers.dart';
import 'package:baby_app/core/format/unit_system.dart';
import 'package:baby_app/core/theme/theme_mode_provider.dart';
import 'package:baby_app/data/models/baby.dart';
import 'package:baby_app/data/models/feeding_event.dart';
import 'package:baby_app/data/models/sleep_event.dart';
import 'package:baby_app/data/repositories/repository_providers.dart';
import 'package:baby_app/features/export/csv_export.dart';
import 'package:baby_app/features/export/export_data.dart';
import 'package:baby_app/features/export/report_summary.dart';
import 'package:baby_app/features/insights/day_timeline_strip.dart';
import 'package:baby_app/features/insights/day_view_data.dart';
import 'package:baby_app/features/insights/insights_providers.dart';
import 'package:baby_app/features/insights/insights_screen.dart';
import 'package:baby_app/features/insights/range_stats.dart';
import 'package:baby_app/features/insights/report_tables.dart';
import 'package:baby_app/features/insights/weekly_summary.dart';
import 'package:baby_app/features/sleep/sleep_stats.dart';
import 'package:baby_app/features/timeline/timeline_screen.dart';

/// Sleep beyond Home: each day's share of it, the averages over a range,
/// the day strip's bands, the weekly summary, Insights and the export.
void main() {
  final day = DateTime(2026, 12, 3);
  DateTime at(int dayOffset, int hour, [int minute = 0]) =>
      DateTime(day.year, day.month, day.day + dayOffset, hour, minute);

  /// A night from 8pm on [d] to 6am the next day.
  SleepEvent night(int d) =>
      SleepEvent(id: 'n$d', start: at(d, 20), end: at(d + 1, 6));

  /// A 90-minute nap at 1pm on [d].
  SleepEvent nap(int d) =>
      SleepEvent(id: 'p$d', start: at(d, 13), end: at(d, 14, 30));

  group('a day of sleep', () {
    test('takes only its own part of a night either side of it', () {
      final s = SleepDay.of([night(-1), nap(0), night(0)], day, now: at(5, 0));
      // Midnight to 6am, the nap, and 8pm to midnight.
      expect(s.total, const Duration(hours: 11, minutes: 30));
      expect(s.night, const Duration(hours: 10));
      expect(s.naps, const Duration(minutes: 90));
    });

    test('counts naps on the day they began', () {
      final s = SleepDay.of([night(-1), nap(0), night(0)], day, now: at(5, 0));
      expect(s.napCount, 1);
    });

    test('measures the longest sleep whole, on the morning it ended', () {
      // Last night's ten hours are this morning's answer, though most of it
      // was yesterday; tonight's will be tomorrow's.
      final s = SleepDay.of([night(-1), nap(0)], day, now: at(5, 0));
      expect(s.longest, const Duration(hours: 10));
      final tonight = SleepDay.of([night(0)], day, now: at(5, 0));
      expect(tonight.longest, isNull);
    });

    test('a sleep still running is today\'s longest so far', () {
      final s = SleepDay.of(
        [SleepEvent(id: 'r', start: at(-1, 21))],
        day,
        now: at(0, 2),
      );
      expect(s.longest, const Duration(hours: 5));
    });

    test('counts a sleep still running up to now and no further', () {
      final s = SleepDay.of(
        [SleepEvent(id: 'r', start: at(0, 13))],
        day,
        now: at(0, 13, 40),
      );
      expect(s.total, const Duration(minutes: 40));
      expect(s.napCount, 1);
    });

    test('ignores sleeps that do not touch it', () {
      final s = SleepDay.of([nap(-2), nap(2)], day, now: at(5, 0));
      expect(s.isEmpty, isTrue);
    });
  });

  group('several days of sleep', () {
    test('averages over the days with sleep on them', () {
      // Logging began on day 1 of a seven-day window.
      final byDay = {
        for (var d = 0; d < 7; d++)
          at(d, 0): SleepDay.of([nap(1), nap(2)], at(d, 0), now: at(10, 0)),
      };
      final span = SleepSpan.of(byDay, now: at(10, 0));
      expect(span.days, 2);
      expect(span.perDay, const Duration(minutes: 90));
      expect(span.napsPerDay, 1);
      expect(span.longest, const Duration(minutes: 90));
    });

    test('leaves today out while it is still under way', () {
      final now = at(1, 15);
      final byDay = {
        at(0, 0): SleepDay.of([night(-1), nap(0)], at(0, 0), now: now),
        at(1, 0): SleepDay.of([nap(1)], at(1, 0), now: now),
      };
      final span = SleepSpan.of(byDay, now: now);
      expect(span.days, 1);
      expect(span.perDay, const Duration(hours: 7, minutes: 30));
    });

    test('but uses today when it is all there is', () {
      final now = at(0, 15);
      final span = SleepSpan.of({
        at(0, 0): SleepDay.of([nap(0)], at(0, 0), now: now),
      }, now: now);
      expect(span.days, 1);
      expect(span.perDay, const Duration(minutes: 90));
    });
  });

  group('the day strip', () {
    test('draws each sleep as a band clipped to the day', () {
      final bands = daySleepBands(
        day: day,
        sleeps: [night(0), nap(0), night(-1)],
        now: at(5, 0),
      );
      expect(bands, [
        (from: 0.0, to: 6.0),
        (from: 13.0, to: 14.5),
        (from: 20.0, to: 24.0),
      ]);
    });

    test('stops a running sleep at now', () {
      final bands = daySleepBands(
        day: day,
        sleeps: [SleepEvent(id: 'r', start: at(0, 13))],
        now: at(0, 14),
      );
      expect(bands, [(from: 13.0, to: 14.0)]);
    });

    testWidgets('a day with only sleep on it is not an empty day', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DayTimelineStrip(
              marks: const [],
              sleeps: const [(from: 0.0, to: 6.0), (from: 20.0, to: 24.0)],
            ),
          ),
        ),
      );
      expect(find.text('Nothing logged on this day.'), findsNothing);
      expect(find.text('10h sleep'), findsOneWidget);
      expect(
        find.bySemanticsLabel(RegExp(r'Slept 10h in 2 stretches')),
        findsOneWidget,
      );
    });
  });

  group('a range on Insights', () {
    final stats = RangeStats.from(
      start: at(0, 0),
      end: at(3, 0),
      feedings: const [],
      diapers: const [],
      sleeps: [night(-1), nap(0), night(0), night(1)],
      now: at(10, 0),
    );

    test('gives each day its own share of the nights', () {
      expect(
        [for (final d in stats.days) d.stats.sleep.total.inHours],
        [
          11, // 6 + 1.5 + 4, rounded down
          10,
          6,
        ],
      );
    });

    test('is not empty with sleep and nothing else', () {
      expect(stats.hasSleep, isTrue);
      expect(stats.isEmpty, isFalse);
      expect(stats.activeDays, 3);
    });
  });

  group('the weekly summary', () {
    final today = at(7, 9);

    test('has the average day and the longest sleep of the week', () {
      final week = weekFigures(
        start: at(0, 0),
        feedings: const [],
        diapers: const [],
        pumps: const [],
        stays: const [],
        sleeps: [
          for (var d = -1; d < 7; d++) night(d),
          for (var d = 0; d < 7; d++) nap(d),
        ],
        now: today,
      );
      expect(week.sleep.days, 7);
      expect(week.sleep.perDay, const Duration(hours: 11, minutes: 30));
      expect(week.sleep.napsPerDay, 1);
      expect(week.sleep.longest, const Duration(hours: 10));
      expect(week.isEmpty, isFalse);
    });

    test('has no sleep for a week with none logged', () {
      final week = weekFigures(
        start: at(0, 0),
        feedings: const [],
        diapers: const [],
        pumps: const [],
        stays: const [],
        now: today,
      );
      expect(week.sleep.isEmpty, isTrue);
      expect(week.sleep.longest, isNull);
    });
  });

  group('the export', () {
    ExportData data(List<SleepEvent> sleeps) => ExportData(
      baby: Baby(
        id: 'b',
        name: 'Ada',
        birthDate: DateTime(2026, 1, 1),
        ownerUid: 'u',
        members: const {'u': CaregiverRole.owner},
      ),
      start: at(0, 0),
      end: at(2, 0),
      feedings: const [],
      diapers: const [],
      growth: const [],
      sleeps: sleeps,
      units: UnitSystem.metric,
    );

    test('lists each sleep that began in the window as a row', () {
      final csv = buildCsv(
        data([
          night(-1),
          nap(0),
          SleepEvent(id: 'r', start: at(1, 21), notes: 'Crib'),
        ]),
        now: at(1, 23),
      );
      final lines = csv.trim().split('\n');
      final header = lines.first.split(',');
      final rows = lines.skip(1).toList();
      // Last night began the day before the window: counted in the report's
      // first morning, but not one of its rows.
      expect(rows, hasLength(2));
      for (final row in rows) {
        expect(row.split(','), hasLength(header.length), reason: row);
      }

      String cell(String row, String column) =>
          row.split(',')[header.indexOf(column)];
      final napRow = rows.first;
      expect(cell(napRow, 'Type'), 'Sleep');
      expect(cell(napRow, 'Subtype'), 'nap');
      expect(cell(napRow, 'Time'), '13:00');
      expect(cell(napRow, 'Duration (min)'), '90');
      expect(cell(napRow, 'Until'), '2026-12-03 14:30');

      final running = rows.last;
      expect(cell(running, 'Subtype'), 'night');
      expect(cell(running, 'Duration (min)'), '');
      expect(cell(running, 'Until'), 'still asleep');
      expect(cell(running, 'Notes'), 'Crib');
    });

    test("the report counts the first morning's part of last night", () {
      final summary = ReportSummary.from(
        data([night(-1), nap(0), night(0)]),
        now: at(5, 0),
      );
      expect(summary.hasSleep, isTrue);
      expect(
        [for (final d in summary.daily) d.stats.sleep.total],
        [const Duration(hours: 11, minutes: 30), const Duration(hours: 6)],
      );
      // Day two ended at the window's edge and has nothing else on it, but
      // still has its morning of sleep, so it is a row.
      expect(summary.daily, hasLength(2));
    });
  });

  group('the Insights screen', () {
    TestWidgetsFlutterBinding.ensureInitialized();

    final baby = Baby(
      id: 'baby1',
      name: 'Ada',
      birthDate: DateTime(2026, 2, 1),
      ownerUid: 'alice',
      members: const {'alice': CaregiverRole.owner},
    );
    final now = DateTime.now();
    final midnight = DateTime(now.year, now.month, now.day);
    final feeds = [
      for (var d = 1; d < 6; d++)
        FeedingEvent(
          id: 'f$d',
          type: FeedingType.bottle,
          startTime: midnight
              .subtract(Duration(days: d))
              .add(const Duration(hours: 10)),
          amountMl: 120,
        ),
    ];

    InsightsData dataFor(InsightsRange range, List<SleepEvent> sleeps) {
      final start = DateTime(now.year, now.month, now.day - range.days + 1);
      final end = DateTime(now.year, now.month, now.day + 1);
      return (
        stats: RangeStats.from(
          start: start,
          end: end,
          feedings: feeds,
          diapers: const [],
          sleeps: sleeps,
          now: now,
        ),
        feedings: feeds,
        diapers: const [],
        pumps: const [],
        sleeps: sleeps,
      );
    }

    Future<void> pumpInsights(
      WidgetTester tester,
      List<SleepEvent> sleeps,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final stored = await SharedPreferences.getInstance();
      tester.view.physicalSize = const Size(390, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(stored),
            authStateProvider.overrideWith((ref) => Stream.value(null)),
            babiesStreamProvider.overrideWith((ref) => Stream.value([baby])),
            for (final range in InsightsRange.values)
              rangeStatsProvider(
                range,
              ).overrideWith((ref) async => dataFor(range, sleeps)),
          ],
          child: const MaterialApp(home: InsightsScreen()),
        ),
      );
      await tester.pumpAndSettle();
    }

    final weekOfSleep = [
      for (var d = 2; d < 6; d++) ...[
        SleepEvent(
          id: 'n$d',
          start: midnight
              .subtract(Duration(days: d))
              .add(const Duration(hours: 20)),
          end: midnight
              .subtract(Duration(days: d - 1))
              .add(const Duration(hours: 6)),
        ),
        SleepEvent(
          id: 'p$d',
          start: midnight
              .subtract(Duration(days: d))
              .add(const Duration(hours: 13)),
          end: midnight
              .subtract(Duration(days: d))
              .add(const Duration(hours: 14)),
        ),
      ],
    ];

    testWidgets('with sleep: a sleep chart in place of the stand-in', (
      tester,
    ) async {
      await pumpInsights(tester, weekOfSleep);
      // The overview's figures.
      expect(find.text('Sleep / day'), findsOneWidget);
      expect(find.text('Longest sleep'), findsOneWidget);
      expect(find.text('Best night'), findsNothing);
      // The sleep tab's charts.
      await tester.tap(find.byKey(const ValueKey('topic-sleep')));
      await tester.pumpAndSettle();
      expect(find.text('Sleep per day'), findsOneWidget);
      // And under it, when in the day they slept (phase 3).
      expect(find.byKey(const ValueKey('sleep-pattern')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('topic-feeds')));
      await tester.pumpAndSettle();
      expect(find.text('Longest night stretch'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('without sleep: just as it was', (tester) async {
      await pumpInsights(tester, const []);
      expect(find.text('Sleep / day'), findsNothing);
      // No sleep tab; the stand-in is with the feeds it is measured from.
      expect(find.byKey(const ValueKey('topic-sleep')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('topic-feeds')));
      await tester.pumpAndSettle();
      expect(find.text('Sleep per day'), findsNothing);
      expect(find.byKey(const ValueKey('sleep-pattern')), findsNothing);
      await tester.scrollUntilVisible(
        find.text('Longest night stretch'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('Longest night stretch'), findsOneWidget);
    });

    testWidgets('the table has a sleep column, and the overview its rows', (
      tester,
    ) async {
      await pumpInsights(tester, weekOfSleep);
      await tester.tap(find.byTooltip('Table'));
      await tester.pumpAndSettle();
      final tables = find.byType(ReportTables);
      expect(
        find.descendant(of: tables, matching: find.text('Sleep')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: tables, matching: find.text('Sleep per day (avg)')),
        findsOneWidget,
      );
    });

    testWidgets('the day view draws last night on its strip', (tester) async {
      await pumpInsights(tester, [
        SleepEvent(
          id: 'n',
          start: midnight.subtract(const Duration(hours: 3)),
          end: midnight.add(const Duration(minutes: 30)),
        ),
      ]);
      await tester.tap(find.text('Day'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('strip-legend-sleep')),
        // Before half past midnight there is less of it, but some.
        findsOneWidget,
      );
    });
  });

  group('the timeline', () {
    testWidgets("has the day's sleep, last night's morning included", (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final stored = await SharedPreferences.getInstance();
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      // Yesterday, reached the way a caregiver would, so the day under test
      // is whole whatever time this runs.
      final today = DateTime.now();
      final yesterday = DateTime(today.year, today.month, today.day - 1);
      final lastNight = SleepEvent(
        id: 'n',
        start: yesterday.subtract(const Duration(hours: 4)),
        end: yesterday.add(const Duration(hours: 6)),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(stored),
            authStateProvider.overrideWith((ref) => Stream.value(null)),
            babiesStreamProvider.overrideWith(
              (ref) => Stream.value([
                Baby(
                  id: 'baby1',
                  name: 'Ada',
                  birthDate: DateTime(2026, 2, 1),
                  ownerUid: 'alice',
                  members: const {'alice': CaregiverRole.owner},
                ),
              ]),
            ),
            sleepsAroundDayProvider.overrideWith(
              (ref) => Stream.value([lastNight]),
            ),
          ],
          child: const MaterialApp(home: TimelineScreen()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Previous day'));
      await tester.pumpAndSettle();

      // The six hours after midnight are this day's; the four before are
      // the day before's.
      expect(find.text('Sleep'), findsWidgets);
      expect(find.text('6h'), findsOneWidget);
      // And the sleep itself is a row on the evening it began, not today.
      expect(find.byKey(const ValueKey('sleep_n')), findsNothing);
    });
  });
}
