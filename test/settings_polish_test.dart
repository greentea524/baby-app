import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:baby_app/core/app_info.dart';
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

  Future<ProviderContainer> pump(
    WidgetTester tester, {
    int? typicalGap,
    User? user,
  }) async {
    SharedPreferences.setMockInitialValues({'reminder_mode': 'fixedInterval'});
    final stored = await SharedPreferences.getInstance();
    tester.view.physicalSize = const Size(390, 3700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(stored),
          authStateProvider.overrideWith((ref) => Stream.value(user)),
          hasAccountPrefsProvider.overrideWithValue(false),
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

  testWidgets('Home layout switches between list and tiles, and back', (
    tester,
  ) async {
    final container = await pump(tester);
    expect(container.read(homeStyleProvider), HomeStyle.list);
    final picker = find.byKey(const ValueKey('home-style'));
    await tester.tap(find.descendant(of: picker, matching: find.text('Tiles')));
    await tester.pumpAndSettle();
    expect(container.read(homeStyleProvider), HomeStyle.tiles);
    await tester.tap(find.descendant(of: picker, matching: find.text('List')));
    await tester.pumpAndSettle();
    expect(container.read(homeStyleProvider), HomeStyle.list);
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

  testWidgets('shows signed-in caregiver name and email above Sign out (#57)', (
    tester,
  ) async {
    await pump(
      tester,
      user: _FakeUser(displayName: 'Alice Care', email: 'alice@example.com'),
    );

    final identity = find.byKey(const ValueKey('settings-account'));
    // Below the fold, and the list only builds what is near the screen.
    await tester.scrollUntilVisible(
      find.text('Sign out'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(identity, findsOneWidget);
    expect(find.text('Alice Care'), findsOneWidget);
    expect(find.text('alice@example.com'), findsOneWidget);
    expect(
      tester.getTopLeft(identity).dy,
      lessThan(tester.getTopLeft(find.text('Sign out')).dy),
    );
  });

  testWidgets('offers feedback and support entry in Settings (#57)', (
    tester,
  ) async {
    String? copied;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String?;
          }
          return null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null),
    );

    await pump(tester);
    final support = find.byKey(const ValueKey('settings-support'));
    expect(support, findsOneWidget);
    expect(find.text('Send feedback / Support'), findsOneWidget);
    expect(find.text(supportEmail), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('settings-support-copy')));
    await tester.pumpAndSettle();
    expect(copied, supportEmail);
    expect(find.text('Support email copied'), findsOneWidget);
  });
}

class _FakeUser implements User {
  _FakeUser({this.displayName, this.email});

  @override
  final String? displayName;

  @override
  final String? email;

  @override
  String get uid => 'alice';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
