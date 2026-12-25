import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:baby_app/core/auth/auth_providers.dart';
import 'package:baby_app/core/theme/theme_mode_provider.dart';
import 'package:baby_app/data/models/sleep_event.dart';
import 'package:baby_app/features/sleep/sleep_quick_log.dart';

/// The sleep sheet: a sleep that was not timed, or one being corrected.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> openSheet(WidgetTester tester, {SleepEvent? existing}) async {
    SharedPreferences.setMockInitialValues({});
    final stored = await SharedPreferences.getInstance();
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(stored),
          authStateProvider.overrideWith((ref) => Stream.value(null)),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => showSleepSheet(context, existing: existing),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  FilledButton save(WidgetTester tester) =>
      tester.widget<FilledButton>(find.byKey(const ValueKey('sleep-save')));

  String summary(WidgetTester tester) =>
      tester.widget<Text>(find.byKey(const ValueKey('sleep-summary'))).data!;

  testWidgets('a new sleep starts as an hour that has ended', (tester) async {
    await openSheet(tester);
    expect(find.text('Log sleep'), findsOneWidget);
    expect(find.text('Fell asleep'), findsOneWidget);
    expect(find.text('Woke up'), findsOneWidget);
    expect(summary(tester), endsWith('1h'));
    expect(save(tester).onPressed, isNotNull);
    // Nothing to delete yet.
    expect(find.byKey(const ValueKey('delete-entry')), findsNothing);
  });

  testWidgets('still asleep hides the wake time and counts so far', (
    tester,
  ) async {
    await openSheet(tester);
    await tester.tap(find.byKey(const ValueKey('sleep-still-asleep')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('sleep-end')), findsNothing);
    expect(summary(tester), 'Asleep for 1h so far');
    expect(save(tester).onPressed, isNotNull);
  });

  testWidgets('editing a running sleep opens on still asleep', (tester) async {
    final start = DateTime.now().subtract(const Duration(minutes: 30));
    await openSheet(
      tester,
      existing: SleepEvent(id: 's1', start: start),
    );
    expect(find.text('Edit sleep'), findsOneWidget);
    expect(find.byKey(const ValueKey('sleep-end')), findsNothing);
    final toggle = tester.widget<SwitchListTile>(
      find.byKey(const ValueKey('sleep-still-asleep')),
    );
    expect(toggle.value, isTrue);
    expect(find.byKey(const ValueKey('delete-entry')), findsOneWidget);

    // Turning it off is saying they woke: now, unless told otherwise.
    await tester.tap(find.byKey(const ValueKey('sleep-still-asleep')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('sleep-end')), findsOneWidget);
    expect(summary(tester), contains('30m'));
    expect(save(tester).onPressed, isNotNull);
  });

  testWidgets('a waking before the falling asleep cannot be saved', (
    tester,
  ) async {
    // Stored that way by an older client, or a clock gone wrong: the sheet
    // has to say what is wrong rather than save it.
    final now = DateTime.now();
    await openSheet(
      tester,
      existing: SleepEvent(
        id: 's1',
        start: now.subtract(const Duration(hours: 1)),
        end: now.subtract(const Duration(hours: 2)),
      ),
    );
    expect(summary(tester), 'Woke up has to be after fell asleep.');
    expect(save(tester).onPressed, isNull);
  });
}
