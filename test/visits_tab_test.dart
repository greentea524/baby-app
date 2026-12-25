import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:baby_app/core/auth/auth_providers.dart';
import 'package:baby_app/core/router/app_router.dart';
import 'package:baby_app/data/models/appointment.dart';
import 'package:baby_app/data/repositories/repository_providers.dart';
import 'package:baby_app/features/appointments/next_appointment_button.dart';

/// Visits is a page opened from Home's calendar icon, with a back button. It
/// was a tab, which the icon switched to, leaving no way back but the tab
/// bar.
void main() {
  test('Visits is a page of its own, not a tab', () {
    final container = ProviderContainer(
      overrides: [authStateProvider.overrideWith((ref) => Stream.value(null))],
    );
    addTearDown(container.dispose);
    final routes = container.read(routerProvider).configuration.routes;

    final pages = [for (final r in routes.whereType<GoRoute>()) r.path];
    expect(pages, contains(AppRoutes.appointments));

    final tabs = [
      for (final shell in routes.whereType<StatefulShellRoute>())
        for (final branch in shell.branches)
          for (final r in branch.routes.whereType<GoRoute>()) r.path,
    ];
    expect(tabs, [AppRoutes.home, AppRoutes.insights, AppRoutes.growth]);
  });

  testWidgets('the calendar opens Visits over Home, with a way back', (
    tester,
  ) async {
    final router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(
          path: AppRoutes.appointments,
          builder: (context, state) => Scaffold(
            appBar: AppBar(title: const Text('Visits')),
            body: const Text('visits page'),
          ),
        ),
        StatefulShellRoute.indexedStack(
          builder: (context, state, shell) => Scaffold(
            body: shell,
            bottomNavigationBar: const Text('bottom bar'),
          ),
          branches: [
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: '/',
                  builder: (context, state) => Scaffold(
                    appBar: AppBar(
                      actions: [
                        NextAppointmentButton(now: DateTime(2026, 7, 30, 9)),
                      ],
                    ),
                    body: const Text('home'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appointmentsProvider.overrideWith(
            (ref) => Stream.value([
              Appointment(
                id: 'a1',
                at: DateTime(2026, 8, 6, 14),
                kind: AppointmentKind.checkup,
              ),
            ]),
          ),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('next-appointment')));
    await tester.pumpAndSettle();

    expect(find.text('visits page'), findsOneWidget);
    // Over the shell, so a back button rather than the tab bar.
    expect(find.text('bottom bar'), findsNothing);
    expect(router.canPop(), isTrue);
    expect(find.byType(BackButton), findsOneWidget);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('home'), findsOneWidget);
  });
}
