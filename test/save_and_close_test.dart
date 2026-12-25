import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:baby_app/features/common/app_sheet.dart';
import 'package:baby_app/features/common/save_and_close.dart';

/// The offline half of the app (#21).
///
/// A Firestore write future does not complete until the server acknowledges
/// it, so every sheet that awaited one before closing hung forever with no
/// signal — while the record sat safely in the local cache. Verified against
/// the emulator: with the network disabled the write stays pending
/// indefinitely, the cache already holds it, and it resolves on reconnect.
///
/// These tests use a save that never completes to stand in for that.
void main() {
  /// Opens a sheet whose Save button calls [saveAndClose] with [save].
  Future<void> openSheet(
    WidgetTester tester,
    Future<void> Function() save,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showAppSheet<void>(
                context,
                builder: (sheetContext) => TextButton(
                  onPressed: () => saveAndClose(
                    sheetContext,
                    save,
                    failure: 'Could not save the feed',
                  ),
                  child: const Text('Save'),
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Save'), findsOneWidget, reason: 'sheet did not open');
  }

  testWidgets('a write that never lands still closes the sheet', (
    tester,
  ) async {
    // Airplane mode. Before this fix the spinner ran until the app was
    // force-quit, and the caregiver logged the feed again on the way back.
    final offline = Completer<void>();
    await openSheet(tester, () => offline.future);

    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(find.text('Save'), findsNothing);
    expect(
      offline.isCompleted,
      isFalse,
      reason: 'still queued, as it should be',
    );
  });

  testWidgets('a failure is reported even though the sheet has gone', (
    tester,
  ) async {
    // Offline, a rejection only arrives when the write reaches the server —
    // so this can land long after the sheet closed. It still has to be said.
    final offline = Completer<void>();
    await openSheet(tester, () => offline.future);

    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Save'), findsNothing);

    offline.completeError('permission-denied');
    await tester.pumpAndSettle();

    expect(
      find.textContaining('Could not save the feed'),
      findsOneWidget,
      reason: 'the error had nowhere to go',
    );
  });

  testWidgets('a repository that throws on the spot is caught too', (
    tester,
  ) async {
    // Not every failure is asynchronous. A synchronous throw used to sail
    // past the pop and leave the sheet open saying nothing.
    await openSheet(tester, () => throw StateError('no baby'));

    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(find.text('Save'), findsNothing);
    expect(find.textContaining('Could not save the feed'), findsOneWidget);
  });

  testWidgets('a write that succeeds says nothing', (tester) async {
    // The record showing up in the timeline is the confirmation for plain saves
    // without an Undo flow.
    await openSheet(tester, () async {});

    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('saving fires light haptic feedback', (tester) async {
    final haptics = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'HapticFeedback.vibrate') {
            haptics.add(call.arguments as String? ?? 'default');
          }
          return null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null),
    );

    await openSheet(tester, () async {});
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(haptics, ['HapticFeedbackType.lightImpact']);
  });

  testWidgets(
    'addAndClose shows a brief Undo bar, reverses on tap, and expires on its own',
    (tester) async {
      final undone = <String>[];
      final offline = Completer<void>();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showAppSheet<void>(
                  context,
                  builder: (sheetContext) => TextButton(
                    onPressed: () => addAndClose(
                      sheetContext,
                      write: () => (id: 'e1', written: offline.future),
                      undo: (id) async => undone.add(id),
                      saved: 'Bottle logged',
                      failure: 'Could not save the feed',
                      undoFailure: 'Could not take the feed back',
                    ),
                    child: const Text('Save'),
                  ),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(find.text('Bottle logged'), findsOneWidget);
      expect(find.text('Undo'), findsOneWidget);

      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(undone, ['e1']);

      // Dismisses by itself after 4 seconds without pinning.
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Bottle logged'), findsOneWidget);

      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.text('Undo'), findsNothing);
    },
  );

  testWidgets('addAndClose replaces Undo bar when the write fails later', (
    tester,
  ) async {
    final offline = Completer<void>();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showAppSheet<void>(
                context,
                builder: (sheetContext) => TextButton(
                  onPressed: () => addAndClose(
                    sheetContext,
                    write: () => (id: 'e1', written: offline.future),
                    undo: (_) async {},
                    saved: 'Bottle logged',
                    failure: 'Could not save the feed',
                    undoFailure: 'Could not take the feed back',
                  ),
                  child: const Text('Save'),
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Undo'), findsOneWidget);

    offline.completeError('permission-denied');
    await tester.pumpAndSettle();

    expect(find.text('Undo'), findsNothing);
    expect(find.textContaining('Could not save the feed'), findsOneWidget);
  });

  testWidgets('addAndClose shows no Undo bar on a synchronous write error', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showAppSheet<void>(
                context,
                builder: (sheetContext) => TextButton(
                  onPressed: () => addAndClose(
                    sheetContext,
                    write: () => throw StateError('no baby'),
                    undo: (_) async {},
                    saved: 'Bottle logged',
                    failure: 'Could not save the feed',
                    undoFailure: 'Could not take the feed back',
                  ),
                  child: const Text('Save'),
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(find.text('Undo'), findsNothing);
    expect(find.textContaining('Could not save the feed'), findsOneWidget);
  });
}
