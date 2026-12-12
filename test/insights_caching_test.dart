import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:baby_app/core/auth/auth_providers.dart';
import 'package:baby_app/data/models/diaper_event.dart';
import 'package:baby_app/data/models/feeding_event.dart';
import 'package:baby_app/data/models/pumping_event.dart';
import 'package:baby_app/data/models/sleep_event.dart';
import 'package:baby_app/data/repositories/diaper_repository.dart';
import 'package:baby_app/data/repositories/feeding_repository.dart';
import 'package:baby_app/data/repositories/pumping_repository.dart';
import 'package:baby_app/data/repositories/repository_providers.dart';
import 'package:baby_app/data/repositories/sleep_repository.dart';
import 'package:baby_app/features/insights/insights_providers.dart';

void main() {
  group('mergeRangeEvents', () {
    final start = DateTime(2026, 6, 1);
    final end = DateTime(2026, 6, 11);

    FeedingEvent feed(String id, DateTime t, {double ml = 100}) => FeedingEvent(
      id: id,
      type: FeedingType.bottle,
      startTime: t,
      amountMl: ml,
    );

    test(
      'uses recent stream directly when collection fits under recentLimit',
      () {
        final t1 = DateTime(2026, 6, 5, 10);
        final t2 = DateTime(2026, 6, 8, 12);
        final outOfRange = DateTime(2026, 5, 20, 9);

        final merged = mergeRangeEvents<FeedingEvent>(
          baseline: [feed('deleted', t1), feed('stale', t2)],
          recent: [feed('f2', t2), feed('old', outOfRange)],
          start: start,
          end: end,
          timeOf: (e) => e.startTime,
          recentLimit: 50,
        );

        expect(merged.map((e) => e.id).toList(), ['f2']);
      },
    );

    test('overlays recent edits/deletions onto baseline without duplicates '
        'once recentLimit is reached', () {
      final oldestRecent = DateTime(2026, 6, 6, 8);
      final newer = DateTime(2026, 6, 9, 10);
      final olderThanRecent = DateTime(2026, 6, 2, 10);

      final baseline = [
        feed('old1', olderThanRecent, ml: 90),
        // Same id edited to newer time in recent -> old baseline copy dropped.
        feed('edited', DateTime(2026, 6, 1, 9), ml: 80),
        // Deleted inside recent range -> dropped because >= oldestRecent.
        feed('removed', DateTime(2026, 6, 7, 12), ml: 110),
        // At >= oldestRecent, replaced by recent's updated ml.
        feed('f50', oldestRecent, ml: 100),
      ];
      final recent = [
        feed('edited', newer, ml: 150),
        feed('f50', oldestRecent, ml: 125),
      ];

      final merged = mergeRangeEvents<FeedingEvent>(
        baseline: baseline,
        recent: recent,
        start: start,
        end: end,
        timeOf: (e) => e.startTime,
        recentLimit: 2,
      );

      expect(merged.map((e) => e.id).toList(), ['old1', 'f50', 'edited']);
      expect(merged[1].amountMl, 125);
      expect(merged[2].amountMl, 150);
    });
  });

  group('Insights caching (#84)', () {
    test('shares a single baseline across ranges and weeklySummary without '
        're-fetching Firestore on new logs', () async {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day, 12);

      final oldFeed = FeedingEvent(
        id: 'old-feed',
        type: FeedingType.bottle,
        startTime: today.subtract(const Duration(days: 20)),
        amountMl: 100,
      );
      final initialRecentFeeds = [
        for (var i = 0; i < 50; i++)
          FeedingEvent(
            id: 'r$i',
            type: FeedingType.bottle,
            startTime: today.subtract(Duration(minutes: i * 10)),
            amountMl: 120,
          ),
      ];

      final feedCtrl = StreamController<List<FeedingEvent>>.broadcast();
      addTearDown(feedCtrl.close);
      final diaperCtrl = StreamController<List<DiaperEvent>>.broadcast();
      addTearDown(diaperCtrl.close);

      final feedRepo = _CountingFeeds([oldFeed, ...initialRecentFeeds]);
      final diaperRepo = _CountingDiapers(const []);
      final pumpRepo = _CountingPumps(const []);
      final sleepRepo = _CountingSleeps(const []);

      final container = ProviderContainer(
        overrides: [
          authStateProvider.overrideWith((ref) => Stream.value(null)),
          feedingRepositoryProvider.overrideWithValue(feedRepo),
          diaperRepositoryProvider.overrideWithValue(diaperRepo),
          pumpingRepositoryProvider.overrideWithValue(pumpRepo),
          sleepRepositoryProvider.overrideWithValue(sleepRepo),
          recentFeedingsProvider.overrideWith((ref) => feedCtrl.stream),
          recentDiapersProvider.overrideWith((ref) => diaperCtrl.stream),
          recentPumpingProvider.overrideWith((ref) => Stream.value(const [])),
          recentSleepsProvider.overrideWith((ref) => Stream.value(const [])),
          recentStaysProvider.overrideWith((ref) => Stream.value(const [])),
        ],
      );
      addTearDown(container.dispose);

      // Keep the live streams active just like Home's IndexedStack does.
      final feedSub = container.listen(recentFeedingsProvider, (_, _) {});
      final diaperSub = container.listen(recentDiapersProvider, (_, _) {});
      final pumpSub = container.listen(recentPumpingProvider, (_, _) {});
      final sleepSub = container.listen(recentSleepsProvider, (_, _) {});
      addTearDown(feedSub.close);
      addTearDown(diaperSub.close);
      addTearDown(pumpSub.close);
      addTearDown(sleepSub.close);

      feedCtrl.add(initialRecentFeeds);
      diaperCtrl.add(const []);
      await Future<void>.delayed(Duration.zero);

      final week = await container.read(
        rangeStatsProvider(InsightsRange.week).future,
      );
      final month = await container.read(
        rangeStatsProvider(InsightsRange.month).future,
      );
      final day = await container.read(
        rangeStatsProvider(InsightsRange.day).future,
      );
      final weekly = await container.read(weeklySummaryProvider.future);

      expect(week, isNotNull);
      expect(month!.feedings.any((f) => f.id == 'old-feed'), isTrue);
      expect(day, isNotNull);
      expect(weekly, isNotNull);

      // Only 1 fetchRange on feedings (50 items); 0 on diapers/pumps/sleeps
      // because each live stream already holds < 50 items.
      expect(feedRepo.fetchCalls, 1);
      expect(diaperRepo.fetchCalls, 0);
      expect(pumpRepo.fetchCalls, 0);
      expect(sleepRepo.fetchCalls, 0);

      // Logging a new feed & diaper updates Insights in memory with 0 reads.
      final newFeed = FeedingEvent(
        id: 'new-today',
        type: FeedingType.bottle,
        startTime: today.add(const Duration(minutes: 5)),
        amountMl: 140,
      );
      feedCtrl.add([newFeed, ...initialRecentFeeds.take(49)]);
      diaperCtrl.add([
        DiaperEvent(
          id: 'd-new',
          type: DiaperType.wet,
          time: today.add(const Duration(minutes: 6)),
        ),
      ]);
      await Future<void>.delayed(Duration.zero);

      final updatedDay = await container.read(
        rangeStatsProvider(InsightsRange.day).future,
      );
      expect(updatedDay!.feedings.any((f) => f.id == 'new-today'), isTrue);
      expect(updatedDay.diapers.map((d) => d.id), ['d-new']);
      expect(feedRepo.fetchCalls, 1);
      expect(diaperRepo.fetchCalls, 0);

      // Explicit invalidation refreshes the baseline from Firestore.
      container.invalidate(insightsHistoryProvider);
      await container.read(rangeStatsProvider(InsightsRange.week).future);
      expect(feedRepo.fetchCalls, 2);
    });
  });
}

