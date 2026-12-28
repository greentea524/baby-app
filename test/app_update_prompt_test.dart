import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:baby_app/core/theme/theme_mode_provider.dart';
import 'package:baby_app/features/common/app_update_prompt.dart';

/// The "new version ready" prompt (#34). Mounted in MaterialApp's builder,
/// as the app does, so it is above every route.
void main() {
  late void Function() fire;
  late int applied;
  late DateTime now;
  late SharedPreferences prefs;

  const ask = 'A new version of the app is ready';
  const inSettings = ValueKey('app-update-now');

  setUp(() async {
    applied = 0;
    now = DateTime(2026, 12, 28, 15);
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  /// [reloaded]: how long ago this device last switched to a new version.
  Future<void> pumpApp(
    WidgetTester tester, {
    bool alreadyWaiting = false,
    Duration? reloaded,
  }) async {
    if (reloaded != null) {
      await prefs.setInt(
        'app_update_reloaded_at',
        now.subtract(reloaded).millisecondsSinceEpoch,
      );
    }
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          appUpdatePlatformProvider.overrideWithValue(
            AppUpdatePlatform(
              onReady: (ready) {
                fire = ready;
                if (alreadyWaiting) ready();
              },
              apply: () => applied++,
              now: () => now,
            ),
          ),
        ],
        child: MaterialApp(
          builder: (context, child) => AppUpdatePrompt(child: child!),
          home: const Scaffold(
            body: Column(children: [Text('Home'), AppUpdateButton()]),
          ),
        ),
      ),
    );
  }

  testWidgets('says nothing until a new version is waiting', (tester) async {
    await pumpApp(tester);
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('offers a reload once one is', (tester) async {
    await pumpApp(tester);
    fire();
    await tester.pumpAndSettle();
    expect(find.text('A new version of the app is ready'), findsOneWidget);

    await tester.tap(find.text('Reload'));
    await tester.pumpAndSettle();
    expect(applied, 1);
  });

  testWidgets('even into an app sitting idle, drawing nothing', (tester) async {
    // The browser says so between frames. Waiting for the next frame
    // without asking for one waited forever: nothing was on screen.
    await pumpApp(tester);
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse);
    fire();
    expect(tester.binding.hasScheduledFrame, isTrue);
  });

  testWidgets('including one that finished before the app started', (
    tester,
  ) async {
    await pumpApp(tester, alreadyWaiting: true);
    await tester.pumpAndSettle();
    expect(find.text('A new version of the app is ready'), findsOneWidget);
  });

  testWidgets('and says it once, however often it is told', (tester) async {
    await pumpApp(tester);
    fire();
    fire();
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsOneWidget);
  });

  testWidgets('and stays until it is acted on', (tester) async {
    await pumpApp(tester);
    fire();
    await tester.pumpAndSettle();
    await tester.pump(const Duration(minutes: 10));
    expect(find.byType(SnackBar), findsOneWidget);
  });

  // Both ways, because a snack bar leaves differently with a screen reader
  // supported, as it always is in a browser: at once, and the message that
  // replaces it went with it.
  for (final reader in [false, true]) {
    testWidgets('says it is on its way once Reload is tapped, with screen '
        'reader support ${reader ? 'on' : 'off'}', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          FakeAccessibilityFeatures(accessibleNavigation: reader);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      // Finding and downloading the newest takes a few seconds.
      await pumpApp(tester);
      fire();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reload'));
      await tester.pumpAndSettle();
      expect(find.text('Getting the newest version…'), findsOneWidget);
      expect(find.text(ask), findsNothing);
      expect(applied, 1);
    });
  }

  group('several versions in a row', () {
    testWidgets('the next one keeps quiet for 12 hours after a reload', (
      tester,
    ) async {
      await pumpApp(tester);
      fire();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reload'));
      await tester.pumpAndSettle();

      // The page comes back as the new version, and another is out already.
      await tester.pumpWidget(const SizedBox());
      now = now.add(const Duration(minutes: 5));
      await pumpApp(tester, alreadyWaiting: true);
      await tester.pumpAndSettle();
      expect(find.text(ask), findsNothing);

      // Left open until the time is up, it asks then.
      now = now.add(const Duration(hours: 11, minutes: 54));
      await tester.pump(const Duration(hours: 11, minutes: 54));
      await tester.pumpAndSettle();
      expect(find.text(ask), findsNothing);
      now = now.add(const Duration(minutes: 1));
      await tester.pump(const Duration(minutes: 1));
      await tester.pumpAndSettle();
      expect(find.text(ask), findsOneWidget);
    });

    testWidgets('Settings offers it meanwhile', (tester) async {
      await pumpApp(tester, reloaded: const Duration(hours: 1));
      await tester.pumpAndSettle();
      expect(find.byKey(inSettings), findsNothing);
      fire();
      await tester.pumpAndSettle();
      expect(find.text(ask), findsNothing);

      await tester.tap(find.byKey(inSettings));
      await tester.pumpAndSettle();
      expect(applied, 1);
      expect(
        prefs.getInt('app_update_reloaded_at'),
        now.millisecondsSinceEpoch,
      );
    });

    testWidgets('it asks on coming back to the app after that', (tester) async {
      // A phone stops a background app's timers.
      await pumpApp(
        tester,
        alreadyWaiting: true,
        reloaded: const Duration(hours: 1),
      );
      await tester.pumpAndSettle();
      for (final s in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(s);
      }
      await tester.pumpAndSettle();
      expect(find.text(ask), findsNothing);

      now = now.add(const Duration(hours: 12));
      for (final s in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(s);
      }
      await tester.pumpAndSettle();
      expect(find.text(ask), findsOneWidget);
    });

    testWidgets('and it asks at once when the clock has been put back', (
      tester,
    ) async {
      await pumpApp(
        tester,
        alreadyWaiting: true,
        reloaded: const Duration(days: -30),
      );
      await tester.pumpAndSettle();
      expect(find.text(ask), findsOneWidget);
    });
  });
}
