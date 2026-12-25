import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:baby_app/core/auth/auth_providers.dart';
import 'package:baby_app/core/format/volume_entry.dart';
import 'package:baby_app/core/theme/theme_mode_provider.dart';
import 'package:baby_app/data/models/feeding_event.dart';
import 'package:baby_app/data/models/fridge_bottle.dart';
import 'package:baby_app/data/models/pumping_event.dart';
import 'package:baby_app/data/repositories/repository_providers.dart';
import 'package:baby_app/features/feeding/amount_suggestion_chips.dart';
import 'package:baby_app/features/feeding/amount_suggestion_providers.dart';
import 'package:baby_app/features/feeding/amount_suggestions.dart';
import 'package:baby_app/features/feeding/feeding_quick_log.dart';
import 'package:baby_app/features/pumping/pumping_format.dart';

/// The one-tap amounts under the bottle form's field (#31).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const suggestions = [
    AmountSuggestion(90, AmountSource.bottle),
    AmountSuggestion(120, AmountSource.bottle),
    AmountSuggestion(130, AmountSource.pump),
  ];

  Future<void> pumpChips(
    WidgetTester tester, {
    List<AmountSuggestion> offered = suggestions,
    VolumeUnit unit = VolumeUnit.ml,
    void Function(AmountSuggestion)? onPick,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [bottleAmountSuggestionsProvider.overrideWithValue(offered)],
        child: MaterialApp(
          home: Scaffold(
            body: AmountSuggestionChips(unit: unit, onPick: onPick ?? (_) {}),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('the chips', () {
    testWidgets('hand back exact millilitres, not the rounded label', (
      tester,
    ) async {
      // The label says "4.1"; parsing that back would be 121.3.
      final picked = <double>[];
      await pumpChips(
        tester,
        unit: VolumeUnit.flOz,
        onPick: (s) => picked.add(s.millilitres),
      );
      await tester.tap(find.text('4.1 fl oz'));
      expect(picked, [120]);
    });

    testWidgets('mark the ones on the fridge shelf with the fridge', (
      tester,
    ) async {
      await pumpChips(
        tester,
        offered: const [
          AmountSuggestion(95, AmountSource.pump),
          AmountSuggestion(110, AmountSource.fridge),
          AmountSuggestion(120, AmountSource.bottle),
        ],
      );

      final fridge = find.descendant(
        of: find.widgetWithText(ActionChip, '110 ml'),
        matching: find.byIcon(Icons.kitchen_outlined),
      );
      expect(fridge, findsOneWidget);
      expect(find.byIcon(Icons.kitchen_outlined), findsOneWidget);
      // Told apart from fresh milk, which keeps the pump.
      expect(
        find.descendant(
          of: find.widgetWithText(ActionChip, '95 ml'),
          matching: find.byIcon(PumpingFormat.icon),
        ),
        findsOneWidget,
      );
      expect(find.byTooltip('In the fridge'), findsOneWidget);
    });

    testWidgets('wrap onto a second line rather than overflowing a phone', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      // Fluid ounces make the widest labels.
      await pumpChips(
        tester,
        unit: VolumeUnit.flOz,
        offered: const [
          AmountSuggestion(60, AmountSource.bottle),
          AmountSuggestion(90, AmountSource.bottle),
          AmountSuggestion(120, AmountSource.bottle),
          AmountSuggestion(150, AmountSource.bottle),
          AmountSuggestion(180, AmountSource.pump),
        ],
      );

      expect(find.byType(ActionChip), findsNWidgets(5));
      final rects = tester
          .widgetList<ActionChip>(find.byType(ActionChip))
          .map((c) => tester.getRect(find.byWidget(c)))
          .toList();
      expect(
        rects.every((r) => r.left >= 0 && r.right <= 390),
        isTrue,
        reason: 'every chip stays on screen',
      );
      expect(
        rects.map((r) => r.top).toSet().length,
        greaterThan(1),
        reason: 'five of them need a second line',
      );
    });
  });

  group('in the bottle sheet', () {
    Future<void> openBottleSheet(WidgetTester tester) async {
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
            bottleAmountSuggestionsProvider.overrideWithValue(suggestions),
          ],
          child: MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed: () =>
                        showFeedingQuickLog(context, type: FeedingType.bottle),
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

    String amountText(WidgetTester tester) => tester
        .widget<TextField>(find.widgetWithText(TextField, 'Amount'))
        .controller!
        .text;

    testWidgets('fill the field when tapped', (tester) async {
      await openBottleSheet(tester);
      expect(amountText(tester), isEmpty);
      await tester.tap(find.text('120 ml'));
      await tester.pump();
      expect(amountText(tester), '120');
    });
  });

  group('the feed chooser', () {
    testWidgets('and a breast feed already logged opens to be edited', (
      tester,
    ) async {
      // The form is reached two ways — chosen fresh, or opened on an entry
      // that already exists. This is the second.
      SharedPreferences.setMockInitialValues({});
      final stored = await SharedPreferences.getInstance();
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
                    onPressed: () => showFeedingQuickLog(
                      context,
                      existing: FeedingEvent(
                        id: 'f1',
                        type: FeedingType.breast,
                        startTime: DateTime(2026, 8, 30, 9),
                        durationMinutes: 18,
                      ),
                    ),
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

      expect(find.text('Save changes'), findsOneWidget);
    });
  });

  group('what the provider draws on', () {
    final bottle = FeedingEvent(
      id: 'f',
      type: FeedingType.bottle,
      startTime: DateTime(2026, 8, 30, 6),
      amountMl: 120,
    );
    final freshPump = PumpingEvent(
      id: 'p',
      time: DateTime(2026, 8, 30, 9),
      amountMl: 130,
    );

    Future<List<AmountSuggestion>> suggestionsWith({
      required bool pumpingShown,
      List<FridgeBottle> fridge = const [],
      bool fridgeShown = true,
    }) async {
      SharedPreferences.setMockInitialValues({
        'show_pumping_action': pumpingShown,
        'show_fridge': fridgeShown,
      });
      final stored = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(stored),
          recentFeedingsProvider.overrideWith((ref) => Stream.value([bottle])),
          recentPumpingProvider.overrideWith(
            (ref) => Stream.value([freshPump]),
          ),
          fridgeBottlesProvider.overrideWith((ref) => Stream.value(fridge)),
        ],
      );
      addTearDown(container.dispose);
      // The providers are auto-dispose: a bare read would build and tear
      // down again before the streams ever emit. The pump stream is listened
      // to here whether or not the suggestions want it, so that both have
      // certainly emitted by the time we read — otherwise a missing gate
      // would pass this by reading a pump stream that had not arrived yet
      // rather than one deliberately left out.
      container.listen(bottleAmountSuggestionsProvider, (_, _) {});
      container.listen(recentPumpingProvider, (_, _) {});
      container.listen(fridgeBottlesProvider, (_, _) {});
      await container.read(recentFeedingsProvider.future);
      await container.read(recentPumpingProvider.future);
      await container.read(fridgeBottlesProvider.future);
      return container.read(bottleAmountSuggestionsProvider);
    }

    test('the fridge, alongside the fresh pump', () async {
      expect(
        await suggestionsWith(
          pumpingShown: true,
          fridge: [
            FridgeBottle(
              id: 'b',
              filledAt: DateTime(2026, 8, 30, 7),
              amountMl: 100,
            ),
          ],
        ),
        const [
          AmountSuggestion(100, AmountSource.fridge),
          AmountSuggestion(120, AmountSource.bottle),
          AmountSuggestion(130, AmountSource.pump),
        ],
      );
    });

    test('the fridge even with pumping switched off', () async {
      // A bottle on the shelf is milk in the house — formula, perhaps —
      // whether or not anyone here pumps.
      expect(
        await suggestionsWith(
          pumpingShown: false,
          fridge: [
            FridgeBottle(
              id: 'b',
              filledAt: DateTime(2026, 8, 30, 7),
              amountMl: 150,
              kind: MilkKind.formula,
            ),
          ],
        ),
        const [
          AmountSuggestion(120, AmountSource.bottle),
          AmountSuggestion(150, AmountSource.fridge),
        ],
      );
    });

    test('no fridge chips once the fridge is switched off', () async {
      // And the pump is fresh milk again: nothing is held back as bottled
      // in a fridge that is out of use.
      expect(
        await suggestionsWith(
          pumpingShown: true,
          fridgeShown: false,
          fridge: [
            FridgeBottle(
              id: 'b',
              filledAt: DateTime(2026, 8, 30, 9, 30),
              amountMl: 130,
            ),
          ],
        ),
        const [
          AmountSuggestion(120, AmountSource.bottle),
          AmountSuggestion(130, AmountSource.pump),
        ],
      );
    });

    test('bottles only, once pumping is switched off', () async {
      // Same data either way, so this fails if the gate stops working
      // rather than passing on an empty result.
      expect(await suggestionsWith(pumpingShown: false), const [
        AmountSuggestion(120, AmountSource.bottle),
      ]);
    });
  });
}
