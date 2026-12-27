import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:baby_app/core/auth/auth_providers.dart';
import 'package:baby_app/core/theme/theme_mode_provider.dart';
import 'package:baby_app/data/local/local_document_store.dart';
import 'package:baby_app/data/local/local_persistence.dart';
import 'package:baby_app/data/local/local_repositories.dart';
import 'package:baby_app/data/models/feeding_event.dart';
import 'package:baby_app/data/models/fridge_bottle.dart';
import 'package:baby_app/data/models/fridge_log_entry.dart';
import 'package:baby_app/data/repositories/repository_providers.dart';
import 'package:baby_app/features/fridge/finish_bottle.dart';
import 'package:baby_app/features/home/home_status_card.dart';
import 'package:baby_app/features/home/nursery_screen.dart';

/// The bottle up next, fed in one tap with no form, from Home and the nursery.
///
/// Over the app's real on-device storage, so that the bottle does leave the
/// shelf and come back rather than a fake saying that it was asked to.
void main() {
  const path = 'babies/ada';
  final button = find.byKey(const ValueKey('up-next-finished'));

  /// Up next, with everything a bottle can carry over to its feed.
  FridgeBottle upNextBottle() => FridgeBottle(
    id: 'next',
    filledAt: DateTime.now().subtract(const Duration(hours: 5)),
    amountMl: 90,
    kind: MilkKind.formula,
    notes: ' left side ',
    queuedAt: DateTime.now().subtract(const Duration(minutes: 5)),
  );

  Future<_House> pumpHouse(WidgetTester tester, Widget screen) async {
    SharedPreferences.setMockInitialValues({'unit_system': 'metric'});
    final prefs = await SharedPreferences.getInstance();
    final house = _House(LocalDocumentStore(MemoryLocalPersistence()));
    await house.store.ensureLoaded();
    for (final b in [
      FridgeBottle(
        id: 'other',
        filledAt: DateTime.now().subtract(const Duration(hours: 9)),
        amountMl: 60,
      ),
      upNextBottle(),
    ]) {
      await house.store.setDoc('$path/bottles', b.id, b.toMap());
    }
    tester.view.physicalSize = const Size(390, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          authStateProvider.overrideWith((ref) => Stream.value(null)),
          feedingRepositoryProvider.overrideWithValue(house.feedsRepo),
          fridgeRepositoryProvider.overrideWithValue(house.fridgeRepo),
          recentFeedingsProvider.overrideWith((ref) => Stream.value(const [])),
          recentDiapersProvider.overrideWith((ref) => Stream.value(const [])),
          recentPumpingProvider.overrideWith((ref) => Stream.value(const [])),
          fridgeBottlesProvider.overrideWith(
            (ref) => house.fridgeRepo.watchAll(),
          ),
        ],
        child: MaterialApp(home: screen),
      ),
    );
    await tester.pumpAndSettle();
    return house;
  }

  Widget home() => Scaffold(
    body: SingleChildScrollView(child: HomeStatusCard(now: DateTime.now())),
  );

  for (final (name, screen) in [
    ('Home', home),
    ('the nursery', () => NurseryScreen(now: DateTime.now())),
  ]) {
    testWidgets('one tap on $name logs the feed and empties its place', (
      tester,
    ) async {
      final house = await pumpHouse(tester, screen());
      await tester.tap(button);
      await tester.pumpAndSettle();

      expect(find.byType(BottomSheet), findsNothing);
      final feed = house.feeds().single;
      expect(feed.type, FeedingType.bottle);
      expect(feed.amountMl, 90);
      expect(feed.milk, MilkKind.formula);
      expect(feed.notes, 'left side');
      expect(feed.isSnack, isFalse);
      // Now, not when the bottle was filled.
      expect(
        DateTime.now().difference(feed.startTime).inSeconds.abs(),
        lessThan(30),
      );
      // Off the shelf as fed, and only that one; nothing left to press.
      expect(house.shelf(), ['other']);
      expect(house.history().single, FridgeAction.fed);
      expect(button, findsNothing);
      // Says how much, as no form has.
      expect(find.text('Fed 90 ml'), findsOneWidget);
    });
  }

  testWidgets('Undo takes the feed back and leaves the bottle up next', (
    tester,
  ) async {
    final house = await pumpHouse(tester, home());
    await tester.tap(button);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(house.feeds(), isEmpty);
    expect(house.shelf(), unorderedEquals(['next', 'other']));
    expect(button, findsOneWidget);

    // And it can be fed again: the guard on a double tap has let go of it.
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(house.feeds(), hasLength(1));
    expect(house.shelf(), ['other']);
  });

  testWidgets('a double tap feeds it once', (tester) async {
    final house = await pumpHouse(tester, home());
    await tester.tap(button);
    // Before the shelf has caught up, so the button is still there.
    expect(button, findsOneWidget);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(house.feeds(), hasLength(1));
    expect(house.history(), [FridgeAction.fed]);
  });

  testWidgets('saves just what the form does with nothing changed', (
    tester,
  ) async {
    late WidgetRef ref;
    late BuildContext context;
    final house = await pumpHouse(
      tester,
      Scaffold(
        body: Consumer(
          builder: (c, r, _) {
            (context, ref) = (c, r);
            return const UpNextButton();
          },
        ),
      ),
    );
    finishBottle(context, ref, upNextBottle(), DateTime.now());
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    final byForm = house.feeds().single;
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();

    await tester.tap(button);
    await tester.pumpAndSettle();
    final byTap = house.feeds().single;
    Map<String, dynamic> but(FeedingEvent f) => f.toMap()..remove('startTime');
    expect(but(byTap), but(byForm));
  });

  testWidgets('a feed that cannot be saved leaves the bottle where it is', (
    tester,
  ) async {
    final house = await pumpHouse(tester, home());
    house.feedsRepo.fails = true;
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not save the feed'), findsOneWidget);
    expect(find.text('Undo'), findsNothing);
    expect(house.shelf(), unorderedEquals(['next', 'other']));

    // Pressing again tries again.
    house.feedsRepo.fails = false;
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(house.feeds(), hasLength(1));
    expect(house.shelf(), ['other']);
  });

  testWidgets('says so when the bottle could not be taken off the shelf', (
    tester,
  ) async {
    final house = await pumpHouse(tester, home());
    house.fridgeRepo.fails = true;
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(house.feeds(), hasLength(1));
    expect(
      find.textContaining('could not be taken off the shelf'),
      findsOneWidget,
    );
  });
}

