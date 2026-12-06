import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:baby_app/core/auth/auth_providers.dart';
import 'package:baby_app/core/theme/theme_mode_provider.dart';
import 'package:baby_app/data/models/baby.dart';
import 'package:baby_app/data/models/feeding_event.dart';
import 'package:baby_app/data/models/pumping_event.dart';
import 'package:baby_app/data/models/sleep_event.dart';
import 'package:baby_app/data/repositories/repository_providers.dart';
import 'package:baby_app/features/activity/activity_filter.dart';
import 'package:baby_app/features/activity/activity_tile.dart';
import 'package:baby_app/features/home/home_screen.dart';
import 'package:baby_app/features/home/home_status_card.dart';

/// Home, tidied further: one unit in a headline, the sleep button on the
/// label's line, and the list's kind filter as one link in its header.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final now = DateTime(2026, 12, 5, 12);
  final baby = Baby(
    id: 'baby1',
    name: 'Ada',
    birthDate: DateTime(2026, 2, 1),
    ownerUid: 'alice',
    members: const {'alice': CaregiverRole.owner},
  );
  final bottle = FeedingEvent(
    id: 'f',
    type: FeedingType.bottle,
    startTime: now.subtract(const Duration(hours: 1)),
    amountMl: 150,
  );
  final pump = PumpingEvent(
    id: 'p',
    time: now.subtract(const Duration(hours: 2)),
    amountMl: 90,
  );

  Future<void> pumpHome(
    WidgetTester tester, {
    List<FeedingEvent> feeds = const [],
    List<PumpingEvent> pumps = const [],
    List<SleepEvent> sleeps = const [],
    Map<String, Object> prefs = const {},
    Size size = const Size(390, 1600),
  }) async {
    await tester.pumpWidget(const SizedBox());
    SharedPreferences.setMockInitialValues(prefs);
    final stored = await SharedPreferences.getInstance();
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(stored),
          authStateProvider.overrideWith((ref) => Stream.value(null)),
          babiesStreamProvider.overrideWith((ref) => Stream.value([baby])),
          recentFeedingsProvider.overrideWith((ref) => Stream.value(feeds)),
          recentPumpingProvider.overrideWith((ref) => Stream.value(pumps)),
          recentSleepsProvider.overrideWith((ref) => Stream.value(sleeps)),
        ],
        child: MaterialApp(home: HomeScreen(now: now)),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder onCard(Finder f) =>
      find.descendant(of: find.byType(HomeStatusCard), matching: f);

  group('a headline', () {
    testWidgets('gives a bottle in millilitres alone, with US units', (
      tester,
    ) async {
      await pumpHome(tester, feeds: [bottle], prefs: {'unit_system': 'us'});
      expect(onCard(find.text('Bottle · 150 ml')), findsOneWidget);
      // The ounces are still on Home, in today's total.
      expect(
        onCard(find.textContaining(RegExp('fl.oz'), findRichText: true)),
        findsWidgets,
      );
    });

    testWidgets('gives a pump session in millilitres alone', (tester) async {
      await pumpHome(tester, pumps: [pump], prefs: {'unit_system': 'us'});
      expect(onCard(find.textContaining('90 ml')), findsWidgets);
      expect(
        find.descendant(
          of: find.byType(HomeStatusCard),
          matching: find.byWidgetPredicate(
            (w) =>
                w is Text &&
                (w.data ?? '').contains('90 ml') &&
                (w.data ?? '').contains('oz'),
          ),
        ),
        findsNothing,
      );
    });
  });

  group('the sleep button', () {
    final nap = SleepEvent(
      id: 's',
      start: now.subtract(const Duration(hours: 2)),
      end: now.subtract(const Duration(hours: 1)),
    );

    testWidgets('sits on the label line, not on a line of its own', (
      tester,
    ) async {
      await pumpHome(tester, sleeps: [nap]);
      final label = tester.getRect(onCard(find.text('SLEEP')));
      final button = tester.getRect(
        find.byKey(const ValueKey('sleep-start-now')),
      );
      expect(button.left, greaterThan(label.right));
      expect((button.center.dy - label.center.dy).abs(), lessThan(4));
    });

    testWidgets('while asleep too', (tester) async {
      await pumpHome(
        tester,
        sleeps: [
          SleepEvent(id: 'a', start: now.subtract(const Duration(minutes: 30))),
        ],
      );
      final label = tester.getRect(onCard(find.text('SLEEP')));
      final button = tester.getRect(
        find.byKey(const ValueKey('sleep-woke-now')),
      );
      expect((button.center.dy - label.center.dy).abs(), lessThan(4));
    });

    testWidgets('fits a small phone at 200% text', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final stored = await SharedPreferences.getInstance();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(stored),
            authStateProvider.overrideWith((ref) => Stream.value(null)),
            babiesStreamProvider.overrideWith((ref) => Stream.value([baby])),
            recentSleepsProvider.overrideWith((ref) => Stream.value([nap])),
          ],
          child: MaterialApp(
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 1600),
                textScaler: TextScaler.linear(2),
              ),
              child: Scaffold(
                body: SingleChildScrollView(child: HomeStatusCard(now: now)),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('sleep-start-now')), findsOneWidget);
    });
  });

  group('the list filter', () {
    final link = find.byKey(const ValueKey('activity-filter'));

    testWidgets('is one link in the header, not a row of chips', (
      tester,
    ) async {
      await pumpHome(tester, feeds: [bottle], pumps: [pump]);
      expect(link, findsOneWidget);
      expect(find.byType(FilterChip), findsNothing);
      expect(find.byType(ActivityFilterBar), findsNothing);
      expect(
        find.descendant(of: link, matching: find.text('Filter')),
        findsOneWidget,
      );
    });

    testWidgets('filters the list, says so, and comes back with All', (
      tester,
    ) async {
      await pumpHome(tester, feeds: [bottle], pumps: [pump]);
      final tiles = find.byType(ActivityTile);
      expect(tiles, findsNWidgets(2));

      await tester.tap(link);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('activity-filter-feeds')));
      await tester.pumpAndSettle();

      expect(tiles, findsOneWidget);
      // The link names the filter in use, so a shorter list is explained.
      expect(
        find.descendant(of: link, matching: find.text('Feeds')),
        findsOneWidget,
      );
      expect(find.byTooltip('Showing feeds only'), findsOneWidget);

      await tester.tap(link);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('activity-filter-all')));
      await tester.pumpAndSettle();
      expect(tiles, findsNWidgets(2));
      expect(
        find.descendant(of: link, matching: find.text('Filter')),
        findsOneWidget,
      );
    });

    testWidgets('offers only what the household uses', (tester) async {
      await pumpHome(tester, prefs: {'show_pumping_action': false});
      await tester.tap(link);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('activity-filter-feeds')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('activity-filter-pumps')), findsNothing);
    });

    testWidgets('fits the header at every text size', (tester) async {
      for (final scale in [1.0, 1.3, 2.0]) {
        await tester.pumpWidget(const SizedBox());
        SharedPreferences.setMockInitialValues({});
        final stored = await SharedPreferences.getInstance();
        tester.view.physicalSize = const Size(360, 4000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPreferencesProvider.overrideWithValue(stored),
              authStateProvider.overrideWith((ref) => Stream.value(null)),
              babiesStreamProvider.overrideWith((ref) => Stream.value([baby])),
            ],
            child: MaterialApp(
              home: Builder(
                builder: (context) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(textScaler: TextScaler.linear(scale)),
                  child: HomeScreen(now: now),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'at $scale');
        expect(link, findsOneWidget);
      }
    });
  });
}
