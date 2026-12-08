import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:baby_app/core/auth/auth_providers.dart';
import 'package:baby_app/core/theme/theme_mode_provider.dart';
import 'package:baby_app/data/models/appointment.dart';
import 'package:baby_app/data/models/baby.dart';
import 'package:baby_app/data/models/feeding_event.dart';
import 'package:baby_app/data/models/pumping_event.dart';
import 'package:baby_app/data/repositories/repository_providers.dart';
import 'package:baby_app/features/appointments/next_appointment_button.dart';
import 'package:baby_app/features/home/baby_switcher.dart';
import 'package:baby_app/features/home/home_screen.dart';
import 'package:baby_app/features/home/home_status_card.dart';

/// Home, made quieter: empty rows as one line, no alert dot beside a row
/// that is already tinted, and the drop-off an icon in the bar.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final now = DateTime(2026, 12, 5, 12);
  final baby = Baby(
    id: 'baby1',
    name: 'Ada',
    birthDate: DateTime(2026, 2, 1),
    ownerUid: 'alice',
    members: const {'alice': CaregiverRole.owner},
  );

  Future<void> pump(
    WidgetTester tester, {
    List<FeedingEvent> feeds = const [],
    List<PumpingEvent> pumps = const [],
    List<Appointment> appointments = const [],
    Map<String, Object> prefs = const {},
    double textScale = 1,
    Size size = const Size(390, 1400),
  }) async {
    // A fresh scope each time, so a second pump does not keep the first's
    // data.
    await tester.pumpWidget(const SizedBox());
    SharedPreferences.setMockInitialValues(Map.of(prefs));
    final stored = await SharedPreferences.getInstance();
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(stored),
          authStateProvider.overrideWith((ref) => Stream.value(null)),
          babiesStreamProvider.overrideWith((ref) => Stream.value([baby])),
          recentFeedingsProvider.overrideWith((ref) => Stream.value(feeds)),
          recentPumpingProvider.overrideWith((ref) => Stream.value(pumps)),
          appointmentsProvider.overrideWith(
            (ref) => Stream.value(appointments),
          ),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(textScale)),
              child: HomeScreen(now: now),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder onCard(Finder f) =>
      find.descendant(of: find.byType(HomeStatusCard), matching: f);

  group('a row with nothing in it', () {
    testWidgets('is one line: the label beside what it says', (tester) async {
      // Wide, because the test font's letters are far wider than a real
      // font's: on a phone they would wrap here and not in the app.
      await pump(tester, size: const Size(700, 1400));
      final label = tester.getRect(onCard(find.text('PUMP')));
      final words = tester.getRect(onCard(find.text('No sessions yet')));
      expect(words.left, greaterThan(label.right));
      expect((words.center.dy - label.center.dy).abs(), lessThan(4));
    });

    testWidgets('is shorter than a row with a reading', (tester) async {
      double card() => tester.getSize(find.byType(HomeStatusCard)).height;
      await pump(tester);
      final withEmpty = card();
      await pump(
        tester,
        pumps: [
          PumpingEvent(
            id: 'p',
            time: now.subtract(const Duration(hours: 1)),
            amountMl: 90,
          ),
        ],
      );
      // The same card, with only the pump row's reading added.
      expect(withEmpty, lessThan(card() - 10));
    });

    testWidgets('keeps its log icon', (tester) async {
      await pump(tester);
      expect(find.byTooltip('Log pump'), findsOneWidget);
    });

    testWidgets('fits a small phone at 200% text', (tester) async {
      await pump(tester, textScale: 2, size: const Size(320, 640));
      expect(tester.takeException(), isNull);
      expect(onCard(find.text('No sessions yet')), findsOneWidget);
    });

    testWidgets(
      'shows Tap to log and tapping empty row text opens quick log (#53)',
      (tester) async {
        await pump(tester);
        expect(onCard(find.text('Tap to log')), findsWidgets);

        await tester.tap(onCard(find.text('No feeds yet')));
        await tester.pumpAndSettle();
        expect(find.text('Bottle'), findsWidgets);

        await pump(tester);
        await tester.tap(onCard(find.text('No changes yet')));
        await tester.pumpAndSettle();
        expect(find.text('Wet'), findsOneWidget);
      },
    );
  });

  testWidgets('drop-off button hides when switched off (#53)', (tester) async {
    await pump(tester, prefs: {'show_drop_off': false});
    expect(find.byKey(const ValueKey('drop-off')), findsNothing);
  });

  testWidgets('an overdue row is tinted, with no dot beside its label', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pump(
      tester,
      feeds: [
        FeedingEvent(
          id: 'f',
          type: FeedingType.bottle,
          startTime: now.subtract(const Duration(hours: 4)),
          amountMl: 120,
        ),
      ],
    );
    expect(
      find.byWidgetPredicate(
        (w) => w is AlertRowMark && (w.state?.isPast ?? false),
      ),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('alert-dot')), findsNothing);
    semantics.dispose();
  });

  testWidgets('the drop-off is an icon in the bar, not a row under it', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text('Drop off'), findsNothing);
    expect(tester.widget<AppBar>(find.byType(AppBar)).bottom, isNull);
    final icon = find.byKey(const ValueKey('drop-off'));
    expect(
      find.descendant(of: find.byType(AppBar), matching: icon),
      findsOneWidget,
    );
    // Out of the ⋮ menu, now it is in sight.
    await tester.tap(find.byKey(const ValueKey('home-more-menu')));
    await tester.pumpAndSettle();
    expect(find.text('Drop off'), findsNothing);
    await tester.tapAt(const Offset(5, 700));
    await tester.pumpAndSettle();
    await tester.tap(icon);
    await tester.pumpAndSettle();
    expect(find.text('Who has the baby'), findsOneWidget);
  });

  group('the header', () {
    final visit = [
      Appointment(id: 'a', at: DateTime(2027, 1, 25, 9, 15), title: '6 month'),
    ];

    testWidgets('starts the name on the line the card starts on', (
      tester,
    ) async {
      await pump(tester, appointments: visit, size: const Size(440, 900));
      final switcher = tester.getRect(find.byType(BabySwitcher));
      final card = tester.getRect(find.byType(HomeStatusCard));
      // The switcher's content sits 8 inside its own edge; the card's, 16.
      expect(switcher.left + 8, moreOrLessEquals(card.left + 16, epsilon: 1));
    });

    testWidgets('puts the next visit in the bar, with no row under it', (
      tester,
    ) async {
      await pump(tester, appointments: visit, size: const Size(440, 900));
      expect(tester.widget<AppBar>(find.byType(AppBar)).bottom, isNull);
      final icon = find.byKey(const ValueKey('next-appointment'));
      expect(icon, findsOneWidget);
      // Before the gear.
      expect(
        tester.getCenter(icon).dx,
        lessThan(
          tester.getCenter(find.byKey(const ValueKey('open-settings'))).dx,
        ),
      );
      expect(find.textContaining('6 month'), findsNothing);
    });

    testWidgets('no visit, still the calendar into Visits', (tester) async {
      await pump(tester);
      expect(find.byType(NextAppointmentIcon), findsOneWidget);
      expect(find.byTooltip('Visits'), findsOneWidget);
    });

    testWidgets('fits the bar at every text size', (tester) async {
      for (final scale in [1.0, 1.3, 2.0]) {
        await pump(
          tester,
          appointments: visit,
          textScale: scale,
          size: const Size(440, 1400),
        );
        expect(tester.takeException(), isNull, reason: 'at $scale');
      }
    });

    testWidgets('leaves the name room on a small phone', (tester) async {
      // 130%, not 200%: at 200% the test font's wide letters overflow the
      // activity header on a 320 screen, with or without a visit.
      await pump(
        tester,
        appointments: visit,
        textScale: 1.3,
        size: const Size(320, 1400),
      );
      expect(tester.takeException(), isNull);
      final switcher = tester.getRect(find.byType(BabySwitcher));
      final icon = tester.getRect(
        find.byKey(const ValueKey('next-appointment')),
      );
      expect(switcher.right, lessThanOrEqualTo(icon.left + 0.5));
      expect(find.text('Ada'), findsOneWidget);
    });
  });
}
