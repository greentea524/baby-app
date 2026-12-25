import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:baby_app/core/auth/auth_providers.dart';
import 'package:baby_app/core/theme/theme_mode_provider.dart';
import 'package:baby_app/data/models/baby.dart';
import 'package:baby_app/data/models/sleep_event.dart';
import 'package:baby_app/data/repositories/repository_providers.dart';
import 'package:baby_app/data/repositories/sleep_repository.dart';
import 'package:baby_app/features/home/home_screen.dart';
import 'package:baby_app/features/home/home_status_card.dart';
import 'package:baby_app/features/reminders/feed_prediction.dart';

/// Home's sleep row: asleep or awake, since when, and the one-tap start and
/// stop that go with each.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final baby = Baby(
    id: 'baby1',
    name: 'Ada',
    birthDate: DateTime(2026, 2, 1),
    ownerUid: 'alice',
    members: const {'alice': CaregiverRole.owner},
  );

  // A fixed clock, midday, so nap-or-night never depends on when this runs.
  final now = DateTime(2026, 12, 5, 12);

  Future<void> pumpHome(
    WidgetTester tester, {
    List<SleepEvent> sleeps = const [],
    Map<String, Object> prefs = const {},
    double textScale = 1.0,
    Size size = const Size(390, 844),
    SleepRepository? repo,
  }) async {
    SharedPreferences.setMockInitialValues(prefs);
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
          recentSleepsProvider.overrideWith((ref) => Stream.value(sleeps)),
          if (repo != null) sleepRepositoryProvider.overrideWithValue(repo),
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

  Finder sleepLabel() => find.text('SLEEP');

  /// [text] on the status card, not in the activity list under it, which
  /// shows the same sleep again.
  Finder onCard(Finder finder) =>
      find.descendant(of: find.byType(HomeStatusCard), matching: finder);

  testWidgets('with nothing logged, offers to start one', (tester) async {
    await pumpHome(tester);
    expect(sleepLabel(), findsOneWidget);
    expect(onCard(find.text('No sleeps yet')), findsOneWidget);
    expect(find.byKey(const ValueKey('sleep-start-now')), findsOneWidget);
    expect(find.byTooltip('Log a past sleep'), findsOneWidget);
  });

  testWidgets('asleep: since when, and a button for waking', (tester) async {
    await pumpHome(
      tester,
      sleeps: [
        SleepEvent(id: 's1', start: now.subtract(const Duration(minutes: 42))),
      ],
    );
    expect(onCard(find.text('Asleep')), findsOneWidget);
    expect(onCard(find.textContaining('42m ago')), findsOneWidget);
    expect(onCard(find.text('Nap')), findsOneWidget);
    expect(find.byKey(const ValueKey('sleep-woke-now')), findsOneWidget);
    expect(find.byKey(const ValueKey('sleep-start-now')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('starting one writes it, and Undo takes it back', (tester) async {
    final repo = _RecordingSleeps();
    await pumpHome(tester, repo: repo);
    await tester.tap(find.byKey(const ValueKey('sleep-start-now')));
    await tester.pumpAndSettle();
    expect(repo.added.single.end, isNull);
    expect(find.text('Sleep started'), findsOneWidget);
    // Along the top, not over the bottom of Home.
    expect(find.byType(SnackBar), findsNothing);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(repo.deleted, ['s1']);
  });

  testWidgets('waking ends that one, and Undo puts it back to asleep', (
    tester,
  ) async {
    final repo = _RecordingSleeps();
    await pumpHome(
      tester,
      repo: repo,
      sleeps: [
        SleepEvent(id: 's1', start: now.subtract(const Duration(minutes: 42))),
      ],
    );
    await tester.tap(find.byKey(const ValueKey('sleep-woke-now')));
    await tester.pumpAndSettle();
    expect(repo.ended.keys, ['s1']);
    expect(repo.ended['s1'], isNotNull);
    expect(find.textContaining('Slept '), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(repo.ended['s1'], isNull);
  });

  testWidgets('awake: how long since waking, and what the last sleep was', (
    tester,
  ) async {
    await pumpHome(
      tester,
      sleeps: [
        SleepEvent(
          id: 's1',
          start: now.subtract(const Duration(hours: 3, minutes: 15)),
          end: now.subtract(const Duration(hours: 1, minutes: 50)),
        ),
      ],
    );
    expect(onCard(find.text('Awake')), findsOneWidget);
    expect(onCard(find.textContaining('1h 50m ago')), findsOneWidget);
    expect(onCard(find.text('After a 1h 25m nap')), findsOneWidget);
    expect(find.byKey(const ValueKey('sleep-start-now')), findsOneWidget);
    // Today's total, with the nap counted, and the dot held to the figure
    // before it, so a wrap never opens a line with it (#80).
    expect(find.textContaining('1h 25m · 1 nap'), findsOneWidget);
  });

  testWidgets('a timer left running all day asks for the wake time', (
    tester,
  ) async {
    await pumpHome(
      tester,
      sleeps: [
        SleepEvent(id: 's1', start: now.subtract(const Duration(hours: 15))),
      ],
    );
    expect(onCard(find.text('Still asleep?')), findsOneWidget);
    // Not "Woke up", which would save a fifteen-hour sleep.
    expect(find.byKey(const ValueKey('sleep-woke-now')), findsNothing);
    expect(find.byKey(const ValueKey('sleep-set-wake')), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (w) => w is AlertRowMark && w.state == DueState.overdue,
      ),
      findsOneWidget,
    );
  });

  testWidgets('the row goes when sleep is switched off in Settings', (
    tester,
  ) async {
    await pumpHome(tester, prefs: {'show_sleep': false});
    expect(sleepLabel(), findsNothing);
    expect(find.byKey(const ValueKey('sleep-start-now')), findsNothing);
  });

  testWidgets('fits a small phone at 200% text while asleep', (tester) async {
    await pumpHome(
      tester,
      textScale: 2.0,
      size: const Size(320, 640),
      sleeps: [
        SleepEvent(id: 's1', start: now.subtract(const Duration(hours: 2))),
      ],
    );
    expect(tester.takeException(), isNull);
  });
}

class _RecordingSleeps extends SleepRepository {
  _RecordingSleeps() : super(_NoFirestore(), 'baby1', 'alice');

  final added = <SleepEvent>[];
  final deleted = <String>[];
  final ended = <String, DateTime?>{};

  @override
  ({String id, Future<void> written}) addNow(SleepEvent event) {
    added.add(event);
    return (id: 's1', written: Future.value());
  }

  @override
  Future<void> delete(String id) async => deleted.add(id);

  @override
  Future<void> setEnd(String id, DateTime? at) async => ended[id] = at;
}

class _NoFirestore implements FirebaseFirestore {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}
