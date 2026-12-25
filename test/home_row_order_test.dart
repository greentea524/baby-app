import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:baby_app/core/auth/auth_providers.dart';
import 'package:baby_app/core/theme/theme_mode_provider.dart';
import 'package:baby_app/data/models/baby.dart';
import 'package:baby_app/data/repositories/repository_providers.dart';
import 'package:baby_app/features/home/home_prefs.dart';
import 'package:baby_app/features/home/home_screen.dart';
import 'package:baby_app/features/home/home_status_card.dart';
import 'package:baby_app/features/settings/home_row_order_screen.dart';

/// The household's order for Home's rows.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('the stored order', () {
    List<HomeRow> read(List<String>? names) =>
        HomeRowOrderNotifier.normalize(names);

    test('is feed, diaper, pump, fridge, then sleep until changed', () {
      expect(read(null), [
        HomeRow.feed,
        HomeRow.diaper,
        HomeRow.pump,
        HomeRow.fridge,
        HomeRow.sleep,
      ]);
    });

    test('drops names it does not know, and repeats', () {
      expect(
        read(['sleep', 'nope', 'feed', 'sleep', 'diaper', 'pump', 'fridge']),
        [
          HomeRow.sleep,
          HomeRow.feed,
          HomeRow.diaper,
          HomeRow.pump,
          HomeRow.fridge,
        ],
      );
    });

    test(
      'puts a row it has never seen after the one it follows by default',
      () {
        // An order saved before sleep existed.
        expect(read(['diaper', 'feed', 'fridge', 'pump']), [
          HomeRow.diaper,
          HomeRow.feed,
          HomeRow.fridge,
          HomeRow.sleep,
          HomeRow.pump,
        ]);
        expect(read(['fridge', 'pump', 'sleep', 'diaper']).first, HomeRow.feed);
      },
    );
  });

  final baby = Baby(
    id: 'baby1',
    name: 'Ada',
    birthDate: DateTime(2026, 2, 1),
    ownerUid: 'alice',
    members: const {'alice': CaregiverRole.owner},
  );

  Future<ProviderContainer> pump(
    WidgetTester tester,
    Widget screen, {
    Map<String, Object> prefs = const {},
  }) async {
    SharedPreferences.setMockInitialValues(prefs);
    final stored = await SharedPreferences.getInstance();
    tester.view.physicalSize = const Size(390, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(stored),
        authStateProvider.overrideWith((ref) => Stream.value(null)),
        babiesStreamProvider.overrideWith((ref) => Stream.value([baby])),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(home: screen),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  /// The row labels on Home's card, top to bottom.
  List<String> rowsOnHome(WidgetTester tester) {
    const labels = ['FEED', 'DIAPER', 'SLEEP', 'PUMP', 'FRIDGE'];
    final found = <(double, String)>[];
    for (final l in labels) {
      final f = find.descendant(
        of: find.byType(HomeStatusCard),
        matching: find.text(l),
      );
      if (f.evaluate().isNotEmpty) found.add((tester.getTopLeft(f).dy, l));
    }
    found.sort((a, b) => a.$1.compareTo(b.$1));
    return [for (final (_, l) in found) l];
  }

  final now = DateTime(2026, 12, 5, 12);

  testWidgets('Home puts sleep after the fridge by default', (tester) async {
    await pump(tester, HomeScreen(now: now));
    expect(rowsOnHome(tester), ['FEED', 'DIAPER', 'PUMP', 'FRIDGE', 'SLEEP']);
  });

  testWidgets('Home follows a stored order', (tester) async {
    await pump(
      tester,
      HomeScreen(now: now),
      prefs: {
        'home_row_order': ['sleep', 'diaper', 'feed', 'fridge', 'pump'],
      },
    );
    expect(rowsOnHome(tester), ['SLEEP', 'DIAPER', 'FEED', 'FRIDGE', 'PUMP']);
  });

  testWidgets('a hidden row keeps its place, and stays off Home', (
    tester,
  ) async {
    await pump(
      tester,
      HomeScreen(now: now),
      prefs: {
        'show_pumping_action': false,
        'home_row_order': ['pump', 'sleep', 'feed', 'diaper', 'fridge'],
      },
    );
    expect(rowsOnHome(tester), ['SLEEP', 'FEED', 'DIAPER', 'FRIDGE']);
  });

  group('the Home rows screen', () {
    testWidgets('moves a row by its handle, saves it, and resets', (
      tester,
    ) async {
      final container = await pump(tester, const HomeRowOrderScreen());
      final reset = find.byKey(const ValueKey('home-rows-reset'));
      expect(tester.widget<TextButton>(reset).onPressed, isNull);

      // Sleep, from the bottom to the top.
      final handle = find.descendant(
        of: find.byKey(const ValueKey('home-row-sleep')),
        matching: find.byIcon(Icons.drag_handle),
      );
      final gesture = await tester.startGesture(tester.getCenter(handle));
      await gesture.moveBy(const Offset(0, -400), timeStamp: Duration.zero);
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();

      expect(container.read(homeRowOrderProvider).first, HomeRow.sleep);
      final stored = await SharedPreferences.getInstance();
      expect(stored.getStringList('home_row_order')!.first, 'sleep');

      await tester.tap(reset);
      await tester.pumpAndSettle();
      expect(
        container.read(homeRowOrderProvider),
        HomeRowOrderNotifier.defaultOrder,
      );
      expect(stored.getStringList('home_row_order'), isNull);
    });

    testWidgets('says which rows are switched off', (tester) async {
      await pump(
        tester,
        const HomeRowOrderScreen(),
        prefs: {'show_sleep': false},
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('home-row-sleep')),
          matching: find.textContaining('Hidden'),
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Hidden'), findsOneWidget);
    });
  });
}
