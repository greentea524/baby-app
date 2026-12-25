import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:baby_app/core/auth/auth_providers.dart';
import 'package:baby_app/core/theme/theme_mode_provider.dart';
import 'package:baby_app/data/models/baby.dart';
import 'package:baby_app/data/repositories/repository_providers.dart';
import 'package:baby_app/features/appointments/appointments_screen.dart';
import 'package:baby_app/features/common/sync_notice.dart';
import 'package:baby_app/features/growth/growth_screen.dart';
import 'package:baby_app/features/home/home_screen.dart';
import 'package:baby_app/features/insights/insights_providers.dart';
import 'package:baby_app/features/insights/insights_screen.dart';

/// Friendly retryable error states and Home offline/pending sync notice (#58).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final baby = Baby(
    id: 'baby1',
    name: 'Ada',
    birthDate: DateTime(2026, 5, 1),
    ownerUid: 'alice',
    members: const {'alice': CaregiverRole.owner},
  );

  test('combineSyncStatuses aggregates nulls, cache, and pending writes', () {
    expect(combineSyncStatuses([null, null]), isNull);
    expect(
      combineSyncStatuses([
        null,
        (fromCache: false, pending: false),
        (fromCache: false, pending: false),
      ]),
      (fromCache: false, pending: false),
    );
    expect(
      combineSyncStatuses([
        (fromCache: false, pending: false),
        (fromCache: true, pending: false),
      ]),
      (fromCache: true, pending: false),
    );
    expect(
      combineSyncStatuses([
        (fromCache: true, pending: false),
        (fromCache: false, pending: true),
      ]),
      (fromCache: true, pending: true),
    );
  });

  testWidgets('Home error hides raw exception and recovers on Try again', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final stored = await SharedPreferences.getInstance();
    var attempts = 0;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(stored),
          authStateProvider.overrideWith((ref) => Stream.value(null)),
          babiesStreamProvider.overrideWith((ref) {
            attempts++;
            if (attempts == 1) {
              return Stream.error(
                StateError('cloud_firestore/unavailable raw'),
              );
            }
            return Stream.value([baby]);
          }),
          recentFeedingsProvider.overrideWith((ref) => Stream.value(const [])),
          recentDiapersProvider.overrideWith((ref) => Stream.value(const [])),
          recentPumpingProvider.overrideWith((ref) => Stream.value(const [])),
          recentMedsProvider.overrideWith((ref) => Stream.value(const [])),
          recentSleepsProvider.overrideWith((ref) => Stream.value(const [])),
          recentChecksProvider.overrideWith((ref) => Stream.value(const [])),
          recentStaysProvider.overrideWith((ref) => Stream.value(const [])),
          fridgeBottlesProvider.overrideWith((ref) => Stream.value(const [])),
          appointmentsProvider.overrideWith((ref) => Stream.value(const [])),
        ],
        child: const MaterialApp(home: HomeScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('cloud_firestore/unavailable'), findsNothing);
    expect(find.text('Could not load your baby right now.'), findsOneWidget);

    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();

    expect(attempts, 2);
    expect(find.text('Ada'), findsOneWidget);
  });

  testWidgets('Insights error hides raw text and retries on Try again', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final stored = await SharedPreferences.getInstance();
    var attempts = 0;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(stored),
          authStateProvider.overrideWith((ref) => Stream.value(null)),
          babiesStreamProvider.overrideWith((ref) => Stream.value([baby])),
          for (final r in InsightsRange.values)
            rangeStatsProvider(r).overrideWith((ref) {
              attempts++;
              return Future<InsightsData?>.error(StateError('raw-insights'));
            }),
        ],
        child: const MaterialApp(home: InsightsScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('raw-insights'), findsNothing);
    expect(find.text('Could not load trends right now.'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(attempts, greaterThanOrEqualTo(2));
  });

  testWidgets('Growth error hides raw text and retries on Try again', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final stored = await SharedPreferences.getInstance();
    var attempts = 0;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(stored),
          authStateProvider.overrideWith((ref) => Stream.value(null)),
          babiesStreamProvider.overrideWith((ref) => Stream.value([baby])),
          growthMeasurementsProvider.overrideWith((ref) {
            attempts++;
            return Stream.error(StateError('raw-growth'));
          }),
        ],
        child: const MaterialApp(home: GrowthScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('raw-growth'), findsNothing);
    expect(find.text('Could not load measurements right now.'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(attempts, 2);
  });

  testWidgets('Visits error hides raw text and retries on Try again', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final stored = await SharedPreferences.getInstance();
    var attempts = 0;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(stored),
          authStateProvider.overrideWith((ref) => Stream.value(null)),
          babiesStreamProvider.overrideWith((ref) => Stream.value([baby])),
          appointmentsProvider.overrideWith((ref) {
            attempts++;
            return Stream.error(StateError('raw-visits'));
          }),
        ],
        child: const MaterialApp(home: AppointmentsScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('raw-visits'), findsNothing);
    expect(find.text('Could not load visits right now.'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(attempts, 2);
  });

  group('Home sync notice', () {
    Future<void> pumpHome(
      WidgetTester tester, {
      required SyncStatus? sync,
      Size size = const Size(390, 844),
      double textScale = 1.0,
    }) async {
      SharedPreferences.setMockInitialValues({});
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
            recentFeedingsProvider.overrideWith(
              (ref) => Stream.value(const []),
            ),
            recentDiapersProvider.overrideWith((ref) => Stream.value(const [])),
            recentPumpingProvider.overrideWith((ref) => Stream.value(const [])),
            recentMedsProvider.overrideWith((ref) => Stream.value(const [])),
            recentSleepsProvider.overrideWith((ref) => Stream.value(const [])),
            recentChecksProvider.overrideWith((ref) => Stream.value(const [])),
            recentStaysProvider.overrideWith((ref) => Stream.value(const [])),
            fridgeBottlesProvider.overrideWith((ref) => Stream.value(const [])),
            appointmentsProvider.overrideWith((ref) => Stream.value(const [])),
            homeSyncProvider.overrideWithValue(sync),
          ],
          child: MaterialApp(
            home: Builder(
              builder: (context) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(textScale)),
                child: const HomeScreen(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('is hidden when online and synced', (tester) async {
      await pumpHome(tester, sync: (fromCache: false, pending: false));
      expect(find.textContaining('Offline'), findsNothing);
      expect(find.textContaining('Saving offline'), findsNothing);
    });

    testWidgets('shows subtle notice when offline from cache', (tester) async {
      await pumpHome(tester, sync: (fromCache: true, pending: false));
      expect(find.text('Offline — showing saved entries.'), findsOneWidget);
    });

    testWidgets('shows pending upload notice at 320px and 200% text', (
      tester,
    ) async {
      await pumpHome(
        tester,
        sync: (fromCache: true, pending: true),
        size: const Size(320, 640),
        textScale: 2.0,
      );
      expect(tester.takeException(), isNull);
      expect(
        find.text('Saving offline — other devices will sync once back online.'),
        findsOneWidget,
      );
    });
  });
}
