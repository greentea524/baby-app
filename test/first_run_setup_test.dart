import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:baby_app/core/format/unit_system.dart';
import 'package:baby_app/core/theme/theme_mode_provider.dart';
import 'package:baby_app/data/models/baby.dart';
import 'package:baby_app/data/repositories/babies_repository.dart';
import 'package:baby_app/data/repositories/repository_providers.dart';
import 'package:baby_app/features/home/add_baby_dialog.dart';
import 'package:baby_app/features/home/home_prefs.dart';

class _FakeBabiesRepository extends Fake implements BabiesRepository {
  String? addedName;
  int addCount = 0;
  int updateCount = 0;

  @override
  ({String id, Future<void> written}) addBaby({
    required String name,
    required DateTime birthDate,
    BabySex? sex,
    BabyAvatar avatar = BabyAvatar.baby,
  }) {
    addedName = name;
    addCount++;
    return (id: 'baby-new', written: Future<void>.value());
  }

  @override
  Future<void> updateBaby(Baby baby) async {
    updateCount++;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<({ProviderContainer container, _FakeBabiesRepository repo})>
  openDialog(
    WidgetTester tester, {
    Baby? existing,
    bool firstRun = true,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final repo = _FakeBabiesRepository();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          babiesRepositoryProvider.overrideWithValue(repo),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => firstRun
                    ? showAddBabyDialog(context)
                    : showBabyDialog(context, existing: existing),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );

    final element = tester.element(find.text('Open'));
    final container = ProviderScope.containerOf(element);

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    return (container: container, repo: repo);
  }

  testWidgets('first-run setup validates Step 1 and saves Step 2 preferences', (
    tester,
  ) async {
    final (:container, :repo) = await openDialog(tester);

    expect(find.text('Step 1 of 2'), findsOneWidget);
    expect(find.text('Add your baby'), findsOneWidget);
    expect(find.text('Next'), findsOneWidget);
    expect(find.text('Save'), findsNothing);

    // Rejects blank name before advancing.
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a name'), findsOneWidget);
    expect(find.text('Step 1 of 2'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Maya');
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();

    expect(find.text('Step 2 of 2'), findsOneWidget);
    expect(find.text('Set up your preferences'), findsOneWidget);
    expect(find.text('Back'), findsOneWidget);
    expect(find.text('Save'), findsOneWidget);

    // Back preserves entered baby name.
    await tester.tap(find.text('Back'));
    await tester.pumpAndSettle();
    expect(find.text('Step 1 of 2'), findsOneWidget);
    expect(find.text('Maya'), findsOneWidget);

    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Metric'));
    await tester.tap(find.text('Breast & solids'));
    await tester.tap(find.text('Track pumping'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(repo.addCount, 1);
    expect(repo.addedName, 'Maya');
    expect(container.read(unitSystemProvider), UnitSystem.metric);
    expect(container.read(bottleShortcutProvider), isFalse);
    expect(container.read(showPumpingActionProvider), isFalse);
  });

  testWidgets('adding a sibling stays a 1-step dialog', (tester) async {
    await openDialog(tester, firstRun: false);

    expect(find.text('Add your baby'), findsOneWidget);
    expect(find.text('Step 1 of 2'), findsNothing);
    expect(find.text('Next'), findsNothing);
    expect(find.text('Save'), findsOneWidget);
  });

  testWidgets('editing a baby stays a 1-step dialog', (tester) async {
    final baby = Baby(
      id: 'b1',
      name: 'Ada',
      birthDate: DateTime(2026, 2, 1),
      ownerUid: 'alice',
      members: const {'alice': CaregiverRole.owner},
    );
    await openDialog(tester, existing: baby, firstRun: false);

    expect(find.text('Edit baby'), findsOneWidget);
    expect(find.text('Step 1 of 2'), findsNothing);
    expect(find.text('Next'), findsNothing);
    expect(find.text('Save'), findsOneWidget);
  });
}
