import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:baby_app/core/auth/auth_providers.dart';
import 'package:baby_app/core/theme/theme_mode_provider.dart';
import 'package:baby_app/data/models/feeding_event.dart';
import 'package:baby_app/features/feeding/feeding_quick_log.dart';

/// The ruler where it is used: inside a sheet that itself scrolls and
/// drags down to close.
void main() {
  testWidgets('the ruler drags inside the bottle sheet', (tester) async {
    SharedPreferences.setMockInitialValues({'unit_system': 'metric'});
    final stored = await SharedPreferences.getInstance();
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(stored),
          authStateProvider.overrideWith((ref) => Stream.value(null)),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (c) => TextButton(
                onPressed: () =>
                    showFeedingQuickLog(c, type: FeedingType.bottle),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final ruler = find.descendant(
      of: find.byKey(const ValueKey('volume-ruler')),
      matching: find.byType(SingleChildScrollView),
    );
    final g = await tester.startGesture(tester.getCenter(ruler));
    for (var i = 0; i < 20; i++) {
      await g.moveBy(const Offset(-10, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await tester.pumpAndSettle();
    // A finger's drag, 200 points left from 100 ml: about 20 steps on.
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('volume-ruler-value')))
          .data,
      anyOf('190 ml', '200 ml'),
    );
    expect(
      find.widgetWithText(TextField, '190').evaluate().isNotEmpty ||
          find.widgetWithText(TextField, '200').evaluate().isNotEmpty,
      isTrue,
    );
  });
}
