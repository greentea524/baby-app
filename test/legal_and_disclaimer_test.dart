import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:baby_app/core/auth/auth_providers.dart';
import 'package:baby_app/core/theme/theme_mode_provider.dart';
import 'package:baby_app/data/repositories/repository_providers.dart';
import 'package:baby_app/features/home/home_screen.dart';
import 'package:baby_app/features/legal/privacy_link.dart';
import 'package:baby_app/features/settings/settings_screen.dart';

void main() {
  testWidgets('MedicalNotice renders non-medical disclaimer', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: MedicalNotice())),
    );
    expect(find.text(medicalDisclaimerText), findsOneWidget);
  });

  testWidgets('SettingsScreen displays the non-medical tracking disclaimer', (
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
        ],
        child: const MaterialApp(home: SettingsScreen()),
      ),
    );
    await tester.pumpAndSettle();

    final notice = find.byKey(const ValueKey('settings-medical-notice'));
    await tester.scrollUntilVisible(notice, 300);
    expect(notice, findsOneWidget);
    expect(find.text(medicalDisclaimerText), findsOneWidget);
  });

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

  testWidgets('LegalLinks composes cleanly beside LoginScreen constraints', (
    tester,
  ) async {
    // Off-web builds intentionally hide links until native URL launching (#51)
    // is added, without crashing or overflowing.
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: Center(child: LegalLinks())),
      ),
    );
    expect(tester.takeException(), isNull);
  });
}
