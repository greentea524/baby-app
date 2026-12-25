import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:baby_app/core/auth/auth_providers.dart';
import 'package:baby_app/core/theme/theme_mode_provider.dart';
import 'package:baby_app/data/models/baby.dart';
import 'package:baby_app/data/models/daily_check.dart';
import 'package:baby_app/data/models/diaper_event.dart';
import 'package:baby_app/data/models/feeding_event.dart';
import 'package:baby_app/data/models/fridge_bottle.dart';
import 'package:baby_app/data/models/pumping_event.dart';
import 'package:baby_app/data/repositories/checks_repository.dart';
import 'package:baby_app/data/repositories/diaper_repository.dart';
import 'package:baby_app/data/repositories/feeding_repository.dart';
import 'package:baby_app/data/repositories/fridge_repository.dart';
import 'package:baby_app/data/repositories/pumping_repository.dart';
import 'package:baby_app/data/repositories/repository_providers.dart';
import 'package:baby_app/features/checklist/checklist_logic.dart';
import 'package:baby_app/features/checklist/daily_checklist.dart';
import 'package:baby_app/features/diaper/diaper_quick_log.dart';
import 'package:baby_app/features/feeding/feeding_quick_log.dart';
import 'package:baby_app/features/home/home_status_card.dart';
import 'package:baby_app/features/pumping/pumping_quick_log.dart';

