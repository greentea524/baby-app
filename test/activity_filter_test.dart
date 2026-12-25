import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;

import 'package:baby_app/data/models/baby.dart';
import 'package:baby_app/data/models/daily_check.dart';
import 'package:baby_app/data/models/medication_event.dart';
import 'package:baby_app/data/repositories/repository_providers.dart';
import 'package:baby_app/features/activity/activity_filter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:baby_app/core/theme/theme_mode_provider.dart';

void main() {
  group('ActivityFilterBar', () {
    /// Pumping on and medicine shown unless said otherwise, so every chip
    /// is offered.
    Future<List<Override>> settings({
      bool pumping = true,
      bool medicine = true,
      List<MedicationEvent> doses = const [],
    }) async {
      SharedPreferences.setMockInitialValues({'show_pumping_action': pumping});
      final prefs = await SharedPreferences.getInstance();
      final effectiveDoses = doses.isNotEmpty
          ? doses
          : medicine
          ? [
              MedicationEvent(
                id: 'm-active',
                name: 'Tylenol',
                time: DateTime.now().subtract(const Duration(hours: 1)),
              ),
            ]
          : const <MedicationEvent>[];
      return [
        sharedPreferencesProvider.overrideWithValue(prefs),
        recentMedsProvider.overrideWith((ref) => Stream.value(effectiveDoses)),
      ];
    }

    Future<ProviderContainer> pumpBar(
      WidgetTester tester, {
      List<ChecklistItem> checklist = const [],
      bool pumping = true,
      bool medicine = true,
      List<MedicationEvent> doses = const [],
    }) async {
      final overrides = await settings(
        pumping: pumping,
        medicine: medicine,
        doses: doses,
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...overrides,
            currentBabyProvider.overrideWithValue(
              Baby(
                id: 'b',
                name: 'Ada',
                birthDate: DateTime(2026, 7, 1),
                ownerUid: 'a',
                members: const {'a': CaregiverRole.owner},
                checklist: checklist,
              ),
            ),
          ],
          child: const MaterialApp(home: Scaffold(body: ActivityFilterBar())),
        ),
      );
      await tester.pump();
      return ProviderScope.containerOf(
        tester.element(find.byType(ActivityFilterBar)),
      );
    }

    testWidgets('offers the checklist only to a household that keeps one', (
      tester,
    ) async {
      await pumpBar(tester);
      expect(find.text('Checklist'), findsNothing);

      await pumpBar(tester, checklist: [checklistPresets.first]);
      await tester.scrollUntilVisible(
        find.text('Checklist'),
        100,
        scrollable: find.byType(Scrollable),
      );
      expect(find.text('Checklist'), findsOneWidget);
    });

    testWidgets('tapping a chip selects that filter', (tester) async {
      final container = await pumpBar(tester);
      await tester.tap(find.text('Diapers'));
      await tester.pump();
      expect(container.read(activityFilterProvider), ActivityFilter.diapers);
    });

    testWidgets('re-tapping the active chip clears back to All', (
      tester,
    ) async {
      final container = await pumpBar(tester);
      await tester.tap(find.text('Feeds'));
      await tester.pump();
      expect(container.read(activityFilterProvider), ActivityFilter.feeds);

      await tester.tap(find.text('Feeds'));
      await tester.pump();
      expect(container.read(activityFilterProvider), ActivityFilter.all);
    });

    testWidgets('no Pumping chip with pumping turned off (#45)', (
      tester,
    ) async {
      await pumpBar(tester, pumping: false);
      expect(find.text('Pumping'), findsNothing);
      expect(find.text('Medicine'), findsOneWidget);
    });

    testWidgets('no Medicine chip for a household not giving any', (
      tester,
    ) async {
      await pumpBar(tester, medicine: false);
      expect(find.text('Medicine'), findsNothing);
    });

    testWidgets('a dose this week brings Medicine back, as on Home', (
      tester,
    ) async {
      await pumpBar(
        tester,
        medicine: false,
        doses: [
          MedicationEvent(
            id: 'm1',
            name: 'Vitamin D',
            time: DateTime.now().subtract(const Duration(hours: 2)),
          ),
        ],
      );
      await tester.pump();
      expect(find.text('Medicine'), findsOneWidget);
    });

    testWidgets('a hidden chip still shows while it is the one in use', (
      tester,
    ) async {
      final container = await pumpBar(tester, pumping: false);
      expect(find.text('Pumping'), findsNothing);
      container
          .read(activityFilterProvider.notifier)
          .select(ActivityFilter.pumps);
      await tester.pump();
      expect(find.text('Pumping'), findsOneWidget);
    });
  });
}
