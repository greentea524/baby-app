import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:baby_app/core/auth/auth_providers.dart';
import 'package:baby_app/core/theme/theme_mode_provider.dart';
import 'package:baby_app/data/models/baby.dart';
import 'package:baby_app/data/models/feeding_event.dart';
import 'package:baby_app/data/models/pumping_event.dart';
import 'package:baby_app/data/repositories/repository_providers.dart';
import 'package:baby_app/features/home/home_screen.dart';
import 'package:baby_app/features/home/home_status_card.dart';

/// Home, made quieter: empty rows as one line, no alert dot beside a row
/// that is already tinted, and the drop-off in the ⋮ menu.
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
    double textScale = 1,
    Size size = const Size(390, 1400),
  }) async {
    // A fresh scope each time, so a second pump does not keep the first's
    // data.
    await tester.pumpWidget(const SizedBox());
    SharedPreferences.setMockInitialValues({});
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

  testWidgets('the drop-off is in the ⋮ menu, not a row under the bar', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text('Drop off'), findsNothing);
    expect(tester.widget<AppBar>(find.byType(AppBar)).bottom, isNull);
    await tester.tap(find.byKey(const ValueKey('home-more-menu')));
    await tester.pumpAndSettle();
    expect(find.text('Drop off'), findsOneWidget);
    await tester.tap(find.text('Drop off'));
    await tester.pumpAndSettle();
    expect(find.text('Who has the baby'), findsOneWidget);
  });
}
