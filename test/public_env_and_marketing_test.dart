import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:baby_app/core/app_env.dart';
import 'package:baby_app/core/auth/auth_providers.dart';
import 'package:baby_app/core/theme/theme_mode_provider.dart';
import 'package:baby_app/data/repositories/repository_providers.dart';
import 'package:baby_app/features/auth/login_screen.dart';
import 'package:baby_app/features/home/home_screen.dart';
import 'package:baby_app/firebase_options.dart';

import '../tool/build_marketing_site.dart';

void main() {
  group('Firebase environment options (#67)', () {
    test('defines isolated private and public web configs', () {
      expect(DefaultFirebaseOptions.web.projectId, 'baby-6f5b0');
      expect(DefaultFirebaseOptions.webPublic.projectId, 'a-baby-app');
      expect(
        DefaultFirebaseOptions.webPublic.authDomain,
        'a-baby-app.firebaseapp.com',
      );
      expect(kInviteOnly, isTrue);
    });
  });

  group('Public vs private invite gating (#67)', () {
    testWidgets(
      'LoginScreen shows invite note on private and hides on public',
      (tester) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [inviteOnlyProvider.overrideWithValue(true)],
            child: const MaterialApp(home: LoginScreen()),
          ),
        );
        expect(find.text('Access is by invitation.'), findsOneWidget);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [inviteOnlyProvider.overrideWithValue(false)],
            child: const MaterialApp(home: LoginScreen()),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Access is by invitation.'), findsNothing);
      },
    );

    testWidgets(
      'public build allows household creation without querying allowedUsers',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPreferencesProvider.overrideWithValue(prefs),
              inviteOnlyProvider.overrideWithValue(false),
              authStateProvider.overrideWith((ref) => Stream.value(null)),
              babiesStreamProvider.overrideWith(
                (ref) => Stream.value(const []),
              ),
              incomingInvitesProvider.overrideWith(
                (ref) => Stream.value(const []),
              ),
              recentStaysProvider.overrideWith((ref) => Stream.value(const [])),
            ],
            child: const MaterialApp(home: HomeScreen()),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Add your baby to start logging'), findsOneWidget);
        expect(find.text('Access is by invitation'), findsNothing);
      },
    );
  });

  group('build_marketing_site (#67 Option A)', () {
    test('rewrites website.html cleanly for public two-site hosting', () {
      final raw = File('web/website.html').readAsStringSync();
      final rendered = renderMarketingHtml(
        raw,
        siteUrl: 'https://a-baby-app.web.app',
        appUrl: 'https://a-babyapp.web.app',
        publicRelease: true,
      );

      expect(rendered, isNot(contains('baby-6f5b0')));
      // Assets served by the marketing site itself (see the SEO test).
      expect(
        rendered,
        contains('https://a-baby-app.web.app/screenshots/social-card.png'),
      );
      expect(rendered, contains('href="https://a-babyapp.web.app"'));
      expect(rendered, contains('href="/privacy.html"'));
      expect(rendered, contains('href="/terms.html"'));
      expect(rendered, contains('href="/privacy.html#delete-account"'));
      expect(rendered, isNot(contains('Access is by invitation.')));
      expect(
        rendered,
        contains(
          'Use on your own device with no account, or sign in with Google',
        ),
      );
      expect(rendered, contains('Local-only or cloud sync'));
      expect(rendered, isNot(contains('store-badge')));
      expect(rendered, isNot(contains('Coming to the')));
      expect(rendered, contains('iPhone &amp; iPad'));
      expect(rendered, contains('Android'));
      expect(rendered, contains('Mac, Windows &amp; Chromebook'));
    });

    test('is ready for search engines and link previews', () {
      final raw = File('web/website.html').readAsStringSync();
      final rendered = renderMarketingHtml(
        raw,
        siteUrl: 'https://a-baby-app.web.app/',
        appUrl: 'https://a-babyapp.web.app',
      );
      // Google Search Console's ownership check for the public site.
      expect(
        rendered,
        contains(
          '<meta name="google-site-verification" '
          'content="t6H90srLrJEAjroHCRjpMVRhdjLfpI6czv5_eFXgZMM">',
        ),
      );
      // Indexed at its own address, not the private copy's.
      expect(rendered, isNot(contains('noindex')));
      expect(raw, contains('<meta name="robots" content="noindex">'));
      expect(
        rendered,
        contains('<link rel="canonical" href="https://a-baby-app.web.app/">'),
      );
      expect(
        rendered,
        contains(
          '<meta property="og:url" content="https://a-baby-app.web.app/">',
        ),
      );
      // A real share picture, at 1200 x 630, served by the marketing site.
      expect(
        rendered,
        contains(
          'content="https://a-baby-app.web.app/screenshots/social-card.png"',
        ),
      );
      expect(File('web/screenshots/social-card.png').existsSync(), isTrue);
      expect(
        rendered,
        contains('name="twitter:card" content="summary_large_image"'),
      );
      // Structured data that parses, pointing at the app.
      final ld = RegExp(
        r'<script type="application/ld\+json">(.*?)</script>',
        dotAll: true,
      ).firstMatch(rendered)!;
      final data = jsonDecode(ld.group(1)!) as Map<String, dynamic>;
      expect(data['@type'], 'SoftwareApplication');
      expect(data['url'], 'https://a-babyapp.web.app');
      expect(
        data['image'],
        'https://a-baby-app.web.app/screenshots/social-card.png',
      );
    });

    test('writes robots.txt and a sitemap of its pages', () {
      expect(
        robotsTxt('https://a-baby-app.web.app/'),
        'User-agent: *\nAllow: /\n\n'
        'Sitemap: https://a-baby-app.web.app/sitemap.xml\n',
      );
      final xml = sitemapXml(
        'https://a-baby-app.web.app',
        DateTime.utc(2026, 12, 19),
      );
      for (final page in ['/', '/privacy.html', '/terms.html']) {
        expect(xml, contains('<loc>https://a-baby-app.web.app$page</loc>'));
      }
      expect(xml, contains('<lastmod>2026-12-19</lastmod>'));
      expect(xml, startsWith('<?xml version="1.0" encoding="UTF-8"?>'));
    });
  });
}
