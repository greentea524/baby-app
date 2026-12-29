import 'dart:ui' show SemanticsHitTestBehavior;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:baby_app/core/accessibility/focus_ring.dart';
import 'package:baby_app/core/auth/auth_providers.dart';
import 'package:baby_app/core/format/unit_system.dart';
import 'package:baby_app/core/router/app_router.dart';
import 'package:baby_app/core/theme/app_theme.dart';
import 'package:baby_app/core/theme/theme_mode_provider.dart';
import 'package:baby_app/data/models/daily_check.dart';
import 'package:baby_app/features/checklist/checklist_months.dart';
import 'package:baby_app/features/common/detail_pill.dart';
import 'package:baby_app/features/common/event_tile.dart';
import 'package:baby_app/features/common/fitted_segments.dart';
import 'package:baby_app/features/common/undo_banner.dart';
import 'package:baby_app/features/diaper/diaper_quick_log.dart';
import 'package:baby_app/features/growth/growth_chart.dart';
import 'package:baby_app/features/growth/growth_metric.dart';
import 'package:baby_app/features/home/home_prefs.dart';
import 'package:baby_app/features/insights/sleep_pattern_chart.dart';
import 'package:baby_app/features/insights/trend_chart.dart';
import 'package:baby_app/data/repositories/repository_providers.dart';
import 'package:baby_app/features/settings/home_row_order_screen.dart';
import 'package:baby_app/main.dart';

