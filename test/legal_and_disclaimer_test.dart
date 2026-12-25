import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:baby_app/core/app_info.dart';
import 'package:baby_app/core/auth/auth_providers.dart';
import 'package:baby_app/core/theme/theme_mode_provider.dart';
import 'package:baby_app/data/repositories/repository_providers.dart';
import 'package:baby_app/features/auth/login_screen.dart';
import 'package:baby_app/features/home/home_screen.dart';
import 'package:baby_app/features/legal/privacy_link.dart';
import 'package:baby_app/features/settings/settings_screen.dart';

void main() {
  group('legalDocumentUri', () {
    test('builds hosted URIs and normalizes slashes', () {
      expect(
        legalDocumentUri(privacyPolicyPath),
        Uri.parse('$legalBaseUrl/privacy.html'),
      );
      expect(
        legalDocumentUri(termsOfUsePath),
        Uri.parse('$legalBaseUrl/terms.html'),
      );
      expect(
        legalDocumentUri('privacy.html', baseUrl: 'https://example.com///'),
        Uri.parse('https://example.com/privacy.html'),
      );
    });
  });

  testWidgets('MedicalNotice renders non-medical disclaimer', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: MedicalNotice())),
    );
    expect(find.text(medicalDisclaimerText), findsOneWidget);
  });

  testWidgets('LoginScreen exposes Privacy policy and Terms of use on native '
      'builds and launches hosted URLs (#51, #77)', (tester) async {
    final launched = <Uri>[];
    debugLegalUrlLauncher = (uri) async {
      launched.add(uri);
      return true;
    };
    addTearDown(() => debugLegalUrlLauncher = null);

    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: LoginScreen())),
    );

    final privacy = find.widgetWithText(TextButton, 'Privacy policy');
    final terms = find.widgetWithText(TextButton, 'Terms of use');
    expect(privacy, findsOneWidget);
    expect(terms, findsOneWidget);

    await tester.ensureVisible(privacy);
    await tester.tap(privacy);
    await tester.ensureVisible(terms);
    await tester.tap(terms);
    await tester.pump();

    expect(launched, [
      Uri.parse('$legalBaseUrl/privacy.html'),
      Uri.parse('$legalBaseUrl/terms.html'),
    ]);
  });

  testWidgets(
    'SettingsScreen exposes Privacy policy, Terms of use, and medical '
    'disclaimer on native builds (#51, #77)',
    (tester) async {
      final launched = <Uri>[];
      debugLegalUrlLauncher = (uri) async {
        launched.add(uri);
        return true;
      };
      addTearDown(() => debugLegalUrlLauncher = null);

      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            authStateProvider.overrideWith((ref) => Stream.value(null)),
            babiesStreamProvider.overrideWith((ref) => Stream.value(const [])),
          ],
          child: const MaterialApp(home: SettingsScreen()),
        ),
      );
      await tester.pumpAndSettle();

      final privacy = find.text('Privacy policy');
      await tester.scrollUntilVisible(privacy, 300);
      expect(privacy, findsOneWidget);
      await tester.tap(privacy);
      await tester.pump();

      final terms = find.text('Terms of use');
      await tester.scrollUntilVisible(terms, 300);
      expect(terms, findsOneWidget);
      await tester.tap(terms);
      await tester.pump();

      final notice = find.byKey(const ValueKey('settings-medical-notice'));
      await tester.scrollUntilVisible(notice, 300);
      expect(notice, findsOneWidget);
      expect(find.text(medicalDisclaimerText), findsOneWidget);

      expect(launched, [
        Uri.parse('$legalBaseUrl/privacy.html'),
        Uri.parse('$legalBaseUrl/terms.html'),
      ]);
    },
  );

  testWidgets('Home onboarding shows medical notice before adding a baby', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          authStateProvider.overrideWith((ref) => Stream.value(null)),
          babiesStreamProvider.overrideWith((ref) => Stream.value(const [])),
          mayStartHouseholdProvider.overrideWith((ref) async => true),
          incomingInvitesProvider.overrideWith((ref) => Stream.value(const [])),
          recentStaysProvider.overrideWith((ref) => Stream.value(const [])),
        ],
        child: const MaterialApp(home: HomeScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Add your baby to start logging'), findsOneWidget);
    expect(find.text(medicalDisclaimerText), findsOneWidget);
  });
}
