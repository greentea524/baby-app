import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:baby_app/core/auth/auth_providers.dart';
import 'package:baby_app/core/theme/theme_mode_provider.dart';
import 'package:baby_app/data/models/baby.dart';
import 'package:baby_app/data/models/care_stay.dart';
import 'package:baby_app/data/models/feeding_event.dart';
import 'package:baby_app/data/models/fridge_bottle.dart';
import 'package:baby_app/data/models/pumping_event.dart';
import 'package:baby_app/data/models/sleep_event.dart';
import 'package:baby_app/data/repositories/repository_providers.dart';
import 'package:baby_app/features/home/home_prefs.dart';
import 'package:baby_app/features/home/home_screen.dart';
import 'package:baby_app/features/home/home_status_card.dart';
import 'package:baby_app/features/home/nursery_screen.dart';
import 'package:baby_app/features/insights/sleep_pattern_chart.dart';
import 'package:baby_app/features/reminders/feed_prediction.dart';
import 'package:baby_app/features/settings/settings_screen.dart';
import 'package:baby_app/features/sleep/feed_hold.dart';
import 'package:baby_app/features/sleep/wake_window.dart';
import 'package:baby_app/features/sleep/wake_window_info.dart';

/// Sleep, phase 3: wake windows, feeds that wait for a sleep, the sleep
/// button in nursery mode, and the day-by-day sleep chart.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Midday, so nap-or-night never depends on when this runs.
  final now = DateTime(2026, 12, 5, 12);
  DateTime ago(int minutes) => now.subtract(Duration(minutes: minutes));

  group('wake windows by age', () {
    final birth = DateTime(2026, 6, 1);
    WakeWindow? at(int days) =>
        WakeWindow.forAge(birth, birth.add(Duration(days: days)));

    test('a newborn manages under an hour', () {
      expect(
        at(10),
        const WakeWindow(Duration(minutes: 35), Duration(minutes: 60)),
      );
    });

    test('lengthen through the first year', () {
      expect(at(100)!.shortest, const Duration(minutes: 75));
      expect(at(180)!.shortest, const Duration(hours: 2));
      expect(at(400)!.longest, const Duration(hours: 4));
      expect(at(600)!.longest, const Duration(hours: 6));
    });

    test('the brackets change on the day', () {
      expect(at(27)!.longest, const Duration(minutes: 60));
      expect(at(28)!.longest, const Duration(minutes: 90));
    });

    test('none from two years, nor for a birth date ahead', () {
      expect(at(730), isNull);
      expect(
        WakeWindow.forAge(DateTime(2027, 1, 1), DateTime(2026, 12, 5)),
        isNull,
      );
    });
  });

  group('the explanation, in a line', () {
    Baby born(DateTime birthDate) => Baby(
      id: 'b',
      name: 'Ada',
      birthDate: birthDate,
      ownerUid: 'alice',
      members: const {'alice': CaregiverRole.owner},
    );

    test("gives the baby's own range", () {
      expect(
        wakeWindowSummary(born(DateTime(2026, 8, 5)), now),
        'At Ada’s age, usually awake 1h 15m to 2h',
      );
      expect(
        wakeWindowSummary(born(DateTime(2026, 12, 1)), now),
        'At Ada’s age, usually awake 35m to 1h',
      );
    });

    test('says so where there is none to give', () {
      expect(
        wakeWindowSummary(born(DateTime(2024, 12, 5)), now),
        'Not shown from two years old',
      );
      expect(wakeWindowSummary(null, now), isNot(contains('null')));
    });
  });

  group('where a waking stands', () {
    const window = WakeWindow(Duration(hours: 2), Duration(hours: 3));

    WakeState? since(int minutes) =>
        WakeState.of(awakeSince: ago(minutes), window: window, now: now);

    test('early, open, then past', () {
      expect(since(60)!.phase, WakePhase.early);
      expect(since(60)!.opens, ago(60).add(const Duration(hours: 2)));
      expect(since(120)!.phase, WakePhase.open);
      expect(since(179)!.phase, WakePhase.open);
      expect(since(180)!.phase, WakePhase.past);
    });

    test('gone quiet once it is likelier a nap went unlogged', () {
      expect(since(180 + 120), isNotNull);
      expect(since(180 + 121), isNull);
    });

    test('nothing without a window', () {
      expect(WakeState.of(awakeSince: ago(60), window: null, now: now), isNull);
    });

    test('colours as a diaper does: amber, red, then purple', () {
      DueState? colour(int minutes) => sleepDueState(since(minutes), now: now);
      expect(colour(119), DueState.upcoming);
      expect(colour(120), DueState.soon);
      expect(colour(179), DueState.soon);
      expect(colour(180), DueState.overdue);
      expect(colour(239), DueState.overdue);
      expect(colour(240), DueState.late);
      expect(colour(300), DueState.late);
      // Likelier a nap nobody logged by now.
      expect(colour(301), isNull);
    });

    test('no colour while the baby is with someone else', () {
      final stay = CareStay(
        id: 's',
        droppedAt: ago(300),
        carer: 'Nana',
        intervalMinutes: 180,
      );
      expect(sleepDueState(since(200), now: now, stay: stay), isNull);
    });
  });

  group('a feed waiting on a sleep', () {
    final asleep = SleepEvent(id: 's', start: ago(60));

    test('only past due, asleep, and asked for', () {
      bool held(DueState s, SleepEvent? e, bool hold) =>
          feedHeldForSleep(s, e, hold: hold, now: now);
      expect(held(DueState.overdue, asleep, true), isTrue);
      expect(held(DueState.late, asleep, true), isTrue);
      expect(held(DueState.overdue, asleep, false), isFalse);
      expect(held(DueState.overdue, null, true), isFalse);
      expect(held(DueState.soon, asleep, true), isFalse);
    });

    test('is amber, not red or purple', () {
      expect(
        feedStateWhileAsleep(DueState.late, asleep, hold: true, now: now),
        DueState.soon,
      );
      expect(
        feedStateWhileAsleep(DueState.late, asleep, hold: false, now: now),
        DueState.late,
      );
    });

    test('never for a timer that looks forgotten', () {
      final forgotten = SleepEvent(id: 's', start: ago(15 * 60));
      expect(
        feedHeldForSleep(DueState.late, forgotten, hold: true, now: now),
        isFalse,
      );
    });
  });

  group('the day-by-day bands', () {
    final day = DateTime(2026, 12, 4);

    test('clip to the day, and say night or nap', () {
      final bands = sleepPatternBands(
        day: day,
        sleeps: [
          SleepEvent(
            id: 'n0',
            start: DateTime(2026, 12, 3, 20),
            end: DateTime(2026, 12, 4, 6),
          ),
          SleepEvent(
            id: 'p',
            start: DateTime(2026, 12, 4, 13),
            end: DateTime(2026, 12, 4, 14, 30),
          ),
          SleepEvent(
            id: 'n1',
            start: DateTime(2026, 12, 4, 20),
            end: DateTime(2026, 12, 5, 6),
          ),
        ],
        now: now,
      );
      expect(bands, [
        (from: 0.0, to: 6.0, night: true),
        (from: 13.0, to: 14.5, night: false),
        (from: 20.0, to: 24.0, night: true),
      ]);
    });

    test('a sleep still going stops at now', () {
      final bands = sleepPatternBands(
        day: now,
        sleeps: [SleepEvent(id: 'a', start: ago(30))],
        now: now,
      );
      expect(bands.single.to, 12.0);
    });
  });

  Widget harness(
    SharedPreferences stored,
    Widget child, {
    List<SleepEvent> sleeps = const [],
    List<FeedingEvent> feeds = const [],
    List<PumpingEvent> pumps = const [],
    List<FridgeBottle> bottles = const [],
    CareStay? stay,
    double textScale = 1,
  }) {
    final baby = Baby(
      id: 'baby1',
      name: 'Ada',
      // About ten months on [now]: a three-to-four-hour window.
      birthDate: DateTime(2026, 2, 1),
      ownerUid: 'alice',
      members: const {'alice': CaregiverRole.owner},
    );
    return ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(stored),
        authStateProvider.overrideWith((ref) => Stream.value(null)),
        babiesStreamProvider.overrideWith((ref) => Stream.value([baby])),
        recentSleepsProvider.overrideWith((ref) => Stream.value(sleeps)),
        recentFeedingsProvider.overrideWith((ref) => Stream.value(feeds)),
        recentPumpingProvider.overrideWith((ref) => Stream.value(pumps)),
        fridgeBottlesProvider.overrideWith((ref) => Stream.value(bottles)),
        if (stay != null) activeStayProvider.overrideWithValue(stay),
      ],
      child: MaterialApp(
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child,
          ),
        ),
      ),
    );
  }

  Future<void> pump(
    WidgetTester tester,
    Widget screen, {
    List<SleepEvent> sleeps = const [],
    List<FeedingEvent> feeds = const [],
    Map<String, Object> prefs = const {},
    Size size = const Size(390, 844),
    List<PumpingEvent> pumps = const [],
    List<FridgeBottle> bottles = const [],
    CareStay? stay,
    double textScale = 1,
  }) async {
    // A fresh scope each time: a second pump into the same one would keep
    // the preferences the first had already read.
    await tester.pumpWidget(const SizedBox());
    SharedPreferences.setMockInitialValues(prefs);
    final stored = await SharedPreferences.getInstance();
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      harness(
        stored,
        screen,
        sleeps: sleeps,
        feeds: feeds,
        pumps: pumps,
        bottles: bottles,
        stay: stay,
        textScale: textScale,
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder onCard(Finder finder) =>
      find.descendant(of: find.byType(HomeStatusCard), matching: finder);

  group('Home', () {
    final napped = [SleepEvent(id: 's', start: ago(170), end: ago(110))];

    testWidgets('after a sleep, says when the next is usually due', (
      tester,
    ) async {
      await pump(tester, HomeScreen(now: now), sleeps: napped);
      // Woke at 10:10; three to four hours at ten months.
      final chip = find.byKey(const ValueKey('wake-window'));
      expect(chip, findsOneWidget);
      expect(
        find.descendant(of: chip, matching: find.textContaining('Next sleep')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: chip,
          matching: find.textContaining('in\u00a01h\u00a010m'),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('inside the window, says it is open', (tester) async {
      await pump(
        tester,
        HomeScreen(now: now),
        sleeps: [SleepEvent(id: 's', start: ago(300), end: ago(200))],
      );
      expect(onCard(find.textContaining('Sleep window open')), findsOneWidget);
    });

    testWidgets('not while asleep, and not when switched off', (tester) async {
      await pump(
        tester,
        HomeScreen(now: now),
        sleeps: [SleepEvent(id: 's', start: ago(30))],
      );
      expect(find.byKey(const ValueKey('wake-window')), findsNothing);

      await pump(
        tester,
        HomeScreen(now: now),
        sleeps: napped,
        prefs: {'show_wake_window': false},
      );
      expect(find.byKey(const ValueKey('wake-window')), findsNothing);
    });

    for (final style in HomeStyle.values) {
      testWidgets('the card changes colour with it, as ${style.name}', (
        tester,
      ) async {
        // Three to four hours at ten months, awake for [minutes].
        Future<DueState?> after(
          int minutes, {
          CareStay? stay,
          Map<String, Object> prefs = const {},
        }) async {
          await pump(
            tester,
            HomeScreen(now: now),
            sleeps: [
              SleepEvent(id: 's', start: ago(minutes + 40), end: ago(minutes)),
            ],
            stay: stay,
            prefs: {'home_style': style.name, ...prefs},
          );
          expect(tester.takeException(), isNull);
          final states = tester
              .widgetList<AlertRowMark>(find.byType(AlertRowMark))
              .map((m) => m.state)
              .nonNulls;
          return states.isEmpty ? null : states.single;
        }

        expect(await after(170), isNull);
        expect(await after(180), DueState.soon);
        expect(await after(240), DueState.overdue);
        // The words are in the same colour as the card.
        expect(
          tester
              .widget<DueChip>(find.byKey(const ValueKey('wake-window')))
              .state,
          DueState.overdue,
        );
        expect(await after(300), DueState.late);
        expect(await after(361), isNull);

        // Nothing to go by, or nobody at home to put them down.
        expect(await after(240, prefs: {'show_wake_window': false}), isNull);
        final away = CareStay(
          id: 's',
          droppedAt: ago(300),
          carer: 'Nana',
          intervalMinutes: 180,
        );
        expect(await after(240, stay: away), isNull);
      });
    }

    testWidgets('tapping it says how it is worked out', (tester) async {
      await pump(tester, HomeScreen(now: now), sleeps: napped);
      // A button, to a screen reader, and one that says what it opens.
      expect(
        tester.getSemantics(find.bySemanticsLabel(RegExp('Next sleep'))),
        isSemantics(isButton: true, hasTapAction: true, hint: 'How this works'),
      );

      await tester.tap(find.byKey(const ValueKey('wake-window')));
      await tester.pumpAndSettle();
      final sheet = find.byKey(const ValueKey('wake-window-sheet'));
      expect(sheet, findsOneWidget);
      expect(
        find.descendant(
          of: sheet,
          matching: find.textContaining('At Ada’s age (10 months old), babies'),
        ),
        findsOneWidget,
      );
      expect(find.textContaining('awake for 3h to 4h'), findsOneWidget);
      expect(find.textContaining('not a prediction'), findsOneWidget);
      expect(find.textContaining('red when it ends'), findsOneWidget);

      await tester.tap(find.text('Got it'));
      await tester.pumpAndSettle();
      expect(sheet, findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('only the sleep line offers one', (tester) async {
      await pump(
        tester,
        HomeScreen(now: now),
        sleeps: napped,
        feeds: [
          FeedingEvent(
            id: 'f',
            type: FeedingType.bottle,
            startTime: ago(60),
            amountMl: 120,
          ),
        ],
      );
      expect(onCard(find.byIcon(Icons.info_outline)), findsOneWidget);
    });

    testWidgets('fits a small phone at double text size', (tester) async {
      await pump(
        tester,
        Scaffold(
          body: SingleChildScrollView(
            child: WakeWindowInfo(
              baby: Baby(
                id: 'b',
                name: 'Ada',
                birthDate: DateTime(2026, 7, 20),
                ownerUid: 'alice',
                members: const {'alice': CaregiverRole.owner},
              ),
              now: now,
            ),
          ),
        ),
        size: const Size(320, 640),
        textScale: 2,
      );
      expect(tester.takeException(), isNull);

      await pump(
        tester,
        HomeScreen(now: now),
        sleeps: napped,
        size: const Size(320, 640),
        textScale: 2,
      );
      expect(tester.takeException(), isNull);
    });

    final overdue = [
      FeedingEvent(
        id: 'f',
        type: FeedingType.bottle,
        startTime: ago(4 * 60),
        amountMl: 120,
      ),
    ];
    final sleeping = [SleepEvent(id: 's', start: ago(60))];

    testWidgets('a feed due while asleep turns red as usual by default', (
      tester,
    ) async {
      await pump(
        tester,
        HomeScreen(now: now),
        sleeps: sleeping,
        feeds: overdue,
      );
      expect(onCard(find.textContaining('overdue')), findsOneWidget);
      expect(onCard(find.textContaining('when they wake')), findsNothing);
    });

    testWidgets('and waits for them to wake when asked to', (tester) async {
      await pump(
        tester,
        HomeScreen(now: now),
        sleeps: sleeping,
        feeds: overdue,
        prefs: {'hold_feed_while_asleep': true},
      );
      expect(onCard(find.textContaining('when they wake')), findsOneWidget);
      expect(onCard(find.textContaining('overdue')), findsNothing);
    });

    testWidgets('and stops waiting once they are awake', (tester) async {
      await pump(
        tester,
        HomeScreen(now: now),
        sleeps: napped,
        feeds: overdue,
        prefs: {'hold_feed_while_asleep': true},
      );
      expect(onCard(find.textContaining('overdue')), findsOneWidget);
    });
  });

  group('nursery mode', () {
    const tablet = Size(834, 1194);
    const phone = Size(390, 844);

    testWidgets('has a sleep button that says what a tap will do', (
      tester,
    ) async {
      await pump(tester, NurseryScreen(now: now), size: tablet);
      expect(find.byKey(const ValueKey('nursery-sleep-start')), findsOneWidget);
      expect(find.text('Asleep'), findsOneWidget);

      await pump(
        tester,
        NurseryScreen(now: now),
        size: tablet,
        sleeps: [SleepEvent(id: 's', start: ago(40))],
      );
      expect(find.byKey(const ValueKey('nursery-sleep-end')), findsOneWidget);
      expect(find.text('Woke up'), findsOneWidget);
    });

    testWidgets('a timer left running opens the sheet instead', (tester) async {
      await pump(
        tester,
        NurseryScreen(now: now),
        size: tablet,
        sleeps: [SleepEvent(id: 's', start: ago(15 * 60))],
      );
      expect(
        find.byKey(const ValueKey('nursery-sleep-set-wake')),
        findsOneWidget,
      );
    });

    testWidgets('fits a phone, upright and on its side', (tester) async {
      for (final size in [phone, Size(phone.height, phone.width)]) {
        await pump(tester, NurseryScreen(now: now), size: size);
        expect(tester.takeException(), isNull, reason: '$size');
        expect(find.text('Asleep'), findsOneWidget, reason: '$size');
      }
    });

    testWidgets('on a phone upright with everything on, no label is cut', (
      tester,
    ) async {
      for (final scale in [1.0, 2.0]) {
        await pump(
          tester,
          NurseryScreen(now: now),
          size: phone,
          textScale: scale,
          pumps: [PumpingEvent(id: 'p', time: ago(60), amountMl: 90)],
          bottles: [
            FridgeBottle(
              id: 'q',
              filledAt: ago(300),
              amountMl: 90,
              queuedAt: ago(10),
            ),
          ],
        );
        expect(tester.takeException(), isNull, reason: 'at $scale');
        for (final label in ['Bottle', 'Diaper', 'Pump', 'Asleep']) {
          expect(find.text(label), findsOneWidget, reason: '$label at $scale');
        }
        // Two to a row, so each has half the width rather than a quarter.
        // (Whether a label is cut cannot be asked here: the test font's
        // letters are far wider than any real one's.)
        Rect at(String label) => tester.getRect(
          find.ancestor(
            of: find.text(label),
            matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
          ),
        );
        expect(at('Bottle').top, at('Diaper').top, reason: 'at $scale');
        expect(at('Pump').top, at('Asleep').top, reason: 'at $scale');
        expect(at('Pump').top, greaterThan(at('Bottle').bottom));
        expect(at('Bottle').width, greaterThan(phone.width / 3));
      }
    });

    testWidgets('is gone with sleep switched off', (tester) async {
      await pump(
        tester,
        NurseryScreen(now: now),
        size: tablet,
        prefs: {'show_sleep': false},
      );
      expect(find.byKey(const ValueKey('nursery-sleep-start')), findsNothing);
    });

    testWidgets('a feed waiting on a sleep is worded so there too', (
      tester,
    ) async {
      await pump(
        tester,
        NurseryScreen(now: now),
        size: tablet,
        sleeps: [SleepEvent(id: 's', start: ago(60))],
        feeds: [
          FeedingEvent(
            id: 'f',
            type: FeedingType.bottle,
            startTime: ago(4 * 60),
            amountMl: 120,
          ),
        ],
        prefs: {'hold_feed_while_asleep': true},
      );
      expect(find.textContaining('when they wake'), findsOneWidget);
    });
  });

  group('settings', () {
    testWidgets('wake windows sit under sleep, and go with it', (tester) async {
      await pump(tester, const SettingsScreen(), size: const Size(390, 3000));
      expect(find.byKey(const ValueKey('show-wake-window')), findsOneWidget);
      expect(find.byKey(const ValueKey('hold-feed-asleep')), findsOneWidget);

      await pump(
        tester,
        const SettingsScreen(),
        size: const Size(390, 3000),
        prefs: {'show_sleep': false},
      );
      expect(find.byKey(const ValueKey('show-wake-window')), findsNothing);
      expect(find.byKey(const ValueKey('hold-feed-asleep')), findsNothing);
    });

    testWidgets('how they work is there while they are on', (tester) async {
      await pump(tester, const SettingsScreen(), size: const Size(390, 3000));
      final row = find.byKey(const ValueKey('wake-window-info'));
      expect(row, findsOneWidget);
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('wake-window-sheet')), findsOneWidget);
      await tester.tap(find.text('Got it'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('show-wake-window')));
      await tester.pumpAndSettle();
      expect(row, findsNothing);
    });

    testWidgets('waiting while asleep is off until asked for', (tester) async {
      await pump(tester, const SettingsScreen(), size: const Size(390, 3000));
      final tile = find.byKey(const ValueKey('hold-feed-asleep'));
      expect(tester.widget<SwitchListTile>(tile).value, isFalse);
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(tester.widget<SwitchListTile>(tile).value, isTrue);
      final stored = await SharedPreferences.getInstance();
      expect(stored.getBool('hold_feed_while_asleep'), isTrue);
    });
  });

  group('the day-by-day chart', () {
    final days = [for (var i = 6; i >= 0; i--) DateTime(2026, 12, 5 - i)];
    final sleeps = [
      SleepEvent(
        id: 'n',
        start: DateTime(2026, 12, 3, 20),
        end: DateTime(2026, 12, 4, 6, 30),
      ),
      SleepEvent(
        id: 'p',
        start: DateTime(2026, 12, 4, 13),
        end: DateTime(2026, 12, 4, 14),
      ),
    ];

    testWidgets('a row a day, each spoken, each opening its day', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      DateTime? opened;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SleepPatternChart(
              days: days,
              sleeps: sleeps,
              now: now,
              onOpenDay: (d) => opened = d,
            ),
          ),
        ),
      );
      for (final d in days) {
        expect(
          find.byKey(ValueKey('sleep-pattern-${d.month}-${d.day}')),
          findsOneWidget,
        );
      }
      expect(
        find.bySemanticsLabel('Fri, Dec 4: 7h 30m asleep, 1 nap'),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel('Mon, Nov 30: no sleep logged'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('sleep-pattern-12-4')));
      expect(opened, DateTime(2026, 12, 4));
      expect(tester.takeException(), isNull);
      semantics.dispose();
    });

    testWidgets('a month fits, naming only Mondays', (tester) async {
      final month = [for (var i = 29; i >= 0; i--) DateTime(2026, 12, 5 - i)];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: SleepPatternChart(days: month, sleeps: sleeps, now: now),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      // Nov 9, 16, 23, 30 are the Mondays in the thirty days to Dec 5.
      expect(find.text('Nov 30'), findsOneWidget);
      expect(find.text('Dec 1'), findsNothing);
      expect(find.text('Mon'), findsNothing);
    });
  });
}
