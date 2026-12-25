import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:baby_app/core/auth/auth_providers.dart';
import 'package:baby_app/core/theme/theme_mode_provider.dart';
import 'package:baby_app/data/models/baby.dart';
import 'package:baby_app/data/models/feeding_event.dart';
import 'package:baby_app/data/models/pumping_event.dart';
import 'package:baby_app/data/repositories/feeding_repository.dart';
import 'package:baby_app/data/repositories/pumping_repository.dart';
import 'package:baby_app/data/repositories/repository_providers.dart';
import 'package:baby_app/features/feeding/feeding_quick_log.dart';
import 'package:baby_app/features/home/home_status_card.dart';
import 'package:baby_app/features/home/nursery_screen.dart';
import 'package:baby_app/features/pumping/pumping_quick_log.dart';

/// Live nursing/pumping timers on Home & Nursery and in-sheet feed mode switch
/// (#69, #70).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final now = DateTime(2026, 7, 1, 10, 30);
  final baby = Baby(
    id: 'baby1',
    name: 'Ada',
    birthDate: DateTime(2026, 5, 1),
    ownerUid: 'alice',
    members: const {'alice': CaregiverRole.owner},
  );

  Future<
    ({_RecordingFeeds feeds, _RecordingPumps pumps, SharedPreferences prefs})
  >
  pumpHost(
    WidgetTester tester, {
    required Widget child,
    Map<String, Object> prefs = const {},
    Size size = const Size(390, 900),
    double textScale = 1.0,
    List<FeedingEvent> feedHistory = const [],
    List<PumpingEvent> pumpHistory = const [],
  }) async {
    SharedPreferences.setMockInitialValues({'unit_system': 'metric', ...prefs});
    final stored = await SharedPreferences.getInstance();
    final feeds = _RecordingFeeds();
    final pumps = _RecordingPumps();
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(stored),
          authStateProvider.overrideWith((ref) => Stream.value(null)),
          currentBabyProvider.overrideWithValue(baby),
          feedingRepositoryProvider.overrideWithValue(feeds),
          pumpingRepositoryProvider.overrideWithValue(pumps),
          recentFeedingsProvider.overrideWith(
            (ref) => Stream.value(feedHistory),
          ),
          recentDiapersProvider.overrideWith((ref) => Stream.value(const [])),
          recentPumpingProvider.overrideWith(
            (ref) => Stream.value(pumpHistory),
          ),
          recentSleepsProvider.overrideWith((ref) => Stream.value(const [])),
          recentStaysProvider.overrideWith((ref) => Stream.value(const [])),
          recentMedsProvider.overrideWith((ref) => Stream.value(const [])),
          fridgeBottlesProvider.overrideWith((ref) => Stream.value(const [])),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(textScale)),
              child: Scaffold(body: child),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return (feeds: feeds, pumps: pumps, prefs: stored);
  }

  group('Feed mode switch (#69)', () {
    testWidgets(
      'bottle shortcut includes mode switch to reach Breast or Solids',
      (tester) async {
        await pumpHost(
          tester,
          size: const Size(320, 640),
          textScale: 2.0,
          child: Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  showFeedingQuickLog(context, type: FeedingType.bottle),
              child: const Text('open'),
            ),
          ),
        );

        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byKey(const ValueKey('feed-mode-switch')), findsOneWidget);

        await tester.tap(find.text('Breast'));
        await tester.pumpAndSettle();
        expect(find.text('Breastfeeding'), findsOneWidget);

        await tester.tap(find.text('Solids'));
        await tester.pumpAndSettle();
        expect(
          find.widgetWithText(TextField, 'Food (e.g. banana, rice cereal)'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'hidden when editing an existing feed or finishing a fridge bottle',
      (tester) async {
        final existing = FeedingEvent(
          id: 'f1',
          type: FeedingType.bottle,
          startTime: now.subtract(const Duration(hours: 1)),
          amountMl: 120,
        );
        await pumpHost(
          tester,
          child: Builder(
            builder: (context) => Column(
              children: [
                TextButton(
                  onPressed: () =>
                      showFeedingQuickLog(context, existing: existing),
                  child: const Text('edit'),
                ),
                TextButton(
                  onPressed: () => showFeedingQuickLog(
                    context,
                    draft: BottleDraft(
                      amountMl: 90,
                      source: 'From fridge',
                      onSaved: () {},
                    ),
                  ),
                  child: const Text('draft'),
                ),
              ],
            ),
          ),
        );

        await tester.tap(find.text('edit'));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('feed-mode-switch')), findsNothing);
        Navigator.of(tester.element(find.text('Bottle'))).pop();
        await tester.pumpAndSettle();

        await tester.tap(find.text('draft'));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('feed-mode-switch')), findsNothing);
      },
    );
  });

  group('Active nursing timer visibility (#69)', () {
    testWidgets(
      'Home shows running nursing timer and + icon opens Breastfeeding directly',
      (tester) async {
        final runningSince = now.subtract(const Duration(minutes: 12));
        await pumpHost(
          tester,
          prefs: {
            'nursing_timer': jsonEncode({
              'startedAt': runningSince.millisecondsSinceEpoch,
              'elapsedMs': 0,
              'runningSince': runningSince.millisecondsSinceEpoch,
              'side': 'right',
            }),
          },
          child: SingleChildScrollView(child: HomeStatusCard(now: now)),
        );

        expect(
          find.byKey(const ValueKey('home-nursing-timer')),
          findsOneWidget,
        );
        expect(find.text('Nursing · 12m'), findsOneWidget);

        await tester.tap(find.byTooltip('Resume nursing'));
        await tester.pumpAndSettle();
        expect(find.text('Breastfeeding'), findsOneWidget);
      },
    );

    testWidgets(
      'Nursery shows paused nursing timer pill and tapping opens it',
      (tester) async {
        final started = now.subtract(const Duration(minutes: 20));
        await pumpHost(
          tester,
          prefs: {
            'nursing_timer': jsonEncode({
              'startedAt': started.millisecondsSinceEpoch,
              'elapsedMs': const Duration(minutes: 9).inMilliseconds,
              'runningSince': null,
              'side': 'left',
            }),
          },
          feedHistory: [
            FeedingEvent(
              id: 'f1',
              type: FeedingType.bottle,
              startTime: now.subtract(const Duration(hours: 2)),
              amountMl: 120,
            ),
          ],
          child: NurseryScreen(now: now),
        );

        expect(tester.takeException(), isNull);
        final pill = find.byKey(const ValueKey('nursery-nursing-timer'));
        expect(pill, findsOneWidget);
        expect(find.text('Nursing paused · 9m'), findsOneWidget);

        await tester.tap(pill);
        await tester.pumpAndSettle();
        expect(find.text('Breastfeeding'), findsOneWidget);
        expect(find.text('09:00'), findsOneWidget);
      },
    );
  });

  group('Pumping stopwatch timer (#70)', () {
    testWidgets('persists across closing sheet and clears on save', (
      tester,
    ) async {
      final state = await pumpHost(
        tester,
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () => showPumpingQuickLog(context),
            child: const Text('open'),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start'));
      await tester.pump();

      expect(find.text('Keeps running if you close this'), findsOneWidget);
      expect(state.prefs.getString('pump_timer'), isNotNull);

      Navigator.of(tester.element(find.text('Log pumping'))).pop();
      await tester.pumpAndSettle();

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('Pause'), findsOneWidget);
      expect(find.text('Reset'), findsOneWidget);

      await tester.enterText(find.byKey(const ValueKey('pump-minutes')), '18');
      await tester.pump();
      expect(find.text('18:00'), findsOneWidget);

      final save = find.widgetWithText(FilledButton, 'Save');
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();

      expect(state.pumps.added.single.durationMinutes, 18);
      expect(state.prefs.getString('pump_timer'), isNull);
    });

    testWidgets('Home surfaces active pumping timer pill', (tester) async {
      final runningSince = now.subtract(const Duration(minutes: 7));
      final encodedTimer = jsonEncode({
        'startedAt': runningSince.millisecondsSinceEpoch,
        'elapsedMs': 0,
        'runningSince': runningSince.millisecondsSinceEpoch,
      });

      await pumpHost(
        tester,
        prefs: {'pump_timer': encodedTimer},
        child: SingleChildScrollView(child: HomeStatusCard(now: now)),
      );
      expect(find.byKey(const ValueKey('home-pump-timer')), findsOneWidget);
      expect(find.text('Pumping · 7m'), findsOneWidget);
    });

    testWidgets('Nursery surfaces active pumping timer pill and opens sheet', (
      tester,
    ) async {
      final runningSince = now.subtract(const Duration(minutes: 7));
      final encodedTimer = jsonEncode({
        'startedAt': runningSince.millisecondsSinceEpoch,
        'elapsedMs': 0,
        'runningSince': runningSince.millisecondsSinceEpoch,
      });

      await pumpHost(
        tester,
        prefs: {'pump_timer': encodedTimer},
        child: NurseryScreen(now: now),
      );
      final pill = find.byKey(const ValueKey('nursery-pump-timer'));
      expect(pill, findsOneWidget);
      expect(find.text('Pumping · 7m'), findsOneWidget);

      await tester.tap(pill);
      await tester.pumpAndSettle();
      expect(find.text('Log pumping'), findsOneWidget);
      expect(find.text('Pause'), findsOneWidget);
    });
  });
}

class _RecordingFeeds extends FeedingRepository {
  _RecordingFeeds() : super(_NoFirestore(), 'baby1', 'alice');

  final added = <FeedingEvent>[];

  @override
  ({String id, Future<void> written}) addNow(FeedingEvent event) {
    added.add(event);
    return (id: 'f1', written: Future.value());
  }
}

class _RecordingPumps extends PumpingRepository {
  _RecordingPumps() : super(_NoFirestore(), 'baby1', 'alice');

  final added = <PumpingEvent>[];

  @override
  ({String id, Future<void> written}) addNow(PumpingEvent event) {
    added.add(event);
    return (id: 'p1', written: Future.value());
  }
}

class _NoFirestore implements FirebaseFirestore {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}
