import 'package:flutter_test/flutter_test.dart';

import 'package:baby_app/core/format/unit_system.dart';
import 'package:baby_app/core/format/volume_entry.dart';
import 'package:baby_app/core/format/volume_format.dart';

/// Typing an amount in ounces while storage stays millilitres. The risk is
/// not the arithmetic, it is the round trip: a value converted out and back
/// on every edit walks away from what was entered.
void main() {
  group('which unit is offered first', () {
    test('and the display agrees with it', () {
      // The two have to match: opening in ml and reading back "5 fl oz
      // (148 ml)" makes the app look like it changed the number.
      expect(formatVolume(150, UnitSystem.us), startsWith('150 ml'));
      expect(formatVolume(150, UnitSystem.metric), '150 ml');
    });
  });

  group('conversion', () {
    test('ounces convert both ways', () {
      expect(VolumeUnit.flOz.toMl(5), closeTo(147.87, 0.01));
      expect(VolumeUnit.flOz.fromMl(147.87), closeTo(5, 0.001));
    });

    test('agrees with the display formatter', () {
      // Two paths to the same number; if they drift, an amount would read
      // differently on the row it was just typed on.
      final stored = VolumeUnit.flOz.toMl(5);
      expect(formatFlOz(stored), '5');
      expect(VolumeUnit.flOz.fieldText(stored), '5');
    });
  });

  group('what the field opens with', () {
    test('drops a trailing .0 so there is nothing to delete first', () {
      expect(VolumeUnit.ml.fieldText(120), '120');
      expect(VolumeUnit.flOz.fieldText(VolumeUnit.flOz.toMl(4)), '4');
    });

    test('keeps one decimal where it matters', () {
      expect(VolumeUnit.ml.fieldText(62.5), '62.5');
      expect(VolumeUnit.flOz.fieldText(150), '5.1');
    });

    test('rounds rather than truncating', () {
      expect(VolumeUnit.ml.fieldText(120.06), '120.1');
    });
  });

  group('resolveAmountMl', () {
    test('keeps an untouched amount exactly as it was stored', () {
      // The whole point: 150 ml is showing as "5.1" fl oz, and nobody has
      // typed. Re-parsing the field would save 150.8 back.
      expect(
        resolveAmountMl(
          typed: 5.1,
          unit: VolumeUnit.flOz,
          storedMl: 150,
          edited: false,
        ),
        150,
      );
    });

    test('re-derives once the field has actually been typed in', () {
      expect(
        resolveAmountMl(
          typed: 5,
          unit: VolumeUnit.flOz,
          storedMl: 150,
          edited: true,
        ),
        closeTo(147.87, 0.01),
      );
    });

    test('converts when there is nothing stored to preserve', () {
      expect(
        resolveAmountMl(
          typed: 120,
          unit: VolumeUnit.ml,
          storedMl: null,
          edited: false,
        ),
        120,
      );
    });

    test('an empty field with nothing stored resolves to nothing', () {
      expect(
        resolveAmountMl(
          typed: null,
          unit: VolumeUnit.ml,
          storedMl: null,
          edited: false,
        ),
        isNull,
      );
    });

    test(
      'clearing an edited field drops the amount rather than reviving it',
      () {
        // Pumping allows an amount-less session, and someone who deletes what
        // they typed means it.
        expect(
          resolveAmountMl(
            typed: null,
            unit: VolumeUnit.ml,
            storedMl: 120,
            edited: true,
          ),
          isNull,
        );
      },
    );
  });
}
