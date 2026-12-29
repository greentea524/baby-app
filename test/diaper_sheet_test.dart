import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:baby_app/core/auth/auth_providers.dart';
import 'package:baby_app/core/theme/theme_mode_provider.dart';
import 'package:baby_app/data/models/diaper_event.dart';
import 'package:baby_app/data/repositories/diaper_repository.dart';
import 'package:baby_app/data/repositories/repository_providers.dart';
import 'package:baby_app/features/diaper/diaper_quick_log.dart';

/// The diaper sheet: whether it was wet, and how much poop there was.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _Diapers diapers;
  setUp(() => diapers = _Diapers());

  Future<void> openSheet(
    WidgetTester tester, {
    DiaperEvent? existing,
    Size size = const Size(390, 844),
  }) async {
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
          diaperRepositoryProvider.overrideWithValue(diapers),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () =>
                      showDiaperQuickLog(context, existing: existing),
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

  Finder answer(String question, String label) => find.descendant(
    of: find.byKey(ValueKey('diaper-$question')),
    matching: find.text(label),
  );

  Future<void> choose(
    WidgetTester tester,
    String question,
    String label,
  ) async {
    await tester.tap(answer(question, label));
    await tester.pumpAndSettle();
  }

  /// What is chosen in a row of answers, by its label, or null for nothing.
  String? chosen(WidgetTester tester, String question) {
    final row = tester.widget<SegmentedButton<Object?>>(
      find.descendant(
        of: find.byKey(ValueKey('diaper-$question')),
        matching: find.byWidgetPredicate((w) => w is SegmentedButton),
      ),
    );
    if (row.selected.isEmpty) return null;
    final segment = row.segments.singleWhere(
      (s) => s.value == row.selected.single,
    );
    return (segment.label! as Text).data;
  }

  Future<DiaperEvent> saved(WidgetTester tester) async {
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();
    return diapers.saved.single;
  }

  DiaperEvent old(DiaperType type, [PoopSize? size]) => DiaperEvent(
    id: 'd1',
    type: type,
    time: DateTime.now().subtract(const Duration(hours: 1)),
    notes: 'green',
    poopSize: size,
  );

  testWidgets('a new one starts as wet with no poop, one tap to save', (
    tester,
  ) async {
    await openSheet(tester);
    expect(chosen(tester, 'pee'), 'Wet');
    expect(chosen(tester, 'poop'), 'None');
    final event = await saved(tester);
    expect((event.type, event.poopSize), (DiaperType.wet, null));
  });

  group('the two answers make the one type an entry is stored with', () {
    for (final (pee, poop, type, size) in [
      ('Wet', 'None', DiaperType.wet, null),
      ('Wet', 'Small', DiaperType.both, PoopSize.small),
      ('Wet', 'Large', DiaperType.both, PoopSize.large),
      ('None', 'Small', DiaperType.dirty, PoopSize.small),
      ('None', 'Medium', DiaperType.dirty, PoopSize.medium),
    ]) {
      testWidgets('pee $pee, poop $poop: ${type.name}', (tester) async {
        await openSheet(tester);
        await choose(tester, 'poop', poop);
        await choose(tester, 'pee', pee);
        final event = await saved(tester);
        expect((event.type, event.poopSize), (type, size));
      });
    }
  });

  testWidgets('neither is a dry change, and it says so', (tester) async {
    await openSheet(tester);
    const hint = 'Nothing in it: saves as a dry change.';
    expect(find.text(hint), findsNothing);
    await choose(tester, 'pee', 'None');
    expect(find.text(hint), findsOneWidget);

    await choose(tester, 'poop', 'Medium');
    expect(find.text(hint), findsNothing);
    await choose(tester, 'poop', 'None');

    final event = await saved(tester);
    expect((event.type, event.poopSize), (DiaperType.dry, null));
    expect(find.text('Dry diaper logged'), findsOneWidget);
  });

  testWidgets('a dry change opens as one, and can become a wet one', (
    tester,
  ) async {
    await openSheet(tester, existing: old(DiaperType.dry));
    expect(chosen(tester, 'pee'), 'None');
    expect(chosen(tester, 'poop'), 'None');
    await choose(tester, 'pee', 'Wet');
    expect((await saved(tester)).type, DiaperType.wet);
  });

  group('an entry from before', () {
    for (final (type, size, pee, poop) in [
      (DiaperType.wet, null, 'Wet', 'None'),
      (DiaperType.dry, null, 'None', 'None'),
      (DiaperType.dirty, PoopSize.large, 'None', 'Large'),
      (DiaperType.both, PoopSize.small, 'Wet', 'Small'),
      // The size could be left out. Not shown as "None", which would take
      // the poop out of it, nor as a size nobody gave.
      (DiaperType.dirty, null, 'None', null),
      (DiaperType.both, null, 'Wet', null),
    ]) {
      testWidgets('${type.name}, ${size?.name ?? 'no size'}: opens as it is, '
          'and is unchanged by saving', (tester) async {
        await openSheet(tester, existing: old(type, size));
        expect(chosen(tester, 'pee'), pee);
        expect(chosen(tester, 'poop'), poop);
        expect(
          find.text('Logged without a size. Pick one to add it.'),
          poop == null ? findsOneWidget : findsNothing,
        );
        final event = await saved(tester);
        expect((event.id, event.type, event.poopSize), ('d1', type, size));
        expect(event.notes, 'green');
      });
    }

    testWidgets('can be given the size it never had', (tester) async {
      await openSheet(tester, existing: old(DiaperType.both));
      await choose(tester, 'poop', 'Medium');
      expect(
        find.text('Logged without a size. Pick one to add it.'),
        findsNothing,
      );
      // Tapped again it stays: there is always an answer from here on.
      await choose(tester, 'poop', 'Medium');
      final event = await saved(tester);
      expect((event.type, event.poopSize), (DiaperType.both, PoopSize.medium));
    });
  });

  testWidgets('fits a small phone at a large text size', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await openSheet(tester, size: const Size(320, 640));
    expect(tester.takeException(), isNull);
    // One under another, where a word would have been broken in the middle.
    expect(
      tester.getTopLeft(answer('poop', 'Medium')).dy,
      greaterThan(tester.getTopLeft(answer('poop', 'Small')).dy),
    );
  });

  testWidgets('tells the two Nones apart for a screen reader', (tester) async {
    final handle = tester.ensureSemantics();
    await openSheet(tester);
    for (final name in ['No pee', 'Wet', 'No poop', 'Large poop']) {
      expect(find.bySemanticsLabel(name), findsOneWidget, reason: name);
    }
    handle.dispose();
  });

  testWidgets('a Blowout pill writes the note', (tester) async {
    await openSheet(tester);
    final pill = find.widgetWithText(FilterChip, 'Blowout');
    await tester.ensureVisible(pill);
    await tester.tap(pill);
    await tester.pumpAndSettle();

    final notes = tester.widget<TextField>(
      find.widgetWithText(TextField, 'Notes (color / consistency, optional)'),
    );
    expect(notes.controller!.text, 'Blowout');
  });
}

/// Keeps what is saved, new or changed.
class _Diapers implements DiaperRepository {
  final saved = <DiaperEvent>[];

  @override
  ({String id, Future<void> written}) addNow(DiaperEvent event) {
    saved.add(event);
    return (id: 'new', written: Future.value());
  }

  @override
  Future<void> update(DiaperEvent event) async => saved.add(event);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
