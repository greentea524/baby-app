import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:baby_app/core/auth/auth_providers.dart';
import 'package:baby_app/core/theme/theme_mode_provider.dart';
import 'package:baby_app/data/models/fridge_bottle.dart';
import 'package:baby_app/data/repositories/repository_providers.dart';
import 'package:baby_app/features/common/banded_track.dart';
import 'package:baby_app/features/common/detail_pill.dart';
import 'package:baby_app/features/fridge/bottle_gauge.dart';
import 'package:baby_app/features/fridge/fridge_button.dart';
import 'package:baby_app/features/home/home_status_card.dart';

import 'support/row_alert.dart';

/// The fridge row on the Home status card: what is in it, and the
/// way in. Its own row rather than a button on the pump row, where it was.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final now = DateTime(2026, 10, 4, 14);

  FridgeBottle bottle(String id, int hoursAgo, double ml) => FridgeBottle(
    id: id,
    filledAt: now.subtract(Duration(hours: hoursAgo)),
    amountMl: ml,
  );

  Future<void> pumpCard(
    WidgetTester tester, {
    List<FridgeBottle> bottles = const [],
    Map<String, Object> prefs = const {},
    double textScale = 1.0,
  }) async {
    SharedPreferences.setMockInitialValues({'unit_system': 'metric', ...prefs});
    final stored = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(stored),
          authStateProvider.overrideWith((ref) => Stream.value(null)),
          recentFeedingsProvider.overrideWith((ref) => Stream.value([])),
          recentDiapersProvider.overrideWith((ref) => Stream.value([])),
          recentPumpingProvider.overrideWith((ref) => Stream.value([])),
          fridgeBottlesProvider.overrideWith((ref) => Stream.value(bottles)),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(textScale)),
              child: Scaffold(
                body: SingleChildScrollView(child: HomeStatusCard(now: now)),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// The warning colour of the row (its tint), or null for none. The
  /// only row in these fixtures that can have one.
  Color? dot(WidgetTester tester) => rowAlertInk(tester, find.text('FRIDGE'));

  testWidgets('says how many and how much, with the way in', (tester) async {
    await pumpCard(tester, bottles: [bottle('a', 5, 90), bottle('b', 2, 60)]);
    expect(find.text('FRIDGE'), findsOneWidget);
    expect(find.text('2 bottles · 150\u00a0ml'), findsOneWidget);
    // Drawn as well as counted, up to three: one small bottle each.
    expect(find.byKey(const ValueKey('home-bottle-a')), findsOneWidget);
    expect(find.byKey(const ValueKey('home-bottle-b')), findsOneWidget);
    // The way in is a pill at the label's end: no second fridge beside the
    // row's own icon.
    final open = find.byKey(const ValueKey('fridge-open'));
    expect(open, findsOneWidget);
    expect(find.descendant(of: open, matching: find.text('Open')), findsOne);
    expect(find.byType(DetailPill), findsOneWidget);
    expect(find.byIcon(FridgeButton.icon), findsOneWidget);
    expect(tester.widget<DetailPill>(open).semanticLabel, 'In the fridge');
    expect(
      tester.getRect(open).center.dy,
      closeTo(tester.getRect(find.text('FRIDGE')).center.dy, 8),
    );
    expect(dot(tester), isNull);
  });

  testWidgets('is there without pumping, and says when it is empty', (
    tester,
  ) async {
    // Formula and whole milk go in the fridge too, so a household that
    // never pumps still has one — and "Empty" is an answer.
    await pumpCard(tester);
    expect(find.text('Empty'), findsOneWidget);
    expect(find.byKey(const ValueKey('fridge-open')), findsOneWidget);
  });

  testWidgets('and is gone with the fridge switched off', (tester) async {
    await pumpCard(
      tester,
      bottles: [bottle('a', 5, 90)],
      prefs: {'show_fridge': false},
    );
    expect(find.text('FRIDGE'), findsNothing);
    expect(find.byKey(const ValueKey('fridge-open')), findsNothing);
  });

  testWidgets('names the most pressing bottle, and turns amber then purple', (
    tester,
  ) async {
    await pumpCard(tester, bottles: [bottle('a', 50, 90), bottle('b', 2, 60)]);
    expect(find.text('1 is 2+ days old'), findsOneWidget);
    final context = tester.element(find.text('FRIDGE'));
    expect(dot(tester), warningInks(context).soon);

    await tester.pumpWidget(const SizedBox());
    await pumpCard(
      tester,
      bottles: [bottle('a', 100, 90), bottle('b', 80, 60)],
    );
    // Past drink-by outranks merely old, and is the fridge's "late".
    expect(find.text('1 is past drink-by'), findsOneWidget);
    final again = tester.element(find.text('FRIDGE'));
    expect(dot(tester), warningInks(again).late);
  });

  testWidgets('has the bottle up next, to feed from there', (tester) async {
    await pumpCard(
      tester,
      bottles: [
        bottle('a', 9, 60),
        bottle('b', 2, 90).queued(now.subtract(const Duration(minutes: 5))),
      ],
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('up-next-finished')),
        matching: find.textContaining('Finished · 90'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('is a filled button, and marks its bottle, first in the row', (
    tester,
  ) async {
    // Reported in review: in the countdowns' tint and width it read as one
    // of them, and nothing said which bottle it meant.
    await pumpCard(
      tester,
      bottles: [
        bottle('a', 9, 60),
        bottle('b', 2, 90).queued(now.subtract(const Duration(minutes: 5))),
      ],
    );
    final button = tester.widget<FilledButton>(
      find.byKey(const ValueKey('up-next-finished')),
    );
    final scheme = Theme.of(
      tester.element(find.byKey(const ValueKey('up-next-finished'))),
    ).colorScheme;
    expect(
      button
          .defaultStyleOf(
            tester.element(find.byKey(const ValueKey('up-next-finished'))),
          )
          .backgroundColor
          ?.resolve({}),
      scheme.primary,
    );
    double x(String id) =>
        tester.getRect(find.byKey(ValueKey('home-bottle-$id'))).left;
    expect(x('b'), lessThan(x('a')));
    final marker = tester.getRect(
      find.byKey(const ValueKey('home-bottle-up-next')),
    );
    expect(marker.left, x('b'));
  });

  group('the up next button', () {
    Future<(Rect, Rect)> place(
      WidgetTester tester, {
      required Size size,
      double textScale = 1.0,
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await pumpCard(
        tester,
        bottles: [
          bottle('a', 9, 120).queued(now.subtract(const Duration(minutes: 5))),
          for (var i = 0; i < 3; i++) bottle('b$i', 5 - i, 60),
        ],
        textScale: textScale,
      );
      expect(tester.takeException(), isNull);
      return (
        tester.getRect(find.byKey(const ValueKey('home-bottle-b2'))),
        tester.getRect(find.byKey(const ValueKey('up-next-finished'))),
      );
    }

    testWidgets('stands at the right of the bottles, on their line', (
      tester,
    ) async {
      // Wider than a phone: test text is wider than the real font.
      final (last, button) = await place(tester, size: const Size(560, 900));
      expect(button.left, greaterThan(last.right));
      expect(button.center.dy, closeTo(last.center.dy, 6));
      // Its right edge under Open's.
      final open = tester.getRect(find.byKey(const ValueKey('fridge-open')));
      expect(button.right, closeTo(open.right, 1));
    });

    testWidgets('goes under them where there is no room', (tester) async {
      final (last, button) = await place(
        tester,
        size: const Size(320, 900),
        textScale: 2.0,
      );
      expect(button.top, greaterThanOrEqualTo(last.bottom));
    });

    testWidgets('says up next in full to a screen reader', (tester) async {
      final handle = tester.ensureSemantics();
      await place(tester, size: const Size(560, 900));
      expect(
        find.bySemanticsLabel(RegExp('Finished up next · 120')),
        findsOneWidget,
      );
      handle.dispose();
    });
  });

  testWidgets('says it shorter on a tile, where the amount was cut off', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpCard(
      tester,
      bottles: [
        bottle('a', 9, 120).queued(now.subtract(const Duration(minutes: 5))),
      ],
      prefs: {'home_style': 'tiles'},
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('up-next-finished')),
        matching: find.text('Fed 120 ml'),
      ),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(RegExp('Fed 120 ml · up next')),
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets('but no such button without one up next', (tester) async {
    await pumpCard(tester, bottles: [bottle('a', 9, 60)]);
    expect(find.byKey(const ValueKey('up-next-finished')), findsNothing);
    expect(find.byKey(const ValueKey('home-bottle-up-next')), findsNothing);
  });

  testWidgets('says one bottle as one', (tester) async {
    await pumpCard(tester, bottles: [bottle('a', 5, 90)]);
    expect(find.byKey(const ValueKey('home-bottle-a')), findsOneWidget);
    expect(find.text('1 bottle · 90\u00a0ml'), findsOneWidget);
  });

  testWidgets('draws three, oldest first', (tester) async {
    await pumpCard(
      tester,
      bottles: [
        bottle('new', 1, 60),
        bottle('old', 9, 90),
        bottle('mid', 5, 30),
      ],
    );
    double x(String id) =>
        tester.getRect(find.byKey(ValueKey('home-bottle-$id'))).left;
    expect(x('old'), lessThan(x('mid')));
    expect(x('mid'), lessThan(x('new')));
    expect(find.text('3 bottles · 180\u00a0ml'), findsOneWidget);
  });

  testWidgets('draws up to six, four or more under the headline', (
    tester,
  ) async {
    await pumpCard(
      tester,
      bottles: [for (var i = 0; i < 6; i++) bottle('b$i', 6 - i, 60)],
    );
    expect(find.text('6 bottles · 360\u00a0ml'), findsOneWidget);
    expect(find.byType(BottleGauge), findsNWidgets(6));
    // Under the count rather than beside it, oldest first.
    final headline = tester.getRect(find.text('6 bottles · 360\u00a0ml'));
    final first = tester.getRect(find.byKey(const ValueKey('home-bottle-b0')));
    final last = tester.getRect(find.byKey(const ValueKey('home-bottle-b5')));
    expect(first.top, greaterThan(headline.bottom));
    expect(first.left, lessThan(last.left));
  });

  testWidgets('but past six, gives only the count', (tester) async {
    await pumpCard(
      tester,
      bottles: [for (var i = 0; i < 7; i++) bottle('b$i', i + 1, 60)],
    );
    expect(find.text('7 bottles · 420\u00a0ml'), findsOneWidget);
    expect(find.byType(BottleGauge), findsNothing);
  });

  testWidgets('six fit a small phone at large text', (tester) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await pumpCard(
      tester,
      bottles: [for (var i = 0; i < 6; i++) bottle('b$i', i + 1, 90)],
      textScale: 2.0,
    );
    expect(tester.takeException(), isNull);
    expect(find.byType(BottleGauge), findsNWidgets(6));
  });

  testWidgets('and fits a small phone at large text', (tester) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await pumpCard(
      tester,
      bottles: [bottle('a', 5, 90), bottle('b', 3, 60), bottle('c', 2, 120)],
      textScale: 2.0,
    );
    expect(tester.takeException(), isNull);
    expect(find.byType(BottleGauge), findsNWidgets(3));
  });
}
