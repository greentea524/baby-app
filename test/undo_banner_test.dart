import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:baby_app/features/common/app_sheet.dart';
import 'package:baby_app/features/common/save_and_close.dart';
import 'package:baby_app/features/common/undo_banner.dart';

/// The "logged · Undo" banner: at the top, and never in the way of the next
/// form.
void main() {
  final banner = find.byKey(const ValueKey('undo-banner'));

  /// A phone laid out as the app is: a tab with its own navigator inside a
  /// frame with a bottom bar, so a sheet opens inside the page. That nesting
  /// is what put a snack bar over the sheet's Save button.
  Future<({List<String> saved, List<String> undone, List<String> corners})>
  pumpApp(
    WidgetTester tester, {
    String message = 'Bottle logged',
    Size size = const Size(390, 844),
    double textScale = 1,
  }) async {
    final log = (saved: <String>[], undone: <String>[], corners: <String>[]);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
            padding: const EdgeInsets.only(top: 47),
          ),
          child: child!,
        ),
        home: Scaffold(
          bottomNavigationBar: const SizedBox(height: 80),
          body: Navigator(
            onGenerateRoute: (_) => MaterialPageRoute<void>(
              builder: (context) => Scaffold(
                appBar: AppBar(
                  leading: IconButton(
                    icon: const Icon(Icons.arrow_back),
                    onPressed: () => log.corners.add('back'),
                  ),
                  title: const Text('Ada'),
                  actions: [
                    IconButton(
                      icon: const Icon(Icons.settings),
                      onPressed: () => log.corners.add('settings'),
                    ),
                  ],
                ),
                body: TextButton(
                  onPressed: () => showAppSheet<void>(
                    context,
                    builder: (sheet) => FilledButton(
                      onPressed: () => addAndClose(
                        sheet,
                        write: () {
                          log.saved.add('e${log.saved.length + 1}');
                          return (id: log.saved.last, written: Future.value());
                        },
                        undo: (id) async => log.undone.add(id),
                        saved: message,
                        failure: 'Could not save',
                        undoFailure: 'Could not undo',
                      ),
                      child: const Text('Save'),
                    ),
                  ),
                  child: const Text('Log'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return log;
  }

  Future<void> logOne(WidgetTester tester) async {
    await tester.tap(find.text('Log'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
  }

  testWidgets('the next form can be saved while the banner is still up', (
    tester,
  ) async {
    final log = await pumpApp(tester);
    await logOne(tester);
    expect(banner, findsOneWidget);

    await tester.tap(find.text('Log'));
    await tester.pumpAndSettle();
    // Still there, on top of the open sheet, and nowhere near its button.
    expect(banner, findsOneWidget);
    expect(
      tester.getRect(banner).overlaps(tester.getRect(find.text('Save'))),
      isFalse,
    );
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(log.saved, ['e1', 'e2']);

    // One at a time, and Undo is for the newest.
    expect(find.text('Undo'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(log.undone, ['e2']);
    expect(banner, findsNothing);
  });

  for (final (name, size, scale) in [
    ('a phone', const Size(390, 844), 1.0),
    ('a small phone with large text', const Size(320, 568), 2.0),
    ('a tablet', const Size(1024, 768), 1.0),
  ]) {
    testWidgets('on $name it sits at the top, clear of the corners', (
      tester,
    ) async {
      final log = await pumpApp(
        tester,
        message: 'Dropped off with Grandma and Grandpa',
        size: size,
        textScale: scale,
      );
      await logOne(tester);

      final at = tester.getRect(banner);
      expect(at.top, greaterThanOrEqualTo(47), reason: 'under the clock');
      expect(at.bottom, lessThan(size.height / 4));
      expect(at.center.dx, moreOrLessEquals(size.width / 2, epsilon: 1));

      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.tap(find.byIcon(Icons.settings));
      expect(log.corners, ['back', 'settings']);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(log.undone, ['e1']);
    });
  }

  testWidgets('it goes by itself', (tester) async {
    final log = await pumpApp(tester);
    await logOne(tester);
    await tester.pump(undoBannerDuration);
    await tester.pumpAndSettle();
    expect(banner, findsNothing);
    expect(log.undone, isEmpty);
  });

  testWidgets('its ✕ or a swipe up puts it away, and undoes nothing', (
    tester,
  ) async {
    final log = await pumpApp(tester);
    await logOne(tester);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(banner, findsNothing);

    await logOne(tester);
    // However slowly it is done.
    await tester.timedDrag(
      find.text('Bottle logged'),
      const Offset(0, -30),
      const Duration(milliseconds: 600),
    );
    await tester.pumpAndSettle();
    expect(banner, findsNothing);
    expect(log.undone, isEmpty);
  });

  testWidgets('a double tap on Undo undoes once', (tester) async {
    final log = await pumpApp(tester);
    await logOne(tester);
    await tester.tap(find.text('Undo'));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text('Undo'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(log.undone, ['e1']);
  });
}