/// Quick-log Undo toasts and subtle haptic feedback on primary logging actions (#55).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  List<String> captureHaptics() {
    final calls = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'HapticFeedback.vibrate') {
            calls.add(call.arguments as String? ?? 'default');
          }
          return null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null),
    );
    return calls;
  }

  Future<void> pumpHost(
    WidgetTester tester, {
    required _RecordingFeeds feeds,
    required _RecordingDiapers diapers,
    required _RecordingPumps pumps,
    required _RecordingFridge fridge,
    required void Function(BuildContext) onOpen,
    Map<String, Object> prefs = const {},
  }) async {
    SharedPreferences.setMockInitialValues({'unit_system': 'metric', ...prefs});
    final stored = await SharedPreferences.getInstance();
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(stored),
          authStateProvider.overrideWith((ref) => Stream.value(null)),
          feedingRepositoryProvider.overrideWithValue(feeds),
          diaperRepositoryProvider.overrideWithValue(diapers),
          pumpingRepositoryProvider.overrideWithValue(pumps),
          fridgeRepositoryProvider.overrideWithValue(fridge),
          recentFeedingsProvider.overrideWith((ref) => Stream.value(const [])),
          fridgeBottlesProvider.overrideWith((ref) => Stream.value(const [])),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => onOpen(context),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  testWidgets('new bottle feed shows Undo toast and deletes on tap', (
    tester,
  ) async {
    final haptics = captureHaptics();
    final feeds = _RecordingFeeds();
    await pumpHost(
      tester,
      feeds: feeds,
      diapers: _RecordingDiapers(),
      pumps: _RecordingPumps(),
      fridge: _RecordingFridge(),
      onOpen: (c) => showFeedingQuickLog(c, type: FeedingType.bottle),
    );

    await tester.enterText(find.byType(TextField).first, '120');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();

    expect(feeds.added, hasLength(1));
    expect(haptics, contains('HapticFeedbackType.lightImpact'));
    expect(find.text('Bottle logged'), findsOneWidget);
    expect(find.text('Undo'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(feeds.deleted, ['f1']);
  });

  testWidgets('editing an existing feed does not offer Undo', (tester) async {
    final feeds = _RecordingFeeds();
    final existing = FeedingEvent(
      id: 'f9',
      type: FeedingType.bottle,
      startTime: DateTime.now().subtract(const Duration(hours: 1)),
      amountMl: 120,
    );
    await pumpHost(
      tester,
      feeds: feeds,
      diapers: _RecordingDiapers(),
      pumps: _RecordingPumps(),
      fridge: _RecordingFridge(),
      onOpen: (c) => showFeedingQuickLog(c, existing: existing),
    );

    await tester.tap(find.widgetWithText(FilledButton, 'Save changes'));
    await tester.pumpAndSettle();

    expect(feeds.updated, hasLength(1));
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('new diaper shows type confirmation and deletes on Undo', (
    tester,
  ) async {
    final diapers = _RecordingDiapers();
    await pumpHost(
      tester,
      feeds: _RecordingFeeds(),
      diapers: diapers,
      pumps: _RecordingPumps(),
      fridge: _RecordingFridge(),
      onOpen: showDiaperQuickLog,
    );

    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();

    expect(diapers.added, hasLength(1));
    expect(find.text('Wet diaper logged'), findsOneWidget);
    expect(find.text('Undo'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(diapers.deleted, ['d1']);
  });

  testWidgets(
    'new pumping session deletes both pump and bottled milk on Undo',
    (tester) async {
      final pumps = _RecordingPumps();
      final fridge = _RecordingFridge();
      await pumpHost(
        tester,
        feeds: _RecordingFeeds(),
        diapers: _RecordingDiapers(),
        pumps: pumps,
        fridge: fridge,
        prefs: {'show_fridge': true},
        onOpen: showPumpingQuickLog,
      );

      await tester.enterText(find.byType(TextField).first, '90');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add to the fridge'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();

      expect(pumps.added, hasLength(1));
      expect(fridge.added, hasLength(1));
      expect(find.text('Pumping logged'), findsOneWidget);

      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(pumps.deleted, ['p1']);
      expect(fridge.deleted, ['b1']);
    },
  );

  testWidgets('Home + icon and checklist chip emit selection click haptics', (
    tester,
  ) async {
    final haptics = captureHaptics();
    SharedPreferences.setMockInitialValues({'unit_system': 'metric'});
    final stored = await SharedPreferences.getInstance();
    final checks = _RecordingChecks();
    final now = DateTime(2026, 7, 1, 10);
    final item = const ChecklistItem(
      id: 'vitd',
      label: 'Vitamin D',
      icon: ChecklistIcon.vitamin,
    );
    final baby = Baby(
      id: 'baby1',
      name: 'Ada',
      birthDate: DateTime(2026, 5, 1),
      ownerUid: 'alice',
      members: const {'alice': CaregiverRole.owner},
      checklist: [item],
    );

    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(stored),
          authStateProvider.overrideWith((ref) => Stream.value(null)),
          currentBabyProvider.overrideWithValue(baby),
          checksRepositoryProvider.overrideWithValue(checks),
          recentFeedingsProvider.overrideWith((ref) => Stream.value(const [])),
          recentDiapersProvider.overrideWith(
            (ref) => Stream.value([
              DiaperEvent(
                id: 'old',
                type: DiaperType.wet,
                time: now.subtract(const Duration(hours: 1)),
              ),
            ]),
          ),
          recentPumpingProvider.overrideWith((ref) => Stream.value(const [])),
          recentSleepsProvider.overrideWith((ref) => Stream.value(const [])),
          fridgeBottlesProvider.overrideWith((ref) => Stream.value(const [])),
          checksSinceProvider(
            dayOf(now),
          ).overrideWith((ref) => Stream.value(const [])),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  HomeStatusCard(now: now),
                  DailyChecklistCard(now: now),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Vitamin D'));
    await tester.pumpAndSettle();
    expect(haptics, ['HapticFeedbackType.selectionClick']);
    expect(checks.added, hasLength(1));

    await tester.tap(find.byTooltip('Log diaper'));
    await tester.pumpAndSettle();
    expect(haptics, [
      'HapticFeedbackType.selectionClick',
      'HapticFeedbackType.selectionClick',
    ]);
  });
}

class _RecordingFeeds extends FeedingRepository {
  _RecordingFeeds() : super(_NoFirestore(), 'baby1', 'alice');

  final added = <FeedingEvent>[];
  final updated = <FeedingEvent>[];
  final deleted = <String>[];

  @override
  ({String id, Future<void> written}) addNow(FeedingEvent event) {
    added.add(event);
    return (id: 'f1', written: Future.value());
  }

  @override
  Future<void> update(FeedingEvent event) async => updated.add(event);

  @override
  Future<void> delete(String id) async => deleted.add(id);
}

class _RecordingDiapers extends DiaperRepository {
  _RecordingDiapers() : super(_NoFirestore(), 'baby1', 'alice');

  final added = <DiaperEvent>[];
  final deleted = <String>[];

  @override
  ({String id, Future<void> written}) addNow(DiaperEvent event) {
    added.add(event);
    return (id: 'd1', written: Future.value());
  }

  @override
  Future<void> delete(String id) async => deleted.add(id);
}

class _RecordingPumps extends PumpingRepository {
  _RecordingPumps() : super(_NoFirestore(), 'baby1', 'alice');

  final added = <PumpingEvent>[];
  final deleted = <String>[];

  @override
  ({String id, Future<void> written}) addNow(PumpingEvent event) {
    added.add(event);
    return (id: 'p1', written: Future.value());
  }

  @override
  Future<void> delete(String id) async => deleted.add(id);
}

class _RecordingFridge extends FridgeRepository {
  _RecordingFridge() : super(_NoFirestore(), 'baby1', 'alice');

  final added = <FridgeBottle>[];
  final deleted = <String>[];

  @override
  Future<String> add(FridgeBottle event) async {
    added.add(event);
    return 'b1';
  }

  @override
  Future<void> delete(String id) async => deleted.add(id);
}

class _RecordingChecks extends ChecksRepository {
  _RecordingChecks() : super(_NoFirestore(), 'baby1', 'alice');

  final added = <DailyCheck>[];

  @override
  ({String id, Future<void> written}) addNow(DailyCheck event) {
    added.add(event);
    return (id: 'c1', written: Future.value());
  }
}

class _NoFirestore implements FirebaseFirestore {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}
