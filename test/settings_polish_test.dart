import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:baby_app/core/auth/auth_providers.dart';
import 'package:baby_app/core/theme/theme_mode_provider.dart';
import 'package:baby_app/data/models/baby.dart';
import 'package:baby_app/data/repositories/repository_providers.dart';
import 'package:baby_app/features/notifications/push_service.dart';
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

  Future<ProviderContainer> pump(
    WidgetTester tester, {
    int? typicalGap,
    bool? remindersLive,
  }) async {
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
          if (remindersLive != null)
            remindersLiveProvider.overrideWithValue(remindersLive),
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
      tester.getTopLeft(find.textContaining('Reminds you a fixed gap')).dx,
      reminder,
    );
  });

  testWidgets('colour swatches are 48 to tap', (tester) async {
    await pump(tester);
    final swatch = find.descendant(
      of: find.ancestor(
        of: find.text('Colour'),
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

  group('background reminders', () {
    testWidgets('wait, greyed out, until the server is sending them', (
      tester,
    ) async {
      await pump(tester);
      expect(find.byKey(const ValueKey('reminders-pending')), findsOneWidget);
      expect(find.text('Quiet hours'), findsNothing);
    });

    testWidgets('and appear by themselves once it is', (tester) async {
      await pump(tester, remindersLive: true);
      expect(find.byKey(const ValueKey('reminders-pending')), findsNothing);
      expect(
        find.widgetWithText(SwitchListTile, 'Background reminders'),
        findsOneWidget,
      );
      expect(find.text('Quiet hours'), findsOneWidget);
    });

    test('count as running for an hour after the last run', () {
      final now = DateTime(2026, 12, 4, 12);
      expect(remindersRunning(null, now), isFalse);
      expect(
        remindersRunning(now.subtract(const Duration(minutes: 15)), now),
        isTrue,
      );
      expect(
        remindersRunning(now.subtract(const Duration(minutes: 61)), now),
        isFalse,
      );
    });
  });
}
