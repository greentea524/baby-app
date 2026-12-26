import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../accessibility/page_title.dart';
import '../auth/auth_providers.dart';
import '../local_mode.dart';
import '../../features/appointments/appointments_screen.dart';
import '../../features/auth/login_screen.dart';
import '../../features/fridge/fridge_screen.dart';
import '../../features/growth/growth_screen.dart';
import '../../features/home/home_prefs.dart';
import '../../features/home/home_screen.dart';
import '../../features/home/nursery_screen.dart';
import '../../features/insights/insights_screen.dart';
import '../../features/settings/settings_screen.dart';
import '../../features/timeline/timeline_screen.dart';

abstract final class AppRoutes {
  static const login = '/login';
  static const home = '/';
  static const timeline = '/timeline';
  static const fridge = '/fridge';
  static const insights = '/insights';
  static const growth = '/growth';
  static const appointments = '/appointments';
  static const settings = '/settings';
}

final routerProvider = Provider<GoRouter>((ref) {
  // Rebuild the router's redirect whenever auth state changes.
  final refresh = _AuthRefresh(ref);
  ref.onDispose(refresh.dispose);

  return GoRouter(
    initialLocation: AppRoutes.home,
    refreshListenable: refresh,
    redirect: (context, state) {
      final auth = ref.read(authStateProvider);
      final localMode = ref.read(localModeProvider);
      // Wait for the first auth emission before redirecting unless already
      // running in local-only mode.
      if (!localMode && (auth.isLoading || auth.hasError)) return null;

      final loggedIn = auth.value != null || localMode;
      final loggingIn = state.matchedLocation == AppRoutes.login;

      if (!loggedIn) return loggingIn ? null : AppRoutes.login;
      if (loggingIn) return AppRoutes.home;
      return null;
    },
    routes: [
      GoRoute(
        path: AppRoutes.login,
        builder: (context, state) => const LoginScreen(),
      ),
      // Outside the shell: the timeline is a drill-down of Home's recent
      // list, reached from there rather than being a top-level destination.
      // It pushes over the nav bar and gets a back button for free.
      GoRoute(
        path: AppRoutes.timeline,
        builder: (context, state) => const TimelineScreen(),
      ),
      // Outside the shell for the same reason the timeline is: it is a
      // drill-down from Home's pump row, not a sixth place to be. It pushes
      // over the nav bar and gets a back button for free.
      GoRoute(
        path: AppRoutes.fridge,
        builder: (context, state) => const FridgeScreen(),
      ),
      // Outside the shell too: Settings is opened now and then, from the gear
      // on Home, and was not worth a fifth of the tab bar. Pushed, it gets a
      // back button for free.
      GoRoute(
        path: AppRoutes.settings,
        builder: (context, state) => const SettingsScreen(),
      ),
      // Outside the shell as well: Visits is opened from the calendar icon
      // on Home, now and then, and was a tab with no way back to where it
      // was opened from. Pushed, it gets a back button for free.
      GoRoute(
        path: AppRoutes.appointments,
        builder: (context, state) => const AppointmentsScreen(),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) =>
            _NavigationShell(navigationShell: navigationShell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.home,
                builder: (context, state) => const HomeScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.insights,
                builder: (context, state) => const InsightsScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.growth,
                builder: (context, state) => const GrowthScreen(),
              ),
            ],
          ),
        ],
      ),
    ],
  );
});

/// Bridges auth and local-mode state to a [Listenable] for go_router.
class _AuthRefresh extends ChangeNotifier {
  _AuthRefresh(Ref ref) {
    _authSub = ref.listen(
      authStateProvider,
      (previous, next) => notifyListeners(),
      fireImmediately: true,
    );
    _localSub = ref.listen(
      localModeProvider,
      (previous, next) => notifyListeners(),
    );
  }

  late final ProviderSubscription _authSub;
  late final ProviderSubscription _localSub;

  @override
  void dispose() {
    _authSub.close();
    _localSub.close();
    super.dispose();
  }
}

class _NavigationShell extends ConsumerWidget {
  const _NavigationShell({required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Nursery mode replaces the whole shell rather than living inside it: the
    // navigation bar is one of the things it exists to remove (#29). Done
    // here rather than as a route so the branches keep their state — leaving
    // the mode puts you back on the tab you left from.
    if (ref.watch(displayModeProvider) == DisplayMode.nursery) {
      return const PageTitle('Nursery mode', child: NurseryScreen());
    }

    return Scaffold(
      body: PageTitleGate(
        open: ModalRoute.isCurrentOf(context) ?? true,
        child: navigationShell,
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: navigationShell.currentIndex,
        onDestinationSelected: (index) => navigationShell.goBranch(
          index,
          initialLocation: index == navigationShell.currentIndex,
        ),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Icon(Icons.insights_outlined),
            selectedIcon: Icon(Icons.insights),
            label: 'Insights',
          ),
          NavigationDestination(
            icon: Icon(Icons.monitor_weight_outlined),
            selectedIcon: Icon(Icons.monitor_weight),
            label: 'Growth',
          ),
        ],
      ),
    );
  }
}