/// Using the app by keyboard, by screen reader, and at a large text size.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  void screen(WidgetTester tester, {double width = 390, double text = 1}) {
    tester.view.physicalSize = Size(width, 844);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }

  /// The real app, on this device only so that nothing here needs Firebase.
  Future<GoRouter> pumpApp(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({'local_only_mode': true});
    final stored = await SharedPreferences.getInstance();
    screen(tester);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(stored),
          authStateProvider.overrideWith((ref) => Stream.value(null)),
          // None of this is about the account's reminder settings.
          notificationPrefsProvider.overrideWith((ref) => const Stream.empty()),
        ],
        child: const BabyApp(),
      ),
    );
    await tester.pumpAndSettle();
    return ProviderScope.containerOf(
      tester.element(find.byType(BabyApp)),
    ).read(routerProvider);
  }

  group('the ring round what the keyboard is on', () {
    Rect? ring(WidgetTester tester) {
      final paint = tester.widget<CustomPaint>(
        find.byWidgetPredicate(
          (w) =>
              w is CustomPaint &&
              '${w.foregroundPainter}'.contains('FocusRing'),
        ),
      );
      final at = (paint.foregroundPainter! as dynamic).at;
      return (at as ValueNotifier<Rect?>).value;
    }

    Future<void> pumpButtons(WidgetTester tester) => tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => FocusRing(child: child!),
        home: Scaffold(
          body: Column(
            children: [
              const SizedBox(height: 20),
              TextButton(onPressed: () {}, child: const Text('One')),
              ListTile(title: const Text('Two'), onTap: () {}),
              const TextField(),
            ],
          ),
        ),
      ),
    );

    testWidgets('follows Tab, and goes at a tap', (tester) async {
      await pumpButtons(tester);
      expect(ring(tester), isNull);

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      final one = tester.getRect(find.widgetWithText(TextButton, 'One'));
      expect(ring(tester)!.center, one.center);
      expect(ring(tester)!.width, one.width + 4);

      await tester.tap(find.text('Two'));
      await tester.pumpAndSettle();
      expect(ring(tester), isNull);
    });

    testWidgets('stays on the screen, and leaves a text box to its border', (
      tester,
    ) async {
      await pumpButtons(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      // A row as wide as the screen, with the ring just inside.
      final two = tester.getRect(find.widgetWithText(ListTile, 'Two'));
      expect(two.width, 800);
      expect(ring(tester)!.left, greaterThan(0));
      expect(ring(tester)!.right, lessThan(800));
      expect(ring(tester)!.center.dy, two.center.dy);

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      expect(ring(tester), isNull);
    });

    testWidgets('shows up on the page, light and dark', (tester) async {
      for (final theme in [AppTheme.light(), AppTheme.dark()]) {
        final scheme = theme.colorScheme;
        final a = scheme.primary.computeLuminance() + 0.05;
        final b = scheme.surface.computeLuminance() + 0.05;
        // The least that can be relied on to be seen.
        expect(a > b ? a / b : b / a, greaterThanOrEqualTo(3));
      }
    });
  });

  testWidgets('the browser tab is named after the screen', (tester) async {
    final router = await pumpApp(tester);
    String title() => tester.widget<Title>(find.byType(Title)).title;
    expect(title(), 'Home · Baby App');

    router.push(AppRoutes.settings);
    await tester.pumpAndSettle();
    expect(title(), 'Settings · Baby App');

    // Opened from there with a navigator, not the router.
    await tester.scrollUntilVisible(find.text('Home rows'), 200);
    await tester.tap(find.text('Home rows'));
    await tester.pumpAndSettle();
    expect(title(), 'Home rows · Baby App');
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(title(), 'Settings · Baby App');
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(title(), 'Home · Baby App');

    for (final label in ['Insights', 'Growth', 'Home']) {
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text(label),
        ),
      );
      await tester.pumpAndSettle();
      expect(title(), '$label · Baby App');
    }
  });

  testWidgets('the timeline has a heading, with its day button inside', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final router = await pumpApp(tester);
    router.push(AppRoutes.timeline);
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(find.bySemanticsLabel('Timeline')),
      isSemantics(label: 'Timeline', isHeader: true, isButton: false),
    );
    // Without a level, a heading with a button in it is not one in a browser.
    expect(
      tester
          .getSemantics(find.bySemanticsLabel('Timeline'))
          .getSemanticsData()
          .headingLevel,
      2,
    );
    expect(
      tester.getSemantics(find.widgetWithText(TextButton, 'Today')),
      isSemantics(isButton: true, hasTapAction: true),
    );
    handle.dispose();
  });

  group('moving a row without dragging it', () {
    Future<List<HomeRow> Function()> pumpRows(WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      final stored = await SharedPreferences.getInstance();
      screen(tester);
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(stored),
          authStateProvider.overrideWith((ref) => Stream.value(null)),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: HomeRowOrderScreen()),
        ),
      );
      await tester.pumpAndSettle();
      return () => container.read(homeRowOrderProvider);
    }

    testWidgets('by a tap on its handle, and it says where it went', (
      tester,
    ) async {
      final order = await pumpRows(tester);
      expect(order().take(2), [HomeRow.feed, HomeRow.diaper]);

      await tester.tap(find.byTooltip('Move ${HomeRow.diaper.label}'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Move up'));
      await tester.pumpAndSettle();
      expect(order().take(2), [HomeRow.diaper, HomeRow.feed]);
      expect(tester.takeAnnouncements().map((a) => a.message), [
        '${HomeRow.diaper.label} is now 1 of 5',
      ]);

      // Nowhere further up to go, so it does nothing.
      await tester.tap(find.byTooltip('Move ${HomeRow.diaper.label}'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Move up'));
      await tester.pumpAndSettle();
      expect(order().first, HomeRow.diaper);
    });

    testWidgets('and by keyboard, one place after another', (tester) async {
      final order = await pumpRows(tester);
      // On to the first row's handle, past Back's place and Reset.
      final handle = find.byTooltip('Move ${HomeRow.feed.label}');
      bool onHandle() {
        final at = FocusManager.instance.primaryFocus?.context;
        return at != null &&
            find
                .descendant(
                  of: handle,
                  matching: find.byElementPredicate((e) => e == at),
                )
                .evaluate()
                .isNotEmpty;
      }

      for (var i = 0; i < 6 && !onHandle(); i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
      expect(onHandle(), isTrue);

      for (final place in [1, 2]) {
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        // "Move up" comes first, except in the top row, which has nowhere to
        // go and so passes it by.
        for (var i = 0; i < place; i++) {
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          await tester.pump();
        }
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(order()[place], HomeRow.feed);
        // Still on it, ready to move it again.
        expect(onHandle(), isTrue);
      }
    });
  });

  group('pickers', () {
    /// What is drawn of the picker, and whether every label is inside it.
    void expectWhole(WidgetTester tester, Finder picker) {
      final box = tester.getRect(picker);
      for (final e
          in find
              .descendant(of: picker, matching: find.byType(RichText))
              .evaluate()) {
        final words = e.renderObject! as RenderParagraph;
        final text = words.text.toPlainText();
        final at = words.localToGlobal(Offset.zero) & words.size;
        expect(box.inflate(0.5).contains(at.topLeft), isTrue, reason: text);
        expect(box.inflate(0.5).contains(at.bottomRight), isTrue, reason: text);
        expect(
          words.getMinIntrinsicWidth(double.infinity),
          lessThanOrEqualTo(words.size.width + 0.5),
          reason: '$text is broken in the middle of a word',
        );
        // Drawn over its full height: nothing of a second line is cut off.
        expect(
          words.getMaxIntrinsicHeight(words.size.width),
          lessThanOrEqualTo(words.size.height + 0.5),
          reason: text,
        );
      }
    }

    for (final (width, text) in [(390.0, 1.0), (320.0, 1.0), (390.0, 2.0)]) {
      testWidgets('are whole ${width.round()} wide at ${text}x text', (
        tester,
      ) async {
        screen(tester, width: width, text: text);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: Padding(
                padding: const EdgeInsets.all(16),
                child: FittedSegments<int>(
                  segments: const [
                    ButtonSegment(value: 0, label: Text('Day')),
                    ButtonSegment(value: 1, label: Text('Week')),
                    ButtonSegment(value: 2, label: Text('Month')),
                  ],
                  selected: const {1},
                  onSelectionChanged: (_) {},
                ),
              ),
            ),
          ),
        );
        expectWhole(tester, find.byType(SegmentedButton<int>));
      });
    }

    testWidgets('go tighter before they are stacked', (tester) async {
      Future<(Axis, bool)> at(double width) async {
        screen(tester, width: width);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: FittedSegments<int>(
                segments: const [
                  ButtonSegment(value: 0, label: Text('Day')),
                  ButtonSegment(value: 1, label: Text('Month')),
                ],
                selected: const {1},
                onSelectionChanged: (_) {},
              ),
            ),
          ),
        );
        final picker = find.byType(SegmentedButton<int>);
        expectWhole(tester, picker);
        // The choice has its tick either way.
        expect(find.byIcon(Icons.check), findsOneWidget);
        final made = tester.widget<SegmentedButton<int>>(picker);
        return (made.direction, made.style != null);
      }

      // The test font's letters are 14 wide: 70, and 19 for the tick, then 36
      // of space or 16.
      expect(await at(260), (Axis.horizontal, false));
      expect(await at(230), (Axis.horizontal, true));
      expect(await at(200), (Axis.vertical, false));
    });

    testWidgets('are drawn as tall as they are, so a second line shows', (
      tester,
    ) async {
      // What cut "Wet + Dirty" and "Last 30 days" off at the top and bottom.
      final style = AppTheme.light().segmentedButtonTheme.style!;
      expect(style.tapTargetSize, MaterialTapTargetSize.shrinkWrap);
      expect(style.visualDensity!.vertical, 0);
    });

    testWidgets('the diaper form has a single word for each answer', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final stored = await SharedPreferences.getInstance();
      screen(tester);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(stored),
            authStateProvider.overrideWith((ref) => Stream.value(null)),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => showDiaperQuickLog(context),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      // "Wet + Dirty" ran to a second line in a third of a phone's width.
      for (final word in ['Wet', 'None', 'Small', 'Medium', 'Large']) {
        expect(find.text(word), findsAtLeast(1));
      }
      expect(find.text('Wet + Dirty'), findsNothing);
    });
  });

  testWidgets('a row makes room for its time at a large text size', (
    tester,
  ) async {
    Widget row() => MaterialApp(
      home: Scaffold(
        body: EventTile(
          icon: Icons.event,
          title: '4-month checkup and shots',
          subtitle: 'Dr. Patel · Riverside Pediatrics',
          trailing: 'Sun, Dec 13',
          trailingDetail: 'Dec 13, 10:00 AM',
          onTap: () {},
          onDelete: () async {},
        ),
      ),
    );
    screen(tester);
    await tester.pumpWidget(row());
    expect(find.text('Dec 13, 10:00 AM'), findsOneWidget);

    screen(tester, text: 2);
    await tester.pumpWidget(row());
    // Overflowing would have failed the test by itself.
    expect(find.text('Sun, Dec 13 · Dec 13, 10:00 AM'), findsOneWidget);
  });

  testWidgets('the charts have no unnamed control over them', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              const TrendChart(
                title: 'Feeds per day',
                values: [4, 7, 2],
                labels: ['Jul 1', 'Jul 2', 'Jul 3'],
              ),
              GrowthChart(
                points: const [
                  (ageMonths: 0, value: 3.4),
                  (ageMonths: 2, value: 5.1),
                ],
                metric: GrowthMetric.weight,
                units: UnitSystem.metric,
              ),
            ],
          ),
        ),
      ),
    );
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    handle.dispose();
  });

  group('the Undo banner', () {
    final banner = find.byKey(const ValueKey('undo-banner'));

    Future<void> pumpBanner(
      WidgetTester tester, {
      Map<String, Object> prefs = const {},
    }) async {
      SharedPreferences.setMockInitialValues(prefs);
      final stored = await SharedPreferences.getInstance();
      screen(tester);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPreferencesProvider.overrideWithValue(stored)],
          child: MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed: () => showUndoBanner(
                      Overlay.of(context, rootOverlay: true),
                      message: 'Bottle logged',
                      onUndo: () {},
                    ),
                    child: const Text('Log'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Log'));
      await tester.pumpAndSettle();
      expect(banner, findsOneWidget);
    }

    Future<void> waitOut(WidgetTester tester) async {
      await tester.pump(undoBannerDuration);
      await tester.pumpAndSettle();
    }

    testWidgets('goes in time with the mouse resting on it', (tester) async {
      await pumpBanner(tester);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: tester.getCenter(banner));
      addTearDown(mouse.removePointer);
      await tester.pump();
      await waitOut(tester);
      expect(banner, findsNothing);
    });

    // A browser can put the focus there without anybody asking it to, and the
    // banner then never left.
    testWidgets('goes in time with the focus on one of its buttons', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpBanner(tester);
      tester.semantics.performAction(
        find.semantics.byLabel('Undo'),
        SemanticsAction.focus,
      );
      await tester.pump();
      await waitOut(tester);
      expect(banner, findsNothing);
      handle.dispose();
    });

    // On the web a tap goes to whatever is under the finger that takes taps:
    // on the banner's words it opened the baby list behind them.
    testWidgets('lets no tap through to what is behind it', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpBanner(tester);
      // The banner, round its words.
      final node = tester.getSemantics(find.text('Bottle logged')).parent!;
      expect(
        node.getSemanticsData().hitTestBehavior,
        SemanticsHitTestBehavior.opaque,
      );
      handle.dispose();
    });

    testWidgets('waits to be closed, where that is asked for', (tester) async {
      await pumpBanner(tester, prefs: {'keep_undo_banner': true});
      await waitOut(tester);
      await waitOut(tester);
      expect(banner, findsOneWidget);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(banner, findsNothing);
    });
  });

  // These read out words of their own in place of what they draw, and used to
  // hide the press along with it: announced as a button, and did nothing.
  group('a button a screen reader announces can be pressed by it', () {
    Future<void> press(WidgetTester tester, Widget child, String name) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: child)),
        ),
      );
      tester.semantics.performAction(
        find.semantics.byLabel(RegExp(name)),
        SemanticsAction.tap,
      );
      handle.dispose();
    }

    testWidgets('the way into the fridge', (tester) async {
      var opened = false;
      await press(
        tester,
        DetailPill(
          label: 'Open',
          semanticLabel: 'In the fridge',
          onTap: () => opened = true,
        ),
        'In the fridge',
      );
      expect(opened, isTrue);
    });

    testWidgets('and says where it goes when the keyboard lands on it', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DetailPill(
              label: 'Open',
              semanticLabel: 'In the fridge',
              onTap: () {},
            ),
          ),
        ),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(
        tester.getSemantics(find.bySemanticsLabel('In the fridge')),
        isSemantics(
          label: 'In the fridge',
          isButton: true,
          hasTapAction: true,
          isFocused: true,
        ),
      );
      handle.dispose();
    });

    testWidgets('a day in the checklist months', (tester) async {
      DateTime? opened;
      await press(
        tester,
        ChecklistMonths(
          items: const [ChecklistItem(id: 'bath', label: 'Bath')],
          checks: const [],
          now: DateTime(2026, 11, 5, 9),
          onDay: (day) => opened = day,
        ),
        'Nov 3.*not done',
      );
      expect(opened, DateTime(2026, 11, 3));
    });

    testWidgets('a night in the sleep chart', (tester) async {
      DateTime? opened;
      await press(
        tester,
        SleepPatternChart(
          days: [DateTime(2026, 11, 3)],
          sleeps: const [],
          now: DateTime(2026, 11, 5, 9),
          onOpenDay: (day) => opened = day,
        ),
        '.',
      );
      expect(opened, DateTime(2026, 11, 3));
    });
  });

  // A stop each would be sixty presses of Tab to get past a checklist.
  group('days in a calendar or a chart, by keyboard', () {
    const tab = LogicalKeyboardKey.tab;
    const left = LogicalKeyboardKey.arrowLeft;
    const right = LogicalKeyboardKey.arrowRight;
    const up = LogicalKeyboardKey.arrowUp;
    const down = LogicalKeyboardKey.arrowDown;

    /// What the keyboard is on, as a screen reader says it.
    String on(WidgetTester tester) {
      final node = FocusManager.instance.primaryFocus!;
      return tester
          .getSemantics(find.byElementPredicate((e) => e == node.context))
          .label;
    }

    Future<void> keys(WidgetTester tester, List<LogicalKeyboardKey> all) async {
      for (final k in all) {
        await tester.sendKeyEvent(k);
        await tester.pump();
      }
    }

    Future<List<DateTime>> pumpMonths(
      WidgetTester tester, {
      DateTime? now,
      List<DateTime>? opened,
    }) async {
      screen(tester);
      final days = opened ?? [];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  TextButton(onPressed: () {}, child: const Text('Before')),
                  ChecklistMonths(
                    items: const [ChecklistItem(id: 'bath', label: 'Bath')],
                    checks: const [],
                    now: now ?? DateTime(2026, 11, 17, 9),
                    onDay: days.add,
                  ),
                  TextButton(onPressed: () {}, child: const Text('After')),
                ],
              ),
            ),
          ),
        ),
      );
      return days;
    }

    testWidgets('a month is one stop, at its latest day', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpMonths(tester);
      await keys(tester, [tab, tab]);
      expect(on(tester), contains('Oct 31'));
      await keys(tester, [tab]);
      expect(on(tester), contains('Nov 17'));
      await keys(tester, [tab]);
      expect(on(tester), 'After');
      handle.dispose();
    });

    testWidgets('arrows move a day or a week, and no further than today', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpMonths(tester);
      await keys(tester, [tab, tab, tab, left]);
      expect(on(tester), contains('Nov 16'));
      await keys(tester, [up]);
      expect(on(tester), contains('Nov 9'));
      await keys(tester, [down, right, right, right]);
      expect(on(tester), contains('Nov 17'));
      await keys(tester, [LogicalKeyboardKey.home, left]);
      expect(on(tester), 'Sun, Nov 1: not done');
      await keys(tester, [LogicalKeyboardKey.end]);
      expect(on(tester), contains('Nov 17'));
      handle.dispose();
    });

    testWidgets('Tab comes back to the day it left', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpMonths(tester);
      await keys(tester, [tab, tab, tab, left, left, tab]);
      expect(on(tester), 'After');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await keys(tester, [tab]);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      expect(on(tester), contains('Nov 15'));
      handle.dispose();
    });

    testWidgets('Enter and the space bar open the day', (tester) async {
      final days = await pumpMonths(tester);
      await keys(tester, [tab, tab, tab, left, LogicalKeyboardKey.enter]);
      await keys(tester, [up, LogicalKeyboardKey.space]);
      expect(days, [DateTime(2026, 11, 16), DateTime(2026, 11, 9)]);
      // What Enter sends in a browser.
      Actions.invoke(
        FocusManager.instance.primaryFocus!.context!,
        const ButtonActivateIntent(),
      );
      expect(days.last, DateTime(2026, 11, 9));
      expect(days, hasLength(3));
    });

    // A tap in a browser, or a screen reader moving about, puts the focus
    // straight on a day, with no key pressed.
    testWidgets('focus given to a day directly is where Tab goes on from', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpMonths(tester);
      for (final day in ['Oct 9', 'Nov 3', 'Nov 12']) {
        tester.semantics.performAction(
          find.semantics.byLabel(RegExp('$day:')),
          SemanticsAction.focus,
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(on(tester), contains(day));
      }
      await keys(tester, [tab]);
      expect(on(tester), 'After');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await keys(tester, [tab]);
      expect(on(tester), contains('Nov 12'));
      await keys(tester, [tab]);
      expect(on(tester), contains('Oct 9'));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      handle.dispose();
    });

    testWidgets("the browser's own keys are left to it", (tester) async {
      final handle = tester.ensureSemantics();
      await pumpMonths(tester);
      await keys(tester, [tab, tab, tab]);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await keys(tester, [left]);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      expect(on(tester), contains('Nov 17'));
      handle.dispose();
    });

    testWidgets('a new day is where Tab stops from then on', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpMonths(tester);
      await pumpMonths(tester, now: DateTime(2026, 11, 18, 9));
      await keys(tester, [tab, tab, tab]);
      expect(on(tester), contains('Nov 18'));
      // And back to fewer, with the keyboard still on one that has gone.
      await pumpMonths(tester);
      await tester.pump();
      expect(tester.takeException(), isNull);
      handle.dispose();
    });

    testWidgets('the sleep chart is one stop too, a row to an arrow', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      screen(tester);
      final opened = <DateTime>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                SleepPatternChart(
                  days: [for (var d = 1; d <= 30; d++) DateTime(2026, 11, d)],
                  sleeps: const [],
                  now: DateTime(2026, 11, 30, 9),
                  onOpenDay: opened.add,
                ),
                TextButton(onPressed: () {}, child: const Text('After')),
              ],
            ),
          ),
        ),
      );
      await keys(tester, [tab]);
      expect(on(tester), contains('Nov 30'));
      await keys(tester, [up, up, LogicalKeyboardKey.enter]);
      expect(on(tester), contains('Nov 28'));
      expect(opened, [DateTime(2026, 11, 28)]);
      await keys(tester, [tab]);
      expect(on(tester), 'After');
      handle.dispose();
    });

    testWidgets('a bar chart reads each bar out as the arrows reach it', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      screen(tester);
      final opened = <int>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                TrendChart(
                  title: 'Feeds per day',
                  values: const [4, 7, 2],
                  labels: const ['Jul 1', 'Jul 2', 'Jul 3'],
                  onOpenBar: opened.add,
                ),
                TextButton(onPressed: () {}, child: const Text('After')),
              ],
            ),
          ),
        ),
      );
      await keys(tester, [tab]);
      expect(on(tester), 'Jul 3 · 2');
      expect(find.text('Tap a bar for details'), findsOneWidget);
      await keys(tester, [LogicalKeyboardKey.enter]);
      expect(find.text('Jul 3 · 2'), findsOneWidget);
      await keys(tester, [left]);
      expect(on(tester), 'Jul 2 · 7');
      expect(find.text('Jul 2 · 7'), findsOneWidget);
      // And on to the way into that day, which only a picked bar has.
      await keys(tester, [tab]);
      expect(on(tester), 'Open this day');
      await keys(tester, [LogicalKeyboardKey.enter, tab]);
      expect(opened, [1]);
      expect(on(tester), 'After');
      handle.dispose();
    });

    Future<void> pumpGrowth(WidgetTester tester, List<GrowthPoint> points) {
      screen(tester);
      return tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                GrowthChart(
                  points: points,
                  metric: GrowthMetric.weight,
                  units: UnitSystem.metric,
                ),
                TextButton(onPressed: () {}, child: const Text('After')),
              ],
            ),
          ),
        ),
      );
    }

    String readout(WidgetTester tester) =>
        tester.widget<Text>(find.byKey(const ValueKey('growth-readout'))).data!;

    testWidgets('the growth chart reads each measurement out too', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpGrowth(tester, const [
        (ageMonths: 0, value: 3.4),
        (ageMonths: 2, value: 5.1),
        (ageMonths: 4, value: 6.8),
      ]);
      await keys(tester, [tab]);
      expect(on(tester), '6.8 kg at 4 months');
      expect(readout(tester), 'Tap the chart to read a measurement');
      // With nowhere further to go, an arrow still reads the one it is on.
      await keys(tester, [right]);
      expect(readout(tester), '6.8 kg · 4.0 mo');
      await keys(tester, [left]);
      expect(on(tester), '5.1 kg at 2 months');
      expect(readout(tester), '5.1 kg · 2.0 mo');
      // Enter is how the others are read, so it must not put this away.
      await keys(tester, [LogicalKeyboardKey.enter]);
      expect(readout(tester), '5.1 kg · 2.0 mo');
      await keys(tester, [tab]);
      expect(on(tester), 'After');
      handle.dispose();
    });

    // Weekly weights sit closer together than a finger is wide. A button each
    // would hand every tap to whichever lay on top.
    testWidgets('measurements close together are still tapped by the nearest', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpGrowth(tester, const [
        (ageMonths: 0, value: 3.4),
        (ageMonths: 0.25, value: 3.6),
        (ageMonths: 0.5, value: 3.8),
        (ageMonths: 12, value: 9.6),
      ]);
      final second = find.semantics.byLabel(RegExp(r'^3\.6 kg'));
      expect(
        second,
        isSemantics(isFocusable: true, isButton: false, hasTapAction: false),
      );
      final node = second.evaluate().single;
      final spot = tester.getRect(
        find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.label == node.label,
        ),
      );
      await tester.tapAt(spot.center);
      await tester.pump();
      expect(readout(tester), startsWith('3.6 kg'));
      handle.dispose();
    });

    testWidgets('a chart that opens nothing is no stop at all', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                SleepPatternChart(
                  days: [DateTime(2026, 11, 3)],
                  sleeps: const [],
                  now: DateTime(2026, 11, 5, 9),
                ),
                TextButton(onPressed: () {}, child: const Text('After')),
              ],
            ),
          ),
        ),
      );
      await keys(tester, [tab]);
      expect(on(tester), 'After');
      handle.dispose();
    });
  });
}
