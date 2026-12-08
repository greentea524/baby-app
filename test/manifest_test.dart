import 'dart:convert';
import 'dart:io';

import 'package:baby_app/core/app_info.dart';
import 'package:baby_app/core/theme/app_theme.dart';
import 'package:flutter_test/flutter_test.dart';

/// The PWA manifest, checked because nothing else reads it (#29).
///
/// It is JSON in `web/`, so no widget test loads it and a typo there is
/// invisible until an installed app misbehaves on someone's device.
void main() {
  final manifest =
      jsonDecode(File('web/manifest.json').readAsStringSync())
          as Map<String, dynamic>;

  test('does not lock the app to portrait', () {
    // It was "portrait-primary", which an installed PWA honours — so the
    // iPad simply refused to rotate, whatever the layouts could handle.
    expect(manifest['orientation'], 'any');
  });

  test('still installs as an app rather than a browser tab', () {
    // The rest of the manifest is what makes nursery mode worth having on a
    // stand: no address bar, no tab strip.
    expect(manifest['display'], 'standalone');
    expect(manifest['name'], isNotEmpty);
    expect(manifest['icons'], isNotEmpty);
  });

  test('keeps the quick-log shortcuts', () {
    final shortcuts = manifest['shortcuts'] as List<dynamic>;
    expect(
      shortcuts.map((s) => (s as Map<String, dynamic>)['url']),
      containsAll(<String>['./?action=feed', './?action=diaper']),
    );
  });

  test('platform display names match appName', () {
    expect(manifest['name'], appName);
    expect(manifest['short_name'], appName);

    final indexHtml = File('web/index.html').readAsStringSync();
    expect(indexHtml, contains('<title>$appName</title>'));
    expect(
      indexHtml,
      contains('<meta name="apple-mobile-web-app-title" content="$appName">'),
    );

    final androidManifest = File(
      'android/app/src/main/AndroidManifest.xml',
    ).readAsStringSync();
    expect(androidManifest, contains('android:label="$appName"'));
    expect(androidManifest, isNot(contains('android:label="baby_app"')));

    final infoPlist = File('ios/Runner/Info.plist').readAsStringSync();
    expect(
      infoPlist,
      matches(
        RegExp(
          '<key>CFBundleDisplayName</key>\\s*<string>${RegExp.escape(appName)}</string>',
        ),
      ),
    );
  });

  test('uses dark surface for web splash and theme-color in dark mode', () {
    final surface = AppTheme.dark().colorScheme.surface;
    final darkHex =
        '#${(surface.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';
    final indexHtml = File('web/index.html').readAsStringSync();

    expect(
      indexHtml,
      contains(
        '<meta name="theme-color" media="(prefers-color-scheme: light)" content="#7E9BD0">',
      ),
    );
    expect(
      indexHtml,
      contains(
        '<meta name="theme-color" media="(prefers-color-scheme: dark)" content="$darkHex">',
      ),
    );

    final darkMedia = RegExp(
      r'@media\s*\(prefers-color-scheme:\s*dark\)\s*\{([\s\S]*?\})\s*\}',
    ).firstMatch(indexHtml);
    expect(darkMedia, isNotNull);
    final darkCss = darkMedia!.group(1)!;
    expect(darkCss, contains('html'));
    expect(darkCss, contains('#app-loading'));
    expect(darkCss, contains('background: $darkHex'));
    expect(darkMedia.start, greaterThan(indexHtml.indexOf('#app-loading {')));
  });
}
