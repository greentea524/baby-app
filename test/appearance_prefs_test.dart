import 'package:baby_app/core/theme/app_accent.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AppAccent', () {
    test('resolves a stored name', () {
      expect(AppAccent.fromName('sage'), AppAccent.sage);
      expect(AppAccent.fromName('lavender'), AppAccent.lavender);
    });

    test('falls back for an unset or unknown value', () {
      // Someone on a newer build could store an accent this one has never
      // heard of; that must not break theming.
      expect(AppAccent.fromName(null), AppAccent.blue);
      expect(AppAccent.fromName('chartreuse'), AppAccent.blue);
    });
  });
}