class _CountingFeeds extends FeedingRepository {
  _CountingFeeds(this.items) : super(_NoFirestore(), 'baby1', 'u1');

  final List<FeedingEvent> items;
  int fetchCalls = 0;

  @override
  Future<List<FeedingEvent>> fetchRange(DateTime start, DateTime end) async {
    fetchCalls++;
    return [
      for (final f in items)
        if (!f.startTime.isBefore(start) && f.startTime.isBefore(end)) f,
    ];
  }
}

class _CountingDiapers extends DiaperRepository {
  _CountingDiapers(this.items) : super(_NoFirestore(), 'baby1', 'u1');

  final List<DiaperEvent> items;
  int fetchCalls = 0;

  @override
  Future<List<DiaperEvent>> fetchRange(DateTime start, DateTime end) async {
    fetchCalls++;
    return [
      for (final d in items)
        if (!d.time.isBefore(start) && d.time.isBefore(end)) d,
    ];
  }
}

class _CountingPumps extends PumpingRepository {
  _CountingPumps(this.items) : super(_NoFirestore(), 'baby1', 'u1');

  final List<PumpingEvent> items;
  int fetchCalls = 0;

  @override
  Future<List<PumpingEvent>> fetchRange(DateTime start, DateTime end) async {
    fetchCalls++;
    return items;
  }
}

class _CountingSleeps extends SleepRepository {
  _CountingSleeps(this.items) : super(_NoFirestore(), 'baby1', 'u1');

  final List<SleepEvent> items;
  int fetchCalls = 0;

  @override
  Future<List<SleepEvent>> fetchRange(DateTime start, DateTime end) async {
    fetchCalls++;
    return items;
  }
}

class _NoFirestore implements FirebaseFirestore {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}
