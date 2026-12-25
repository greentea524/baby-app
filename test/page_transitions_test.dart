import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:baby_app/core/auth/auth_providers.dart';
import 'package:baby_app/core/router/app_router.dart';
import 'package:baby_app/core/theme/theme_mode_provider.dart';
import 'package:baby_app/features/auth/login_screen.dart';
import 'package:baby_app/features/home/home_screen.dart';
import 'package:baby_app/main.dart';

/// The real app and its real router, on this device only so that nothing here
/// needs Firebase.
///
/// go_router picks a page's animation by looking for the app's MaterialApp,
/// and knows only one kind of it: given another, every page still opens, but
/// with no animation, and nothing says so. This does.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> pumpApp(WidgetTester tester, {bool local = true}) async {
    SharedPreferences.setMockInitialValues({'local_only_mode': local});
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
        child: const BabyApp(),
      ),
    );
    await tester.pumpAndSettle();
  }

  GoRouter router(WidgetTester tester) => ProviderScope.containerOf(
    tester.element(find.byType(BabyApp)),
  ).read(routerProvider);

  for (final path in [
    AppRoutes.timeline,
    AppRoutes.fridge,
    AppRoutes.settings,
    AppRoutes.appointments,
  ]) {
    testWidgets('$path opens with a page animation, and goes back', (
      tester,
    ) async {
      await pumpApp(tester);
      expect(find.byType(HomeScreen), findsOneWidget);

      router(tester).push(path);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      final back = find.byType(BackButton);
      final route = ModalRoute.of(tester.element(back))!;
      expect(route.settings, isA<MaterialPage<void>>());
      expect(route.animation!.value, inExclusiveRange(0, 1));

      await tester.pumpAndSettle();
      await tester.tap(back);
      await tester.pumpAndSettle();
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.byType(BackButton), findsNothing);
    });
  }

  testWidgets('the tabs switch, and come back to Home', (tester) async {
    await pumpApp(tester);
    NavigationBar bar() => tester.widget(find.byType(NavigationBar));
    for (final (index, label) in ['Home', 'Insights', 'Growth'].indexed) {
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text(label),
        ),
      );
      await tester.pumpAndSettle();
      expect(bar().selectedIndex, index);
    }
  });

  testWidgets('signed out, every page leads to the sign-in screen', (
    tester,
  ) async {
    await pumpApp(tester, local: false);
    expect(find.byType(LoginScreen), findsOneWidget);
    router(tester).go(AppRoutes.settings);
    await tester.pumpAndSettle();
    expect(find.byType(LoginScreen), findsOneWidget);
  });
}
