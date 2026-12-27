import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:baby_app/core/auth/auth_providers.dart';
import 'package:baby_app/core/theme/theme_mode_provider.dart';
import 'package:baby_app/data/models/baby.dart';
import 'package:baby_app/data/models/diaper_event.dart';
import 'package:baby_app/data/models/feeding_event.dart';
import 'package:baby_app/data/models/pumping_event.dart';
import 'package:baby_app/features/reminders/feed_prediction.dart';
import 'package:baby_app/data/repositories/repository_providers.dart';
import 'package:baby_app/features/home/home_prefs.dart';
import 'package:baby_app/features/home/recent_activity_list.dart';
import 'package:baby_app/features/insights/day_timeline_strip.dart';
import 'package:baby_app/features/insights/diaper_mix_bar.dart';
import 'package:baby_app/core/layout/app_bar_room.dart';
import 'package:baby_app/features/common/banded_track.dart';
import 'package:baby_app/features/common/day_time_label.dart';
import 'package:baby_app/features/home/baby_switcher.dart';
import 'package:baby_app/features/home/home_screen.dart';
import 'package:baby_app/features/home/home_status_card.dart';

import 'support/row_alert.dart';

/// Home has to survive a small screen at a large text size (#—).
///
/// Everything above the recent list used to be fixed height, with the list
/// taking whatever remained. Nothing scrolled at the page level, so once the
/// fixed part grew past the viewport there was nowhere for it to go.
/// The warning colour of a status row's [label] (its tint), or null when there
/// is none.
Color? alertDot(WidgetTester tester, String label) =>
    rowAlertInk(tester, rowLabel(label));

/// A Home row coloured for [state].
Finder markedRow(DueState state) =>
    find.byWidgetPredicate((w) => w is AlertRowMark && w.state == state);

