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
import 'package:material_ui/material_ui.dart';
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

  // The picture a link to the site shows when it is shared: in messages, on
  // social sites, in search results. 1200 x 630 is the size they all crop
  // to. Last, so it shows the Home screenshot just taken.
  testWidgets('social card', (tester) async {
    late ui.Image home;
    late ui.Image icon;
    await tester.runAsync(() async {
      Future<ui.Image> decode(String path) async {
        final codec = await ui.instantiateImageCodec(
          File(path).readAsBytesSync(),
        );
        return (await codec.getNextFrame()).image;
      }

      home = await decode('$_out/home.png');
      icon = await decode('web/icons/Icon-512.png');
    });
    tester.view.physicalSize = const Size(1200, 630);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        home: RepaintBoundary(
          key: const ValueKey('shot'),
          // Material for its text style: outside one, text is drawn in the
          // debug style, underlined in yellow.
          child: Material(
            child: DefaultTextStyle.merge(
              style: const TextStyle(fontFamily: 'Roboto'),
              child: _SocialCard(home: home, icon: icon),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await _save(tester, 'social-card', scale: 1);
  });
}

/// The share picture: what the app is, in a line, beside its Home screen.
/// Colours from web/website.html, so the card and the page match.
class _SocialCard extends StatelessWidget {
  const _SocialCard({required this.home, required this.icon});

  final ui.Image home;
  final ui.Image icon;

  static const _accent = Color(0xFF4F6FAE);
  static const _deep = Color(0xFF3D5C96);

  @override
  Widget build(BuildContext context) {
    const white = Colors.white;
    Widget pill(String text) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
      decoration: BoxDecoration(
        color: white.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(40),
      ),
      child: Text(
        text,
        style: const TextStyle(
          color: white,
          fontSize: 22,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [_accent, _deep],
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(72, 0, 64, 0),
        child: Row(
          children: [
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(18),
                        child: SizedBox(
                          width: 72,
                          height: 72,
                          child: RawImage(image: icon, fit: BoxFit.cover),
                        ),
                      ),
                      const SizedBox(width: 20),
                      const Text(
                        'Baby App',
                        style: TextStyle(
                          color: white,
                          fontSize: 40,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 36),
                  const Text(
                    'One shared log for\nevery caregiver',
                    style: TextStyle(
                      color: white,
                      fontSize: 58,
                      height: 1.1,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    'Feeds, diapers, sleep, pumping and growth,\n'
                    'on every phone in the house.',
                    style: TextStyle(
                      color: white.withValues(alpha: 0.88),
                      fontSize: 26,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 32),
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      pill('No ads'),
                      pill('Works offline'),
                      pill('Every caregiver'),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 48),
            // The top of Home, in a phone's rounded frame, running off the
            // bottom of the card.
            Transform.translate(
              offset: const Offset(0, 70),
              child: Container(
                width: 340,
                height: 630,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFF1B1D23),
                  borderRadius: BorderRadius.circular(48),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(38),
                  child: RawImage(
                    image: home,
                    fit: BoxFit.fitWidth,
                    alignment: Alignment.topCenter,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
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
Future<void> _save(
  WidgetTester tester,
  String name, {
  double scale = _scale,
}) async {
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
      final image = await boundary.toImage(pixelRatio: scale);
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
    await (FontLoader(_emoji)
          ..addFont(Future.value(ByteData.sublistView(file.readAsBytesSync()))))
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
