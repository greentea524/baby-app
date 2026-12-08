import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:baby_app/core/auth/auth_providers.dart';
import 'package:baby_app/core/theme/theme_mode_provider.dart';
import 'package:baby_app/data/models/baby.dart';
import 'package:baby_app/data/repositories/repository_providers.dart';
import 'package:baby_app/features/home/home_prefs.dart';
import 'package:baby_app/features/reminders/feed_prediction.dart';
import 'package:baby_app/features/reminders/reminder_providers.dart';
import 'package:baby_app/features/settings/settings_screen.dart';
import 'package:baby_app/features/timeline/timeline_format.dart';

/// Settings, grouped and tidied (#47).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final baby = Baby(
    id: 'baby1',
    name: 'Ada',
    birthDate: DateTime(2026, 2, 1),
    ownerUid: 'alice',
    members: const {'alice': CaregiverRole.owner},
  );

  Future<ProviderContainer> pump(WidgetTester tester, {int? typicalGap}) async {
    SharedPreferences.setMockInitialValues({'reminder_mode': 'fixedInterval'});
    final stored = await SharedPreferences.getInstance();
    tester.view.physicalSize = const Size(390, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(stored),
          authStateProvider.overrideWith((ref) => Stream.value(null)),
          babiesStreamProvider.overrideWith((ref) => Stream.value([baby])),
          if (typicalGap != null)
            feedRhythmProvider.overrideWithValue(
              FeedRhythm(typicalGapMinutes: typicalGap, samples: 6),
            ),
        ],
        child: const MaterialApp(home: SettingsScreen()),
      ),
    );
    await tester.pumpAndSettle();
    return ProviderScope.containerOf(
      tester.element(find.byType(SettingsScreen)),
    );
  }

  testWidgets('is grouped under headers, in order', (tester) async {
    await pump(tester);
    final tops = [
      for (final h in [
        'Appearance',
        'Home & logging',
        'Reminders',
        'Household & data',
      ])
        tester.getTopLeft(find.text(h)).dy,
    ];
    expect(tops, orderedEquals([...tops]..sort()));
  });

  testWidgets('sub-settings line up with the rows around them', (tester) async {
    await pump(tester);
    final interval = tester.getTopLeft(find.text('Interval')).dx;
    final reminder = tester.getTopLeft(find.text('Feed reminder')).dx;
    expect(interval, reminder);
    // And the note under the interval with them.
    expect(
      tester
          .getTopLeft(find.text('Top-ups and solids do not reset the timer.'))
          .dx,
      reminder,
    );
  });

  testWidgets('color swatches are 48 to tap', (tester) async {
    await pump(tester);
    final swatch = find.descendant(
      of: find.ancestor(
        of: find.text('Color'),
        matching: find.byType(ListTile),
      ),
      matching: find.byWidgetPredicate(
        (w) => w is InkWell && w.customBorder is CircleBorder,
      ),
    );
    expect(tester.getSize(swatch.first), const Size(48, 48));
  });

  group('a drifted rhythm', () {
    testWidgets('offers its interval in one tap', (tester) async {
      // Set to 3 hr (the default); they have been going 3 hr 40.
      final container = await pump(tester, typicalGap: 220);
      final button = find.byKey(const ValueKey('apply-rhythm'));
      expect(find.text('Set to 3 hr 30 min'), findsOneWidget);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(container.read(reminderSettingsProvider).intervalMinutes, 210);
      // Now it matches, so the offer goes.
      expect(button, findsNothing);
    });

    testWidgets('but not when the nearest is already set', (tester) async {
      await pump(tester, typicalGap: 140);
      expect(find.byKey(const ValueKey('apply-rhythm')), findsOneWidget);
      await pump(tester, typicalGap: 190);
      expect(find.byKey(const ValueKey('apply-rhythm')), findsNothing);
    });
  });

  test('nearest interval on offer', () {
    expect(nearestFeedInterval(100), 90);
    expect(nearestFeedInterval(220), 210);
    expect(nearestFeedInterval(500), 360);
  });

  test('dates are spelled, not numbered', () {
    expect(TimelineFormat.fullDate(DateTime(2026, 11, 25)), 'Nov 25, 2026');
  });

  testWidgets(
    'feed reminder uses a switch that reveals interval and highlight',
    (tester) async {
      await pump(tester);
      expect(find.text('Fixed'), findsNothing);
      expect(
        find.ancestor(
          of: find.text('Feed reminder'),
          matching: find.byType(SwitchListTile),
        ),
        findsOneWidget,
      );
      expect(find.text('Interval'), findsOneWidget);
      expect(find.text('Time after the last full feed'), findsOneWidget);
      expect(find.text('Due-soon highlight'), findsOneWidget);

      await tester.tap(find.text('Feed reminder'));
      await tester.pumpAndSettle();
      expect(find.text('Interval'), findsNothing);
      expect(find.text('Due-soon highlight'), findsNothing);

      await tester.tap(find.text('Feed reminder'));
      await tester.pumpAndSettle();
      expect(find.text('Interval'), findsOneWidget);
      expect(find.text('Due-soon highlight'), findsOneWidget);
    },
  );

  testWidgets('due-soon highlight offers trimmed choices', (tester) async {
    await pump(tester);
    final dropdown = find.descendant(
      of: find.ancestor(
        of: find.text('Due-soon highlight'),
        matching: find.byType(ListTile),
      ),
      matching: find.byType(DropdownButton<int>),
    );
    expect(dropdown, findsOneWidget);
    final widget = tester.widget<DropdownButton<int>>(dropdown);
    expect(widget.items?.map((i) => i.value).toList(), [0, 15, 30, 60]);
  });

  testWidgets('settings clarity, organization, and declutter (#60, #61)', (
    tester,
  ) async {
    await pump(tester);

    // Units moved under Home & logging.
    final homeHeader = tester.getTopLeft(find.text('Home & logging')).dy;
    final units = tester.getTopLeft(find.text('Units')).dy;
    final remindersHeader = tester.getTopLeft(find.text('Reminders')).dy;
    expect(units, greaterThan(homeHeader));
    expect(units, lessThan(remindersHeader));

    // Renamed toggles; removed Home layout & Medication switches.
    expect(find.text('Skip feed type chooser'), findsOneWidget);
    expect(find.text('Fridge bottle tracker'), findsOneWidget);
    expect(find.text('Home layout'), findsNothing);
    expect(find.text('Medication'), findsNothing);

    // Sign out sits above Delete data or account with neutral styling.
    final signOutDy = tester.getTopLeft(find.text('Sign out')).dy;
    final deleteDy = tester.getTopLeft(find.text('Delete data or account')).dy;
    expect(signOutDy, lessThan(deleteDy));

    final context = tester.element(find.text('Sign out'));
    final signOutText = tester.widget<Text>(find.text('Sign out'));
    expect(
      signOutText.style?.color,
      isNot(Theme.of(context).colorScheme.error),
    );
  });

  testWidgets('drop-off switch sits under Home & logging and toggles (#53)', (
    tester,
  ) async {
    final container = await pump(tester);

    final dropOffToggle = find.byKey(const ValueKey('show-drop-off'));
    expect(dropOffToggle, findsOneWidget);
    expect(
      tester.getTopLeft(dropOffToggle).dy,
      greaterThan(tester.getTopLeft(find.text('Home & logging')).dy),
    );
    expect(
      tester.getTopLeft(dropOffToggle).dy,
      lessThan(tester.getTopLeft(find.text('Reminders')).dy),
    );
    expect(container.read(showDropOffProvider), isTrue);

    await tester.tap(dropOffToggle);
    await tester.pumpAndSettle();

    expect(container.read(showDropOffProvider), isFalse);
    expect(
      find.text('Hidden from Home — existing drop-offs are kept'),
      findsOneWidget,
    );
  });
}