/// A row's label on Home — "PUMP" — with or without today's number after
/// it ("PUMP #2").
Finder rowLabel(String name) =>
    find.textContaining(RegExp('^$name(\u00a0#\\d+)?\$'));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final baby = Baby(
    id: 'baby1',
    name: 'Ada',
    birthDate: DateTime(2026, 2, 1),
    ownerUid: 'alice',
    members: const {'alice': CaregiverRole.owner},
  );

  // Relative to the real clock, because HomeScreen reads DateTime.now()
  // itself. A fixed date drifts into "overdue" the day after it is written,
  // which changes the wording the chip uses.
  final now = DateTime.now();
  final midnight = DateTime(now.year, now.month, now.day);

  /// [hours] before now, pulled forward if that would land before midnight.
  ///
  /// The Today charts drop anything outside the calendar day, so a fixture
  /// built from a flat "two hours ago" draws an empty chart at 1am — and this
  /// test then quietly measures a Home that is not the one it describes.
  /// Spreading what there is of the day keeps the ordering when the day is
  /// younger than the offsets.
  DateTime earlierToday(int hours) {
    final target = now.subtract(Duration(hours: hours));
    if (!target.isBefore(midnight)) return target;
    return midnight.add(now.difference(midnight) ~/ (hours + 1));
  }

  /// A Home with something on every row: a bottle, solids, a diaper and a
  /// pump. The empty state is the small one — this is the tall one, and the
  /// tall one is what has to fit.
  final feeds = [
    FeedingEvent(
      id: 'f1',
      type: FeedingType.bottle,
      startTime: earlierToday(2),
      amountMl: 150,
    ),
    FeedingEvent(
      id: 'f2',
      type: FeedingType.solids,
      startTime: earlierToday(4),
      notes: 'Sweet potato',
    ),
  ];
  final fixtureDiapers = [
    DiaperEvent(
      id: 'd1',
      type: DiaperType.dirty,
      time: now,
      poopSize: PoopSize.small,
    ),
  ];
  final pumps = [
    PumpingEvent(id: 'p1', time: now, amountMl: 90, durationMinutes: 15),
  ];

  Future<void> pumpHome(
    WidgetTester tester, {
    double textScale = 1.0,
    Size size = const Size(390, 844),
    Map<String, Object> prefs = const {},
    bool withData = true,
    List<FeedingEvent>? feedings,
    List<DiaperEvent>? diapers,
    bool withRouter = false,
  }) async {
    SharedPreferences.setMockInitialValues({
      // Reminders on, so the next-feed chip is drawn. That is the tallest
      // the feeding row ever gets, and height is the point here.
      'reminder_mode': 'fixedInterval',
      ...prefs,
    });
    final stored = await SharedPreferences.getInstance();

    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(stored),
          // Signed out, so every repository provider is null and the streams
          // are empty — this test is about layout, not data.
          authStateProvider.overrideWith((ref) => Stream.value(null)),
          babiesStreamProvider.overrideWith((ref) => Stream.value([baby])),
          recentFeedingsProvider.overrideWith(
            (ref) => Stream.value(feedings ?? (withData ? feeds : const [])),
          ),
          recentDiapersProvider.overrideWith(
            (ref) =>
                Stream.value(diapers ?? (withData ? fixtureDiapers : const [])),
          ),
          recentPumpingProvider.overrideWith(
            (ref) => Stream.value(withData ? pumps : const []),
          ),
        ],
        child: () {
          // copyWith, not a fresh MediaQueryData: building one from scratch
          // throws away `size`, and anything that lays out from the screen
          // width then sees zero.
          Widget home(BuildContext context) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: const HomeScreen(),
          );
          if (!withRouter) return MaterialApp(home: Builder(builder: home));
          // Somewhere for Home's menu to go: a page standing in for each.
          return MaterialApp.router(
            routerConfig: GoRouter(
              routes: [
                GoRoute(path: '/', builder: (context, _) => home(context)),
                GoRoute(
                  path: '/timeline',
                  builder: (_, _) =>
                      const Scaffold(body: Text('timeline page')),
                ),
                GoRoute(
                  path: '/settings',
                  builder: (_, _) =>
                      const Scaffold(body: Text('settings page')),
                ),
              ],
            ),
          );
        }(),
      ),
    );
    // Settle rather than pump a fixed number of times. Home subscribes to
    // several streams and they do not all deliver on the same frame — two
    // pumps got the feeds and diapers but left the pumping out, so a test
    // about a full Home was quietly testing most of one.
    await tester.pumpAndSettle();
  }

  group('the tiles layout', () {
    testWidgets('is not the default: the list is', (tester) async {
      await pumpHome(tester);
      expect(find.byKey(const ValueKey('home-tiles')), findsNothing);
    });

    testWidgets('puts the next feed in the feed card, two cards a line', (
      tester,
    ) async {
      await pumpHome(tester, prefs: {'home_style': 'tiles'});
      expect(find.byKey(const ValueKey('home-tiles')), findsOneWidget);
      expect(find.textContaining('Next feed'), findsOneWidget);
      final tiles = find.byKey(const ValueKey('home-tiles'));
      Rect title(String name) => tester.getRect(
        find
            .descendant(
              of: tiles,
              matching: find.byWidgetPredicate(
                (w) => w is Text && (w.data ?? '').startsWith(name),
              ),
            )
            .first,
      );
      // Feed and solids side by side, then diaper and pump.
      expect(title('Feed').top, title('Solids').top);
      expect(title('Solids').left, greaterThan(title('Feed').right));
      expect(title('Diaper').top, title('Pump').top);
      expect(title('Diaper').top, greaterThan(title('Feed').bottom));
      expect(tester.takeException(), isNull);
    });

    testWidgets('leaves the Today totals to the list', (tester) async {
      await pumpHome(tester, prefs: {'home_style': 'tiles'});
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('home-tiles')),
          matching: find.byType(TodayTotal),
        ),
        findsNothing,
      );
    });

    testWidgets('keeps a card for each row, with its log button', (
      tester,
    ) async {
      await pumpHome(tester, prefs: {'home_style': 'tiles'});
      for (final label in ['Log diaper', 'Log pump']) {
        expect(find.byTooltip(label), findsOneWidget, reason: label);
      }
    });

    testWidgets('the diaper card opens the diaper log', (tester) async {
      await pumpHome(tester, prefs: {'home_style': 'tiles'});
      await tester.tap(find.byTooltip('Log diaper'));
      await tester.pumpAndSettle();
      expect(find.text('Log a diaper change'), findsOneWidget);
    });

    // Half a phone's width breaks the line here, and the last of it is the
    // time to know: three lines cut it to "10:44 AM–11:29 …".
    testWidgets('a due line has room for a sleep\'s two clock times', (
      tester,
    ) async {
      const words = 'Next sleep\nin 24m ·\n10:44 AM–\n11:29 AM';
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                DueChip(text: words, state: DueState.upcoming),
                DueChip(text: words, state: DueState.upcoming, barBelow: true),
              ],
            ),
          ),
        ),
      );
      final lines = tester.renderObjectList<RenderParagraph>(find.text(words));
      expect(lines, hasLength(2));
      for (final line in lines) {
        expect(line.didExceedMaxLines, isFalse);
      }
    });

    testWidgets(
      'each thing a card does is one named button to a screen reader',
      (tester) async {
        final handle = tester.ensureSemantics();
        await pumpHome(
          tester,
          prefs: {
            'home_style': 'tiles',
            'show_fridge': true,
            'show_sleep': true,
          },
          size: const Size(390, 1600),
        );
        final buttons = <String>[];
        final unnamed = <String>[];
        void walk(SemanticsNode node) {
          final data = node.getSemanticsData();
          if (data.hasAction(SemanticsAction.tap)) {
            final name = [
              data.label.replaceAll('\n', ', '),
              data.tooltip,
              data.hint,
            ].where((s) => s.isNotEmpty).join(' | ');
            (data.flagsCollection.isButton ? buttons : unnamed).add(name);
          }
          node.visitChildren((child) {
            walk(child);
            return true;
          });
        }

        walk(tester.getSemantics(find.byType(HomeScreen)));

        // A plus: the button, once, and the card around it no second one.
        for (final log in ['Log diaper', 'Log pump']) {
          expect(buttons.where((b) => b.contains(log)), hasLength(1));
        }
        for (final card in ['Feed', 'Diaper', 'Pump']) {
          expect(unnamed.where((b) => b.startsWith(card)), isEmpty);
        }
        // A button of its own instead: that, and the card, which says what
        // pressing it does.
        expect(buttons, contains('In the fridge'));
        expect(
          buttons.where(
            (b) =>
                b.startsWith('Fridge') &&
                b.endsWith('| Add a bottle to the fridge'),
          ),
          hasLength(1),
        );
        expect(buttons, contains('Asleep now'));
        expect(
          buttons.where(
            (b) => b.startsWith('Sleep') && b.endsWith('| Log a past sleep'),
          ),
          hasLength(1),
        );
        handle.dispose();
      },
    );

    testWidgets('fits a small phone at 200% text', (tester) async {
      await pumpHome(
        tester,
        prefs: {'home_style': 'tiles'},
        textScale: 2.0,
        size: const Size(320, 640),
      );
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('does not overflow a small screen at 200% text', (tester) async {
    // The failure this guards: a RenderFlex overflow, because the block above
    // the list grew past the viewport and nothing could scroll.
    await pumpHome(tester, textScale: 2.0, size: const Size(320, 568));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the whole page scrolls, not just the activity list', (
    tester,
  ) async {
    // The point of the restructure: on a short screen the status card has to
    // be able to move out of the way, rather than pinning the list into
    // whatever is left over.
    await pumpHome(tester, size: const Size(390, 600));
    final card = rowLabel('FEED');
    expect(card, findsOneWidget);
    final before = tester.getTopLeft(card).dy;

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -200));
    await tester.pump();

    expect(
      tester.getTopLeft(card).dy,
      lessThan(before),
      reason: 'the status card should scroll away with everything else',
    );
  });

  group('logging from the rows', () {
    // Each row's icon is its log button. There used to be a row of three
    // log buttons above the card as well, saying the same three things.
    testWidgets('and the feed one is up top, on screen without scrolling', (
      tester,
    ) async {
      await pumpHome(tester);
      final icon = tester.getRect(find.byTooltip('Log bottle'));
      final fed = tester.getRect(rowLabel('FEED'));
      expect((icon.center.dy - fed.center.dy).abs(), lessThan(48));
      expect(icon.bottom, lessThan(tester.view.physicalSize.height));
    });

    testWidgets('the diaper icon opens the diaper log', (tester) async {
      await pumpHome(tester);
      await tester.tap(find.byTooltip('Log diaper'));
      await tester.pumpAndSettle();
      expect(find.text('Log a diaper change'), findsOneWidget);
    });
  });

  group('the feeding row carries how close the next feed is', () {
    FeedingEvent feedAt(int minutesAgo) => FeedingEvent(
      id: 'f1',
      type: FeedingType.bottle,
      startTime: DateTime.now().subtract(Duration(minutes: minutesAgo)),
      amountMl: 150,
    );

    testWidgets('so the row says it before it is read', (tester) async {
      // On a card of several rows the dot beside the label is what picks
      // out the one asking for something.
      await pumpHome(tester, feedings: [feedAt(15)]);
      expect(alertDot(tester, 'FEED'), isNull);

      // pumpHome reuses the ProviderScope, which updates in place rather
      // than re-resolving the overridden streams — without this the second
      // pump quietly measures the first feed again.
      await tester.pumpWidget(const SizedBox());
      await pumpHome(tester, feedings: [feedAt(200)]);
      expect(
        alertDot(tester, 'FEED'),
        warningInks(tester.element(rowLabel('FEED'))).overdue,
      );
    });

    testWidgets('and the diaper row stays out of it', (tester) async {
      await pumpHome(tester, feedings: [feedAt(15)]);
      final calm = alertDot(tester, 'DIAPER');

      await tester.pumpWidget(const SizedBox());
      await pumpHome(tester, feedings: [feedAt(200)]);
      expect(alertDot(tester, 'DIAPER'), calm);
    });

    Color? rowRed(WidgetTester tester) {
      final row = markedRow(DueState.overdue);
      if (row.evaluate().isEmpty) return null;
      final card = find.descendant(of: row, matching: find.byType(Card));
      if (card.evaluate().isNotEmpty) return tester.widget<Card>(card).color;
      final box = tester.widget<DecoratedBox>(
        find.descendant(of: row, matching: find.byType(DecoratedBox)).first,
      );
      return (box.decoration as BoxDecoration).color;
    }

    testWidgets('and goes red behind it once overdue', (tester) async {
      // The dot alone was easy to miss. Overdue is the one state that asks
      // for something now, so the whole row says it.
      await pumpHome(tester, feedings: [feedAt(200)]);
      final red = rowRed(tester);
      expect(red, isNotNull);
      final context = tester.element(rowLabel('FEED'));
      expect(red!.r, greaterThan(red.b));
      expect(red, isNot(Theme.of(context).colorScheme.surface));
      // Only the feed row: the diaper row beside it is not overdue.
      expect(markedRow(DueState.overdue), findsOneWidget);
      expect(
        find.descendant(
          of: markedRow(DueState.overdue),
          matching: rowLabel('FEED'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('and keeps its text in line with the other rows', (
      tester,
    ) async {
      await pumpHome(tester, feedings: [feedAt(200)]);
      // The icons, which the dot in front of the label does not move.
      Rect at(String tip) => tester.getRect(find.byTooltip(tip));
      expect(at('Log bottle').left, at('Log diaper').left);
      expect(at('Log bottle').right, at('Log diaper').right);
    });

    testWidgets('and purple once it is an hour or more late', (tester) async {
      // Twenty minutes late and two hours late used to look the same.
      await pumpHome(tester, feedings: [feedAt(400)]);
      expect(markedRow(DueState.overdue), findsNothing);
      final row = markedRow(DueState.late);
      expect(row, findsOneWidget);
      final box = tester.widget<DecoratedBox>(
        find.descendant(of: row, matching: find.byType(DecoratedBox)).first,
      );
      final purple = (box.decoration as BoxDecoration).color!;
      expect(purple.b, greaterThan(purple.g));
      expect(purple.r, greaterThan(purple.g));
      final context = tester.element(rowLabel('FEED'));
      expect(alertDot(tester, 'FEED'), warningInks(context).late);
      // Still "overdue" in words.
      expect(find.textContaining('overdue'), findsWidgets);
    });

    testWidgets('and amber behind it while it is coming due', (tester) async {
      // The heads-up stretch gets its colour too, the bar's amber: not red,
      // which is kept for late.
      await pumpHome(tester, feedings: [feedAt(165)]);
      expect(alertDot(tester, 'FEED'), isNotNull);
      expect(markedRow(DueState.overdue), findsNothing);
      final row = markedRow(DueState.soon);
      expect(row, findsOneWidget);
      expect(
        find.descendant(of: row, matching: rowLabel('FEED')),
        findsOneWidget,
      );
      final box = tester.widget<DecoratedBox>(
        find.descendant(of: row, matching: find.byType(DecoratedBox)).first,
      );
      final amber = (box.decoration as BoxDecoration).color!;
      // Yellow: red and green both well over blue.
      expect(amber.r, greaterThan(amber.b));
      expect(amber.g, greaterThan(amber.b));
    });

    testWidgets('and nothing behind it while there is time', (tester) async {
      await pumpHome(tester, feedings: [feedAt(15)]);
      expect(markedRow(DueState.overdue), findsNothing);
      expect(markedRow(DueState.soon), findsNothing);
    });
  });

  group('two rows in the same state at once', () {
    // Each coloured row used to carry the same key for its state, and two in
    // one column threw: a feed and a pump both overdue took Home down to an
    // error screen.
    testWidgets('both coloured at once', (tester) async {
      final pumped = DateTime.now().subtract(const Duration(hours: 4));
      SharedPreferences.setMockInitialValues({
        'reminder_mode': 'fixedInterval',
        'pump_interval_minutes': 220,
      });
      final stored = await SharedPreferences.getInstance();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(stored),
            authStateProvider.overrideWith((ref) => Stream.value(null)),
            babiesStreamProvider.overrideWith((ref) => Stream.value([baby])),
            recentFeedingsProvider.overrideWith(
              (ref) => Stream.value([
                FeedingEvent(
                  id: 'f1',
                  type: FeedingType.bottle,
                  startTime: DateTime.now().subtract(
                    const Duration(minutes: 200),
                  ),
                  amountMl: 120,
                ),
              ]),
            ),
            recentDiapersProvider.overrideWith(
              (ref) => Stream.value(fixtureDiapers),
            ),
            recentPumpingProvider.overrideWith(
              (ref) => Stream.value([
                PumpingEvent(id: 'p1', time: pumped, amountMl: 90),
              ]),
            ),
          ],
          child: const MaterialApp(home: HomeScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(markedRow(DueState.overdue), findsNWidgets(2));
    });
  });

  group('the next-feed track', () {
    testWidgets('is wired up on Home, and shortens as the feed nears', (
      tester,
    ) async {
      // The chip and the bar are computed from the same due time, so this is
      // really checking the wiring: that Home hands the fraction over at all.
      Future<double> trackWidth(Duration sinceFeed) async {
        await tester.pumpWidget(const SizedBox());
        await pumpHome(
          tester,
          feedings: [
            FeedingEvent(
              id: 'f1',
              type: FeedingType.bottle,
              startTime: DateTime.now().subtract(sinceFeed),
              amountMl: 120,
            ),
          ],
        );
        // Filled across however many bands it reaches.
        var filled = 0.0;
        for (var i = 0; i < 5; i++) {
          final band = find.descendant(
            of: find.byType(DueChip),
            matching: find.byKey(ValueKey('band-$i')),
          );
          if (band.evaluate().isNotEmpty) filled += tester.getSize(band).width;
        }
        return filled;
      }

      final justFed = await trackWidth(const Duration(minutes: 10));
      final later = await trackWidth(const Duration(hours: 2));

      expect(justFed, greaterThan(0));
      expect(later, lessThan(justFed));
    });
  });

  group('the diaper row carries how long it has been', () {
    Future<Color?> at(WidgetTester tester, Duration ago) async {
      await tester.pumpWidget(const SizedBox());
      await pumpHome(
        tester,
        diapers: [
          DiaperEvent(
            id: 'd1',
            type: DiaperType.wet,
            time: DateTime.now().subtract(ago),
          ),
        ],
      );
      return alertDot(tester, 'DIAPER');
    }

    testWidgets('calm, then amber at two hours, then red at three', (
      tester,
    ) async {
      expect(await at(tester, const Duration(minutes: 30)), isNull);
      final amber = await at(tester, const Duration(hours: 2, minutes: 30));
      expect(amber, warningInks(tester.element(rowLabel('DIAPER'))).soon);
      // Nothing else on the row says so, so the dot says it out loud.
      expect(find.bySemanticsLabel(RegExp('Change due soon')), findsOneWidget);
      final red = await at(tester, const Duration(hours: 3, minutes: 30));
      expect(red, warningInks(tester.element(rowLabel('DIAPER'))).overdue);
      expect(find.bySemanticsLabel(RegExp('Change overdue')), findsOneWidget);
    });
  });

  group('the bottle shortcut', () {
    testWidgets('opens the bottle form rather than the chooser', (
      tester,
    ) async {
      await pumpHome(tester);
      await tester.tap(find.byTooltip('Log bottle'));
      await tester.pumpAndSettle();

      expect(find.text('Bottle'), findsWidgets);
      expect(find.text('Log a feed'), findsNothing);
    });

    testWidgets('turned off, the icon asks which kind again', (tester) async {
      await pumpHome(tester, prefs: {'feed_button_bottle': false});

      expect(find.byTooltip('Log feed'), findsOneWidget);
      await tester.tap(find.byTooltip('Log feed'));
      await tester.pumpAndSettle();

      expect(find.text('Log a feed'), findsOneWidget);
      // And every kind is on it — the chooser is what this setting buys.
      expect(find.widgetWithText(OutlinedButton, 'Bottle'), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, 'Solids'), findsOneWidget);
      expect(
        find.widgetWithText(OutlinedButton, 'Breastfeeding'),
        findsOneWidget,
      );
    });
  });

  group('the menu\'s Timeline', () {
    testWidgets('opens on today, not wherever the day was left', (
      tester,
    ) async {
      // selectedDayProvider is global and sticky, and Insights can now push
      // it weeks back (#32). Home's drill-down is of Home's recent list, so
      // it means today.
      //
      // On a tall screen, so the link is on it at every hour: see the note
      // on `tall` below.
      await pumpHome(tester, size: const Size(390, 1600), withRouter: true);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(HomeScreen)),
      );
      container.read(selectedDayProvider.notifier).setDay(DateTime(2026, 7, 4));

      await tester.tap(find.byKey(const ValueKey('home-more-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('home-menu-timeline')));
      // The menu acts once it has closed.
      await tester.pumpAndSettle();
      expect(find.text('timeline page'), findsOneWidget);

      final day = container.read(selectedDayProvider);
      final now = DateTime.now();
      expect(day, DateTime(now.year, now.month, now.day));
    });
  });

  group('the pumping action', () {
    testWidgets('is the pump row\'s icon, there before the first session', (
      tester,
    ) async {
      // With the log buttons gone, the row has to be there to log the first
      // session from, not wait for one.
      await pumpHome(tester);
      expect(rowLabel('PUMP'), findsOneWidget);
      await tester.tap(find.byTooltip('Log pump'));
      await tester.pumpAndSettle();
      expect(find.text('Log pumping'), findsOneWidget);
    });
  });

  group('what the Today toggle shows', () {
    /// The toggle's own segment. "Today" is also the label on the summary
    /// row above, so a bare text finder matches two widgets.
    Finder segment(String label) => find.descendant(
      of: find.byType(SegmentedButton<HomeActivityScope>),
      matching: find.text(label),
    );

    // A tall screen for every one here, since all of them reach for the
    // list or its toggle, which start below the status card. The fixture's times follow the real clock, so the
    // card's text — the next-feed chip, the clock times — changes with the
    // hour, and in the test font (every glyph a full em wide) some of it
    // wraps at some hours and not others. On a phone-height screen the card
    // then sometimes pushed the list past the bottom, where a lazy list
    // builds nothing, and these failed only at certain times of day.
    const tall = Size(390, 1600);

    testWidgets('Recent is the activity list, with its kind filter', (
      tester,
    ) async {
      await pumpHome(tester, size: tall);
      expect(find.byType(RecentActivityList), findsOneWidget);
      expect(find.byKey(const ValueKey('activity-filter')), findsOneWidget);
      expect(find.byType(DayTimelineStrip), findsNothing);
    });

    testWidgets('Today is the day charts instead', (tester) async {
      // The same two the Insights day view draws, so a glance at how today
      // has gone does not cost a tab change.
      await pumpHome(
        tester,
        size: tall,
        prefs: {'home_activity_scope': 'today'},
      );
      expect(find.byType(DayTimelineStrip), findsOneWidget);
      expect(find.byType(DiaperMixBar), findsOneWidget);
      expect(find.byType(RecentActivityList), findsNothing);
      // The charts have nothing to filter by kind.
      expect(find.byKey(const ValueKey('activity-filter')), findsNothing);
    });

    testWidgets('the toggle swaps one for the other', (tester) async {
      await pumpHome(tester, size: tall);
      expect(find.byType(RecentActivityList), findsOneWidget);

      await tester.tap(segment('Today'));
      await tester.pump();
      expect(find.byType(DayTimelineStrip), findsOneWidget);
      expect(find.byType(RecentActivityList), findsNothing);

      await tester.tap(segment('Recent'));
      await tester.pump();
      expect(find.byType(RecentActivityList), findsOneWidget);
      expect(find.byType(DayTimelineStrip), findsNothing);
    });

    testWidgets('the charts show what was logged today', (tester) async {
      await pumpHome(
        tester,
        size: tall,
        prefs: {'home_activity_scope': 'today'},
      );
      // The fixture is a bottle, some solids, a diaper and a pump, all today.
      expect(find.text('2 feeds'), findsOneWidget);
      expect(find.text('1 diaper'), findsOneWidget);
      expect(find.text('1 pump'), findsOneWidget);
    });

    testWidgets('and the counts are not repeated above them', (tester) async {
      // The summary row used to carry the same numbers a centimetre higher.
      // Its volumes stay — no legend carries millilitres.
      await pumpHome(
        tester,
        size: tall,
        prefs: {'home_activity_scope': 'today'},
      );
      expect(find.text('2 feeds'), findsOneWidget, reason: 'legend only');
      expect(find.text('1 diapers'), findsNothing);
      // Any space: a row's Today total holds each figure together with
      // non-breaking ones (#80).
      expect(find.textContaining(RegExp(r'fl\soz')), findsWidgets);
    });

    testWidgets('and the day\'s totals are on the rows, not a line of '
        'their own', (tester) async {
      // Moved onto the feed and pump rows, beside the clock time, as the
      // diaper row has its counts. The counts are the rows' FEED #2 and
      // DIAPER #1.
      await pumpHome(tester, size: tall);
      expect(find.text('2 feeds'), findsNothing);
      expect(find.text('1 diapers'), findsNothing);
      expect(find.textContaining('Today: '), findsNWidgets(2));
    });

    testWidgets('and cope with a day that has not started', (tester) async {
      await pumpHome(
        tester,
        withData: false,
        prefs: {'home_activity_scope': 'today'},
      );
      expect(find.text('Nothing logged on this day.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the choice is remembered', (tester) async {
      await pumpHome(tester, size: tall);
      await tester.tap(segment('Today'));
      await tester.pump();

      final stored = await SharedPreferences.getInstance();
      expect(stored.getString('home_activity_scope'), 'today');
    });
  });

  group('the stored scope', () {
    test('falls back on a value it does not know', () {
      expect(HomeActivityScope.fromName('fortnight'), HomeActivityScope.recent);
    });
  });

  group('the list controls stay put', () {
    /// Enough entries to scroll well past the header's original position.
    List<FeedingEvent> manyFeeds() => [
      for (var i = 0; i < 30; i++)
        FeedingEvent(
          id: 'f$i',
          type: FeedingType.bottle,
          startTime: now.subtract(Duration(minutes: 30 * (i + 1))),
          amountMl: 100 + i.toDouble(),
        ),
    ];

    testWidgets('the toggle and filters are still there after scrolling', (
      tester,
    ) async {
      // Home is one scroll view, so without pinning these disappear the
      // moment you start reading the list — which is exactly when you want
      // to change what it shows.
      await pumpHome(tester, feedings: manyFeeds(), withData: false);
      final toggle = find.byType(SegmentedButton<HomeActivityScope>);
      final before = tester.getTopLeft(toggle).dy;

      await tester.drag(find.byType(CustomScrollView), const Offset(0, -2000));
      await tester.pumpAndSettle();

      expect(toggle, findsOneWidget, reason: 'the toggle scrolled away');
      expect(find.byKey(const ValueKey('activity-filter')), findsOneWidget);
      expect(
        tester.getTopLeft(toggle).dy,
        lessThanOrEqualTo(before),
        reason: 'it should have stopped, not kept moving',
      );
    });

    testWidgets('the rows underneath still scroll', (tester) async {
      await pumpHome(tester, feedings: manyFeeds(), withData: false);
      final last = find.text('129 ml (4.4 fl oz)');
      expect(last, findsNothing);

      // Scrolled until it appears rather than dragged a fixed distance. The
      // list is lazy, so whether one particular row has been built depends on
      // the height of everything above it — and a fixed 3000 quietly stopped
      // reaching the bottom row when that height changed.
      await tester.scrollUntilVisible(
        last,
        400,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      expect(last, findsOneWidget);
    });

    testWidgets('the pinned block fits its own height at every text size', (
      tester,
    ) async {
      // The delegate is handed a number before it lays anything out. Too
      // small overflows; too large fails the sliver's geometry check. Both
      // have happened.
      for (final scale in [1.0, 1.3, 1.5, 2.0]) {
        await pumpHome(
          tester,
          feedings: manyFeeds(),
          withData: false,
          textScale: scale,
        );
        expect(tester.takeException(), isNull, reason: 'at ${scale}x');
      }
    });

    testWidgets('Today pins the toggle without a filter bar', (tester) async {
      await pumpHome(tester, prefs: {'home_activity_scope': 'today'});
      // Late in the day Today's charts are full enough to push the toggle
      // below a phone's fold, which is fine: it is reached by scrolling and
      // then stays. This is about what the pinned header holds, so scroll
      // to it first rather than depend on the hour the test runs at.
      await tester.scrollUntilVisible(
        find.byType(SegmentedButton<HomeActivityScope>),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.byType(SegmentedButton<HomeActivityScope>), findsOneWidget);
      expect(find.byKey(const ValueKey('activity-filter')), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('the clock in the corner', () {
    testWidgets('is in the app bar, where the companion used to be', (
      tester,
    ) async {
      // Wide enough to have room for it — a phone does not, and there is a
      // test for that below.
      await pumpHome(tester, size: const Size(834, 1194));

      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.byType(DayTimeLabel),
        ),
        findsOneWidget,
      );
      // Concrete, never "Today" — a clock has no use for that.
      expect(
        find.descendant(
          of: find.byType(DayTimeLabel),
          matching: find.text('Today'),
        ),
        findsNothing,
      );
    });

    testWidgets('gives way on a phone, so the name is readable', (
      tester,
    ) async {
      // What the report showed: three things wanted the bar, only the name
      // was flexible, and it was down to 10pt with "Jonathan" rendering as
      // "J…". The clock goes, and it is the right one to lose — iOS shows
      // the time a few points above the bar anyway.
      await pumpHome(tester, size: const Size(390, 844));

      expect(find.byType(DayTimeLabel), findsNothing);
      expect(
        tester.getRect(find.byType(BabySwitcher)).width,
        greaterThan(AppBarRoom.nameFloor),
      );
    });

    testWidgets('stays inside a bar whose height does not scale', (
      tester,
    ) async {
      // The risk in the move. An AppBar is kToolbarHeight whatever the
      // reader's text size, and this is two lines of text in it — so it is
      // scaled down to fit rather than allowed to overflow.
      for (final scale in [1.0, 1.5, 2.0]) {
        await pumpHome(tester, textScale: scale, size: const Size(834, 1194));
        expect(tester.takeException(), isNull, reason: 'at $scale');

        final bar = tester.getRect(find.byType(AppBar));
        final clock = tester.getRect(find.byType(DayTimeLabel));
        expect(
          clock.height,
          lessThanOrEqualTo(bar.height),
          reason: 'at $scale',
        );
      }
    });
  });

  group('the activity list', () {
    testWidgets('heads each day, and gives rows only their time', (
      tester,
    ) async {
      // It mixed "1:44 AM" with "Nov 12, 11:29 PM", leaving midnight to be
      // worked out. A heading says where each day starts instead.
      final yesterday = midnight.subtract(const Duration(hours: 2));
      await pumpHome(
        tester,
        size: const Size(390, 2400),
        diapers: [
          ...fixtureDiapers,
          DiaperEvent(id: 'y', type: DiaperType.wet, time: yesterday),
        ],
      );

      final today = find.text('Today').last;
      final before = find.text('Yesterday');
      expect(before, findsOneWidget);
      expect(
        tester.getRect(before).top,
        greaterThan(tester.getRect(today).bottom),
      );
      final clock = TimeOfDay.fromDateTime(
        yesterday,
      ).format(tester.element(before));
      expect(find.text(clock), findsOneWidget);
      // No date on the row: the heading says it.
      expect(find.textContaining(RegExp(r'^[A-Z][a-z]{2} \d+,')), findsNothing);
    });
  });

  group('the ⋮ menu', () {
    testWidgets('holds Timeline, Nursery mode and Settings', (tester) async {
      await pumpHome(tester);
      // Off the bar and the list header, now they are in the menu.
      expect(find.byTooltip('Settings'), findsNothing);
      expect(find.byTooltip('Full timeline'), findsNothing);
      expect(find.byTooltip('Nursery mode'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('home-more-menu')));
      await tester.pumpAndSettle();
      for (final key in [
        'home-menu-timeline',
        'home-menu-nursery',
        'open-settings',
      ]) {
        expect(find.byKey(ValueKey(key)), findsOneWidget, reason: key);
      }
    });

    testWidgets('and its Settings opens Settings', (tester) async {
      await pumpHome(tester, withRouter: true);
      await tester.tap(find.byKey(const ValueKey('home-more-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('open-settings')));
      await tester.pumpAndSettle();
      expect(find.text('settings page'), findsOneWidget);
    });

    testWidgets('and the list header still fits at 200% text', (tester) async {
      await pumpHome(tester, size: const Size(390, 4000), textScale: 2.0);
      expect(tester.takeException(), isNull);
    });
  });
}
