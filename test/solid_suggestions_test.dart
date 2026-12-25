import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:baby_app/core/auth/auth_providers.dart';
import 'package:baby_app/core/theme/theme_mode_provider.dart';
import 'package:baby_app/data/models/feeding_event.dart';
import 'package:baby_app/data/repositories/feeding_repository.dart';
import 'package:baby_app/data/repositories/repository_providers.dart';
import 'package:baby_app/features/feeding/feeding_quick_log.dart';
import 'package:baby_app/features/feeding/solid_suggestions.dart';

void main() {
  group('recentSolidFoods', () {
    test('ignores non-solids feeds and blank notes', () {
      final now = DateTime(2026, 6, 10, 12);
      final foods = recentSolidFoods([
        FeedingEvent(
          id: 'b1',
          type: FeedingType.bottle,
          startTime: now,
          amountMl: 120,
          notes: 'warmed milk',
        ),
        FeedingEvent(
          id: 'n1',
          type: FeedingType.breast,
          startTime: now,
          notes: 'sleepy',
        ),
        FeedingEvent(
          id: 's1',
          type: FeedingType.solids,
          startTime: now,
          notes: '   ,  ',
        ),
        FeedingEvent(id: 's2', type: FeedingType.solids, startTime: now),
      ]);

      expect(foods, isEmpty);
    });

    test('splits comma and newline notes, dedupes case-insensitively, '
        'keeps latest casing, and ranks by frequency then recency', () {
      final t1 = DateTime(2026, 6, 1, 9);
      final t2 = DateTime(2026, 6, 2, 9);
      final t3 = DateTime(2026, 6, 3, 9);
      final t4 = DateTime(2026, 6, 4, 9);

      // Deliberately unsorted input and duplicate token in one entry.
      final foods = recentSolidFoods([
        FeedingEvent(
          id: 's2',
          type: FeedingType.solids,
          startTime: t2,
          notes: 'banana\n rice   cereal ',
        ),
        FeedingEvent(
          id: 's4',
          type: FeedingType.solids,
          startTime: t4,
          notes: 'Avocado',
        ),
        FeedingEvent(
          id: 's1',
          type: FeedingType.solids,
          startTime: t1,
          notes: 'Oatmeal, Oatmeal, Pear',
        ),
        FeedingEvent(
          id: 's3',
          type: FeedingType.solids,
          startTime: t3,
          notes: 'Banana, oatmeal',
        ),
      ]);

      // Banana (2, latest t3), oatmeal (2, latest t3 — t3==t3, Banana first in s3),
      // Wait: Banana & oatmeal both count 2 and latest t3; Avocado count 1 @ t4 beats rice cereal @ t2 & Pear @ t1.
      expect(foods.take(2), containsAll(['Banana', 'oatmeal']));
      expect(foods.skip(2).toList(), ['Avocado', 'rice cereal', 'Pear']);
      // Capitalization comes from t3 ('Banana', 'oatmeal'), not t2 ('banana') or t1 ('Oatmeal').
      expect(foods, contains('Banana'));
      expect(foods, contains('oatmeal'));
      expect(foods, isNot(contains('banana')));
      expect(foods, isNot(contains('Oatmeal')));
    });

    test('caps at max entries', () {
      final now = DateTime(2026, 6, 10, 12);
      final feedings = [
        for (var i = 0; i < 12; i++)
          FeedingEvent(
            id: 's$i',
            type: FeedingType.solids,
            startTime: now.add(Duration(minutes: i)),
            notes: 'food$i',
          ),
      ];

      expect(recentSolidFoods(feedings), hasLength(8));
      expect(recentSolidFoods(feedings, max: 3), ['food11', 'food10', 'food9']);
      expect(recentSolidFoods(feedings, max: 0), isEmpty);
    });
  });

  group('Solids quick-log chips', () {
    Future<_RecordingFeeds> pumpSolidsSheet(
      WidgetTester tester,
      List<FeedingEvent> recent,
    ) async {
      SharedPreferences.setMockInitialValues({'unit_system': 'metric'});
      final prefs = await SharedPreferences.getInstance();
      final feeds = _RecordingFeeds();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            authStateProvider.overrideWith((ref) => Stream.value(null)),
            feedingRepositoryProvider.overrideWithValue(feeds),
            recentFeedingsProvider.overrideWith((ref) => Stream.value(recent)),
          ],
          child: MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed: () =>
                        showFeedingQuickLog(context, type: FeedingType.solids),
                    child: const Text('Open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      return feeds;
    }

    testWidgets(
      'appends tapped chip after typed text, toggles off, and saves',
      (tester) async {
        final now = DateTime(2026, 6, 10, 12);
        final feeds = await pumpSolidsSheet(tester, [
          FeedingEvent(
            id: 's1',
            type: FeedingType.solids,
            startTime: now.subtract(const Duration(hours: 6)),
            notes: 'Banana, Avocado',
          ),
          FeedingEvent(
            id: 's2',
            type: FeedingType.solids,
            startTime: now.subtract(const Duration(days: 1)),
            notes: 'banana',
          ),
        ]);

        expect(find.widgetWithText(FilterChip, 'Banana'), findsOneWidget);
        expect(find.widgetWithText(FilterChip, 'Avocado'), findsOneWidget);

        await tester.enterText(find.byType(TextField), 'oatmeal');
        await tester.tap(find.widgetWithText(FilterChip, 'Banana'));
        await tester.pump();
        expect(
          tester.widget<TextField>(find.byType(TextField)).controller!.text,
          'oatmeal, Banana',
        );
        expect(
          tester
              .widget<FilterChip>(find.widgetWithText(FilterChip, 'Banana'))
              .selected,
          isTrue,
        );

        // Tapping again removes only the chip without wiping typed text.
        await tester.tap(find.widgetWithText(FilterChip, 'Banana'));
        await tester.pump();
        expect(
          tester.widget<TextField>(find.byType(TextField)).controller!.text,
          'oatmeal',
        );

        await tester.tap(find.widgetWithText(FilterChip, 'Avocado'));
        await tester.pump();
        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await tester.pumpAndSettle();

        expect(feeds.added, hasLength(1));
        expect(feeds.added.single.type, FeedingType.solids);
        expect(feeds.added.single.notes, 'oatmeal, Avocado');
      },
    );

    testWidgets('omits chips when no solid history exists', (tester) async {
      await pumpSolidsSheet(tester, [
        FeedingEvent(
          id: 'b1',
          type: FeedingType.bottle,
          startTime: DateTime(2026, 6, 10, 12),
          amountMl: 120,
          notes: 'expressed milk',
        ),
      ]);

      expect(find.byType(FilterChip), findsNothing);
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

class _NoFirestore implements FirebaseFirestore {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}
