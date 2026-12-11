// Screenshots of the app for the marketing page (web/website.html).
//
// Draws the real screens, through the real router and theme, over the demo
// household in demo_household.dart, and writes each one as a PNG to
// web/screenshots/. Nothing here talks to Firebase.
//
// Run it with the wrapper, which sets the time of day so the Home card and
// the day's charts have an afternoon's worth in them:
//
//   dart run tool/screenshots/run.dart
//
// `flutter test tool/screenshots` works too, at whatever the clock says.
// Kept out of test/ on purpose: it writes files, and it is not a test.

import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:baby_app/core/auth/auth_providers.dart';
import 'package:baby_app/core/layout/content_width.dart';
import 'package:baby_app/core/router/app_router.dart';
import 'package:baby_app/core/theme/app_accent.dart';
import 'package:baby_app/core/theme/app_theme.dart';
import 'package:baby_app/core/theme/theme_mode_provider.dart';
import 'package:baby_app/data/repositories/repository_providers.dart';

import 'demo_household.dart';

const _out = 'web/screenshots';

/// A phone, in logical pixels, and the scale the PNG is written at.
const _phone = Size(390, 844);
// As wide as nursery mode draws; any wider is margin.
const _tablet = Size(900, 660);
const _scale = 2.0;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await _loadFonts();
    Directory(_out).createSync(recursive: true);
  });

  Future<ProviderContainer> open(
    WidgetTester tester, {
    Size size = _phone,
    Map<String, Object> prefs = const {},
  }) async {
    // Test-only, and this is a test in all but location: it lives outside
    // test/ so the suite does not run it.
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({
      // Reminders on, so Home says when the next feed is due.
      'reminder_mode': 'fixedInterval',
      'reminder_interval_minutes': 180,
      'show_pumping_action': true,
      'show_sleep': true,
      'show_fridge': true,
      ...prefs,
    });
    final stored = await SharedPreferences.getInstance();
    final demo = DemoHousehold(DateTime.now());

    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(stored),
        authStateProvider.overrideWith(
          (ref) => Stream.value(_DemoUser('alex', 'Alex')),
        ),
        babiesRepositoryProvider.overrideWithValue(null),
        babiesStreamProvider.overrideWith((ref) => Stream.value([demo.baby])),
        mayStartHouseholdProvider.overrideWith((ref) async => true),
        notificationPrefsRepositoryProvider.overrideWithValue(null),
        feedingRepositoryProvider.overrideWithValue(DemoFeeds(demo.feeds)),
        diaperRepositoryProvider.overrideWithValue(DemoDiapers(demo.diapers)),
        sleepRepositoryProvider.overrideWithValue(DemoSleeps(demo.sleeps)),
        pumpingRepositoryProvider.overrideWithValue(DemoPumps(demo.pumps)),
        medicationRepositoryProvider.overrideWithValue(DemoMeds(demo.meds)),
        checksRepositoryProvider.overrideWithValue(DemoChecks(demo.checks)),
        staysRepositoryProvider.overrideWithValue(DemoStays()),
        growthRepositoryProvider.overrideWithValue(DemoGrowth(demo.growth)),
        appointmentsRepositoryProvider.overrideWithValue(
          DemoAppointments(demo.appointments),
        ),
        fridgeRepositoryProvider.overrideWithValue(DemoFridge(demo.fridge)),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const RepaintBoundary(key: ValueKey('shot'), child: _App()),
      ),
    );
    await _settle(tester);
    return container;
  }

  /// Switches to a tab of the bottom bar.
  Future<void> tab(
    WidgetTester tester,
    ProviderContainer container,
    String location,
  ) async {
    container.read(routerProvider).go(location);
    await _settle(tester);
  }

  /// Opens a page over Home, the way the app does, back arrow and all.
  Future<void> push(
    WidgetTester tester,
    ProviderContainer container,
    String location,
  ) async {
    unawaited(container.read(routerProvider).push(location));
    await _settle(tester);
  }

  Future<void> insightsTopic(WidgetTester tester, String topic) async {
    await tester.tap(find.widgetWithText(Tab, topic));
    await _settle(tester);
  }

  testWidgets('home', (tester) async {
    await open(tester);
    await _save(tester, 'home');
  });

  testWidgets('home, dark', (tester) async {
    await open(tester, prefs: {'theme_mode': 'dark'});
    await _save(tester, 'home-dark');
  });

  testWidgets('insights: overview', (tester) async {
    final c = await open(tester);
    await tab(tester, c, AppRoutes.insights);
    await _save(tester, 'insights');
  });

  testWidgets('insights: sleep', (tester) async {
    final c = await open(tester);
    await tab(tester, c, AppRoutes.insights);
    await insightsTopic(tester, 'Sleep');
    await _save(tester, 'insights-sleep');
  });

  testWidgets('insights: feeds', (tester) async {
    final c = await open(tester);
    await tab(tester, c, AppRoutes.insights);
    await insightsTopic(tester, 'Feeds');
    await _save(tester, 'insights-feeds');
  });

  testWidgets('growth', (tester) async {
    final c = await open(tester);
    await tab(tester, c, AppRoutes.growth);
    await _save(tester, 'growth');
  });

  testWidgets('timeline', (tester) async {
    final c = await open(tester);
    await push(tester, c, AppRoutes.timeline);
    await _save(tester, 'timeline');
  });

  testWidgets('fridge', (tester) async {
    final c = await open(tester);
    await push(tester, c, AppRoutes.fridge);
    await _save(tester, 'fridge');
  });

  testWidgets('nursery', (tester) async {
    await open(tester, size: _tablet, prefs: {'display_mode': 'nursery'});
    await _save(tester, 'nursery');
  });
}

