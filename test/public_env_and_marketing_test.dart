import 'dart:io';

import 'package:flutter/material.dart';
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
      expect(
        rendered,
        contains('content="https://a-baby-app.web.app/icons/Icon-512.png"'),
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
  });
}
