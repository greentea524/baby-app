import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:baby_app/core/auth/auth_providers.dart';
import 'package:baby_app/core/theme/theme_mode_provider.dart';
import 'package:baby_app/data/models/activity_entry.dart';
import 'package:baby_app/data/models/baby.dart';
import 'package:baby_app/data/models/care_stay.dart';
import 'package:baby_app/data/models/daily_check.dart';
import 'package:baby_app/data/models/diaper_event.dart';
import 'package:baby_app/data/models/feeding_event.dart';
import 'package:baby_app/data/models/medication_event.dart';
import 'package:baby_app/data/models/milk_kind.dart';
import 'package:baby_app/data/models/pumping_event.dart';
import 'package:baby_app/data/models/sleep_event.dart';
import 'package:baby_app/data/repositories/repository_providers.dart';
import 'package:baby_app/features/timeline/timeline_screen.dart';
import 'package:baby_app/features/timeline/timeline_search.dart';

void main() {
  group('searchActivities', () {
    final t1 = DateTime(2026, 6, 8, 9, 0);
    final t2 = DateTime(2026, 6, 9, 14, 0);
    final t3 = DateTime(2026, 6, 10, 11, 30);

    final checklist = [
      const ChecklistItem(
        id: 'vit-d',
        label: 'Vitamin D drops',
        icon: ChecklistIcon.vitamin,
      ),
    ];

    final entries = <ActivityEntry>[
      FeedingEntry(
        FeedingEvent(
          id: 'f1',
          type: FeedingType.solids,
          startTime: t1,
          notes: 'Mashed banana, oatmeal',
        ),
      ),
      FeedingEntry(
        FeedingEvent(
          id: 'f2',
          type: FeedingType.bottle,
          startTime: t2,
          amountMl: 120,
          milk: MilkKind.formula,
          notes: 'took slowly',
        ),
      ),
      MedicationEntry(
        MedicationEvent(
          id: 'm1',
          time: t3,
          name: 'Tylenol',
          dose: 2.5,
          unit: DoseUnit.ml,
          notes: 'After low fever',
        ),
      ),
      DiaperEntry(
        DiaperEvent(
          id: 'd1',
          type: DiaperType.both,
          time: t2,
          poopSize: PoopSize.large,
          notes: 'Teething week',
        ),
      ),
      PumpingEntry(
        PumpingEvent(
          id: 'p1',
          time: t1,
          durationMinutes: 15,
          amountMl: 90,
          notes: 'Freezer bag 4',
        ),
      ),
      SleepEntry(
        SleepEvent(
          id: 's1',
          start: t2,
          end: t2.add(const Duration(minutes: 45)),
          notes: 'Fell asleep in stroller',
        ),
      ),
      CheckEntry(
        DailyCheck(id: 'c1', itemId: 'vit-d', time: t1, label: 'Old name'),
      ),
      StayEntry(
        CareStay(
          id: 'st1',
          droppedAt: t1,
          pickedUpAt: t2,
          carer: 'Grandma Rosa',
          intervalMinutes: 180,
        ),
      ),
    ];

    test('returns empty for blank query', () {
      expect(searchActivities(entries, ''), isEmpty);
      expect(searchActivities(entries, '   \n '), isEmpty);
    });

    test('matches notes, solid foods, meds, checks, stays, and titles', () {
      expect(searchActivities(entries, 'banana').map(entryIdentity), [
        'feeding:f1',
      ]);
      expect(searchActivities(entries, 'tylenol fever').map(entryIdentity), [
        'med:m1',
      ]);
      expect(searchActivities(entries, 'TEETHING').map(entryIdentity), [
        'diaper:d1',
      ]);
      expect(searchActivities(entries, 'freezer').map(entryIdentity), [
        'pumping:p1',
      ]);
      expect(searchActivities(entries, 'stroller').map(entryIdentity), [
        'sleep:s1',
      ]);
      expect(
        searchActivities(
          entries,
          'vitamin',
          checklist: checklist,
        ).map(entryIdentity),
        ['check:c1'],
      );
      expect(searchActivities(entries, 'rosa').map(entryIdentity), [
        'stay:st1:in',
      ]);
    });

    test(
      'deduplicates overlapping day/recent entries and sorts newest first',
      () {
        final duplicateAndUnsorted = [
          entries[0], // f1 @ t1
          entries[1], // f2 @ t2
          entries[2], // m1 @ t3
          // Duplicate f1 from another stream.
          FeedingEntry(
            FeedingEvent(
              id: 'f1',
              type: FeedingType.solids,
              startTime: t1,
              notes: 'Mashed banana, oatmeal',
            ),
          ),
        ];

        final results = searchActivities(duplicateAndUnsorted, 'e');
        // f1 ('Mashed', 'oatmeal'), f2 ('Bottle'), m1 ('Tylenol', 'fever')
        expect(results.map(entryIdentity).toList(), [
          'med:m1',
          'feeding:f2',
          'feeding:f1',
        ]);
      },
    );
  });

  group('TimelineScreen search UI', () {
    Future<ProviderContainer> pumpTimeline(
      WidgetTester tester, {
      required DateTime today,
      List<FeedingEvent> dayFeeds = const [],
      List<FeedingEvent> recentFeeds = const [],
      List<MedicationEvent> recentMeds = const [],
      List<DiaperEvent> recentDiapers = const [],
      Size size = const Size(390, 844),
      double textScale = 1.0,
    }) async {
      SharedPreferences.setMockInitialValues({'unit_system': 'metric'});
      final prefs = await SharedPreferences.getInstance();
      final baby = Baby(
        id: 'b1',
        name: 'Leo',
        birthDate: DateTime(2025, 12, 1),
        ownerUid: 'u1',
        members: const {'u1': CaregiverRole.owner},
      );

      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          authStateProvider.overrideWith((ref) => Stream.value(null)),
          babiesStreamProvider.overrideWith((ref) => Stream.value([baby])),
          selectedDayProvider.overrideWith(() => _FixedDayNotifier(today)),
          feedingsForDayProvider.overrideWith((ref) {
            final day = ref.watch(selectedDayProvider);
            final matching = [
              for (final f in [...dayFeeds, ...recentFeeds])
                if (f.startTime.year == day.year &&
                    f.startTime.month == day.month &&
                    f.startTime.day == day.day)
                  f,
            ];
            return Stream.value(matching);
          }),
          diapersForDayProvider.overrideWith((ref) => Stream.value(const [])),
          pumpingForDayProvider.overrideWith((ref) => Stream.value(const [])),
          medsForDayProvider.overrideWith((ref) => Stream.value(const [])),
          checksForDayProvider.overrideWith((ref) => Stream.value(const [])),
          sleepsAroundDayProvider.overrideWith((ref) => Stream.value(const [])),
          recentFeedingsProvider.overrideWith(
            (ref) => Stream.value(recentFeeds),
          ),
          recentMedsProvider.overrideWith((ref) => Stream.value(recentMeds)),
          recentDiapersProvider.overrideWith(
            (ref) => Stream.value(recentDiapers),
          ),
          recentPumpingProvider.overrideWith((ref) => Stream.value(const [])),
          recentSleepsProvider.overrideWith((ref) => Stream.value(const [])),
          recentChecksProvider.overrideWith((ref) => Stream.value(const [])),
          recentStaysProvider.overrideWith((ref) => Stream.value(const [])),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
            child: const MaterialApp(home: TimelineScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return container;
    }

    testWidgets(
      'search is collapsed by default, filters history across days, edits on tap, '
      'and jumps to day on button tap',
      (tester) async {
        final now = DateTime.now();
        final today = DateTime(now.year, now.month, now.day, 10, 0);
        final threeDaysAgo = today.subtract(const Duration(days: 3));

        final container = await pumpTimeline(
          tester,
          today: today,
          recentFeeds: [
            FeedingEvent(
              id: 'solids-old',
              type: FeedingType.solids,
              startTime: threeDaysAgo,
              notes: 'Roasted sweet potato',
            ),
            FeedingEvent(
              id: 'bottle-today',
              type: FeedingType.bottle,
              startTime: today,
              amountMl: 120,
            ),
          ],
          recentMeds: [
            MedicationEvent(
              id: 'med-old',
              time: threeDaysAgo.add(const Duration(hours: 2)),
              name: 'Ibuprofen',
              dose: 2.5,
              unit: DoseUnit.ml,
              notes: 'Before bedtime',
            ),
          ],
        );

        // Closed by default: no search text field shown.
        expect(
          find.byKey(const ValueKey('timeline-search-field')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('timeline-search-button')),
          findsOneWidget,
        );

        // Open search and query older solid food.
        await tester.tap(find.byKey(const ValueKey('timeline-search-button')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('timeline-search-field')),
          findsOneWidget,
        );

        await tester.enterText(
          find.byKey(const ValueKey('timeline-search-field')),
          'sweet potato',
        );
        await tester.pumpAndSettle();
        expect(find.text('1 result'), findsOneWidget);
        expect(find.textContaining('Roasted sweet potato'), findsOneWidget);

        // Tapping the result opens the Solids quick-log edit sheet.
        await tester.tap(find.textContaining('Roasted sweet potato'));
        await tester.pumpAndSettle();
        expect(
          find.widgetWithText(FilledButton, 'Save changes'),
          findsOneWidget,
        );
        expect(find.text('Roasted sweet potato'), findsWidgets);

        // Dismiss sheet.
        Navigator.of(
          tester.element(find.widgetWithText(FilledButton, 'Save changes')),
        ).pop();
        await tester.pumpAndSettle();

        // Jump straight to the entry's day.
        await tester.tap(find.byKey(const ValueKey('jump-feeding:solids-old')));
        await tester.pumpAndSettle();

        final selected = container.read(selectedDayProvider);
        expect(selected.year, threeDaysAgo.year);
        expect(selected.month, threeDaysAgo.month);
        expect(selected.day, threeDaysAgo.day);
        // Search collapses once jumped, revealing that day's Timeline.
        expect(
          find.byKey(const ValueKey('timeline-search-field')),
          findsNothing,
        );
        expect(find.textContaining('Roasted sweet potato'), findsOneWidget);

        // Also reopen search and search for medicine, then close via back arrow.
        await tester.tap(find.byKey(const ValueKey('timeline-search-button')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('timeline-search-field')),
          'ibuprofen',
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('Ibuprofen'), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('timeline-search-clear')));
        await tester.pumpAndSettle();
        expect(find.text('Search history'), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('timeline-search-close')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('timeline-search-field')),
          findsNothing,
        );
      },
    );

    testWidgets('search chrome and results do not overflow at 320x640 @ 2.0x', (
      tester,
    ) async {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day, 10, 0);
      final yesterday = today.subtract(const Duration(days: 1));

      await pumpTimeline(
        tester,
        today: yesterday, // shows 'Today' button + 3 icons in AppBar!
        size: const Size(320, 640),
        textScale: 2.0,
        recentFeeds: [
          FeedingEvent(
            id: 'f-long',
            type: FeedingType.solids,
            startTime: yesterday,
            notes: 'Mashed avocado and sweet potato puree',
          ),
        ],
      );

      expect(tester.takeException(), isNull);

      await tester.tap(find.byKey(const ValueKey('timeline-search-button')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('timeline-search-field')),
        'avocado',
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('Mashed avocado'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}

class _FixedDayNotifier extends SelectedDayNotifier {
  _FixedDayNotifier(this._initial);

  final DateTime _initial;

  @override
  DateTime build() => _initial;
}