class _House {
  _House(this.store)
    : feedsRepo = _Feeds(store, 'ada', 'local'),
      fridgeRepo = _Fridge(store, 'ada', 'local');

  final LocalDocumentStore store;
  final _Feeds feedsRepo;
  final _Fridge fridgeRepo;

  // Straight from the store: waiting on a stream here waits on a clock that a
  // widget test holds still.
  List<FeedingEvent> feeds() => [
    for (final d in store.getCollection('babies/ada/feedings'))
      FeedingEvent.fromDoc(d),
  ];
  List<String> shelf() => [
    for (final d in store.getCollection('babies/ada/bottles')) d.id,
  ];
  List<FridgeAction> history() => [
    for (final d in store.getCollection('babies/ada/fridgeLog'))
      FridgeLogEntry.fromDoc(d)!.action,
  ];
}

class _Feeds extends LocalFeedingRepository {
  _Feeds(super.store, super.babyId, super.uid);
  bool fails = false;

  @override
  ({String id, Future<void> written}) addNow(FeedingEvent event) =>
      fails ? throw StateError('no') : super.addNow(event);
}

class _Fridge extends LocalFridgeRepository {
  _Fridge(super.store, super.babyId, super.uid);
  bool fails = false;

  @override
  Future<void> finish(FridgeBottle bottle) =>
      fails ? Future.error(StateError('no')) : super.finish(bottle);
}