class _App extends ConsumerWidget {
  const _App();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final seed = ref.watch(accentProvider).seed;
    return MaterialApp.router(
      debugShowCheckedModeBanner: false,
      theme: _withEmoji(AppTheme.light(seed)),
      darkTheme: _withEmoji(AppTheme.dark(seed)),
      themeMode: ref.watch(themeModeProvider),
      routerConfig: ref.watch(routerProvider),
      builder: (context, child) =>
          ContentWidth(child: child ?? const SizedBox()),
    );
  }
}

/// A browser finds a colour emoji font for the baby's avatar by itself; the
/// test renderer only looks where it is told.
ThemeData _withEmoji(ThemeData theme) => theme.copyWith(
  textTheme: theme.textTheme.apply(fontFamilyFallback: const [_emoji]),
  primaryTextTheme: theme.primaryTextTheme.apply(
    fontFamilyFallback: const [_emoji],
  ),
);

const _emoji = 'Emoji';

/// Waits for the streams to deliver and the page to stop moving, without
/// waiting on anything that never stops (a ticking timer, a spinner).
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 300));
  }
}

/// Writes what is on screen to web/screenshots/[name].png.
Future<void> _save(WidgetTester tester, String name) async {
  // Tests draw elevation as a flat outline so goldens do not depend on the
  // shadow code. A screenshot wants the real thing, so repaint everything,
  // repaint boundaries included, with shadows on.
  debugDisableShadows = false;
  try {
    void repaint(RenderObject object) {
      object.markNeedsPaint();
      object.visitChildren(repaint);
    }

    tester.binding.renderViews.forEach(repaint);
    await tester.pump();
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(const ValueKey('shot')),
    );
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: _scale);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$_out/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
      image.dispose();
    });
  } finally {
    debugDisableShadows = true;
  }
  // Take the tree down while the test still owns it, so its timers go too.
  await tester.pumpWidget(const SizedBox());
}

/// Tests draw every glyph as a box unless real fonts are loaded. Roboto and
/// the Material icons ship with the Flutter SDK, so take them from there.
Future<void> _loadFonts() async {
  final fonts = '${_flutterRoot()}/bin/cache/artifacts/material_fonts';
  ByteData read(String file) =>
      ByteData.sublistView(File('$fonts/$file').readAsBytesSync());

  // Under its own name, and under the name tests give text that names no
  // font (a chart's axis labels), which an app would draw in Roboto too.
  for (final family in const ['Roboto', 'Segoe UI']) {
    final loader = FontLoader(family);
    for (final weight in const [
      'thin',
      'light',
      'regular',
      'italic',
      'medium',
      'bold',
      'black',
    ]) {
      loader.addFont(Future.value(read('roboto-$weight.ttf')));
    }
    await loader.load();
  }

  await (FontLoader(
    'MaterialIcons',
  )..addFont(Future.value(read('materialicons-regular.otf')))).load();

  // Colour emoji, where the system has a font for them: Windows does.
  for (final path in const [
    'C:/Windows/Fonts/seguiemj.ttf',
    '/System/Library/Fonts/Apple Color Emoji.ttc',
    '/usr/share/fonts/truetype/noto/NotoColorEmoji.ttf',
  ]) {
    final file = File(path);
    if (!file.existsSync()) continue;
    await (FontLoader(_emoji)..addFont(
          Future.value(ByteData.sublistView(file.readAsBytesSync())),
        ))
        .load();
    break;
  }
}

/// The Flutter SDK this is running under: FLUTTER_ROOT when the tool sets
/// it, otherwise worked out from flutter_tester's own path,
/// `<root>/bin/cache/artifacts/engine/<platform>/flutter_tester`.
String _flutterRoot() {
  final env = Platform.environment['FLUTTER_ROOT'];
  if (env != null && env.isNotEmpty) return env;
  var dir = File(Platform.resolvedExecutable).parent;
  for (var i = 0; i < 5; i++) {
    dir = dir.parent;
  }
  return dir.path;
}

class _DemoUser implements User {
  _DemoUser(this.uid, this.displayName);

  @override
  final String uid;

  @override
  final String? displayName;

  @override
  String? get email => '${displayName!.toLowerCase()}@example.com';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
