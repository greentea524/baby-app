import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:baby_app/core/auth/auth_providers.dart';
import 'package:baby_app/core/theme/theme_mode_provider.dart';
import 'package:baby_app/data/models/fridge_bottle.dart';
import 'package:baby_app/features/fridge/bottle_gauge.dart';
import 'package:baby_app/features/fridge/fridge_order.dart';
import 'package:baby_app/features/home/home_prefs.dart';
import 'package:baby_app/features/settings/settings_screen.dart';

/// Two bottle sizes, small and large, and each bottle drawn as the one it
/// needs.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('the drawing', () {
    Future<void> pumpGauge(
      WidgetTester tester,
      double ml, {
      bool beside = false,
    }) => tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 40,
            height: 80,
            child: BottleGauge(
              amountMl: ml,
              kind: MilkKind.expressed,
              beside: beside,
            ),
          ),
        ),
      ),
    );

    testWidgets('a small bottle beside a large one is drawn smaller', (
      tester,
    ) async {
      await pumpGauge(tester, 90, beside: true);
      expect(find.byKey(const ValueKey('bottle-small')), findsOneWidget);
    });

    testWidgets('but fills its space with no large one about', (tester) async {
      await pumpGauge(tester, 90);
      expect(find.byKey(const ValueKey('bottle-small')), findsNothing);
    });

    testWidgets('a large bottle is always full size, and says so', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpGauge(tester, 180, beside: true);
      expect(find.byKey(const ValueKey('bottle-small')), findsNothing);
      expect(find.bySemanticsLabel('Large, 75% full'), findsOneWidget);
      handle.dispose();
    });
  });

  group('in Settings', () {
    Future<ProviderContainer> pumpSettings(
      WidgetTester tester, {
      Map<String, Object> prefs = const {},
    }) async {
      SharedPreferences.setMockInitialValues({
        'unit_system': 'metric',
        ...prefs,
      });
      final stored = await SharedPreferences.getInstance();
      tester.view.physicalSize = const Size(390, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(stored),
            authStateProvider.overrideWith((ref) => Stream.value(null)),
          ],
          child: const MaterialApp(home: SettingsScreen()),
        ),
      );
      await tester.pumpAndSettle();
      return ProviderScope.containerOf(
        tester.element(find.byType(SettingsScreen)),
      );
    }

    testWidgets('start at 120 and 240 ml', (tester) async {
      final container = await pumpSettings(tester);
      expect(container.read(bottleSizesProvider), defaultBottleSizes);
      expect(
        find.textContaining('Small 120 ml · large 240 ml'),
        findsOneWidget,
      );
    });

    testWidgets('can be picked from the common sizes, or typed', (
      tester,
    ) async {
      final container = await pumpSettings(tester);
      await tester.tap(find.byKey(const ValueKey('bottle-sizes')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, '150 ml'));
      await tester.enterText(
        find.byKey(const ValueKey('bottle-size-large')),
        '270',
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('bottle-sizes-save')));
      await tester.pumpAndSettle();
      expect(container.read(bottleSizesProvider), (
        smallMl: 150.0,
        largeMl: 270.0,
      ));
      expect(
        find.textContaining('Small 150 ml · large 270 ml'),
        findsOneWidget,
      );
    });

    testWidgets('will not save a large size smaller than the small', (
      tester,
    ) async {
      await pumpSettings(tester);
      await tester.tap(find.byKey(const ValueKey('bottle-sizes')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('bottle-size-large')),
        '100',
      );
      await tester.pump();
      expect(
        find.text('The large size must be bigger than the small'),
        findsOneWidget,
      );
      final save = tester.widget<FilledButton>(
        find.byKey(const ValueKey('bottle-sizes-save')),
      );
      expect(save.onPressed, isNull);
    });

    testWidgets('are kept on the device', (tester) async {
      final container = await pumpSettings(
        tester,
        prefs: {'bottle_small_ml': 150.0, 'bottle_large_ml': 260.0},
      );
      expect(container.read(bottleSizesProvider), (
        smallMl: 150.0,
        largeMl: 260.0,
      ));
    });

    testWidgets('go with the fridge when it is switched off', (tester) async {
      await pumpSettings(tester, prefs: {'show_fridge': false});
      expect(find.byKey(const ValueKey('bottle-sizes')), findsNothing);
    });
  });
}
