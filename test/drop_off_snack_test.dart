import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:baby_app/core/auth/auth_providers.dart';
import 'package:baby_app/core/theme/theme_mode_provider.dart';
import 'package:baby_app/data/models/care_stay.dart';
import 'package:baby_app/data/repositories/repository_providers.dart';
import 'package:baby_app/data/repositories/stays_repository.dart';
import 'package:baby_app/features/away/drop_off.dart';

class _FakeStays implements StaysRepository {
  final added = <CareStay>[];
  final deleted = <String>[];

  @override
  ({String id, Future<void> written}) addNow(CareStay stay) {
    added.add(stay);
    return (id: 'st1', written: Future.value());
  }

  @override
  Future<void> delete(String id) async => deleted.add(id);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// "Dropped off with …" goes away by itself, and can be closed (it used to
/// stay on screen until Undo was tapped).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<_FakeStays> dropOff(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({'unit_system': 'metric'});
    final stored = await SharedPreferences.getInstance();
    final stays = _FakeStays();
    tester.view.physicalSize = const Size(500, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(stored),
          authStateProvider.overrideWith((ref) => Stream.value(null)),
          recentFeedingsProvider.overrideWith((ref) => Stream.value(const [])),
          staysRepositoryProvider.overrideWithValue(stays),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showDropOffSheet(context),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final save = find.widgetWithText(FilledButton, 'Drop off');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(stays.added, hasLength(1));
    expect(find.textContaining('Dropped off'), findsOneWidget);
    return stays;
  }

  testWidgets('it goes by itself after a few seconds', (tester) async {
    await dropOff(tester);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.textContaining('Dropped off'), findsNothing);
  });

  testWidgets('its ✕ closes it straight away', (tester) async {
    final stays = await dropOff(tester);
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(find.textContaining('Dropped off'), findsNothing);
    expect(stays.deleted, isEmpty);
  });

  testWidgets('Undo still takes the drop-off back', (tester) async {
    final stays = await dropOff(tester);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(stays.deleted, ['st1']);
  });
}
