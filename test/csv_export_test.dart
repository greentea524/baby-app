import 'package:baby_app/core/format/unit_system.dart';
import 'package:baby_app/data/models/baby.dart';
import 'package:baby_app/data/models/diaper_event.dart';
import 'package:baby_app/data/models/feeding_event.dart';
import 'package:baby_app/data/models/growth_measurement.dart';
import 'package:baby_app/data/models/medication_event.dart';
import 'package:baby_app/data/models/milk_kind.dart';
import 'package:baby_app/data/models/pumping_event.dart';
import 'package:baby_app/features/export/csv_export.dart';
import 'package:baby_app/features/export/export_data.dart';
import 'package:flutter_test/flutter_test.dart';

ExportData _data({
  List<FeedingEvent> feedings = const [],
  List<DiaperEvent> diapers = const [],
  List<GrowthMeasurement> growth = const [],
  List<PumpingEvent> pumps = const [],
  List<MedicationEvent> meds = const [],
  UnitSystem units = UnitSystem.us,
}) => ExportData(
  units: units,
  baby: Baby(
    id: 'b',
    name: 'Ada',
    birthDate: DateTime(2026, 1, 1),
    ownerUid: 'u',
    members: const {'u': CaregiverRole.owner},
  ),
  start: DateTime(2026, 7, 1),
  end: DateTime(2026, 7, 25),
  feedings: feedings,
  diapers: diapers,
  growth: growth,
  pumps: pumps,
  meds: meds,
);

void main() {
  group('escapeCsv', () {
    test('leaves plain values untouched', () {
      expect(escapeCsv('bottle'), 'bottle');
    });

    test('quotes and doubles embedded quotes, commas, newlines', () {
      expect(escapeCsv('a,b'), '"a,b"');
      expect(escapeCsv('say "hi"'), '"say ""hi"""');
      expect(escapeCsv('line1\nline2'), '"line1\nline2"');
    });

    test('defuses a cell a spreadsheet would evaluate', () {
      // Excel, Numbers and Sheets all read these four as the start of an
      // expression, so without this a note arrives at the pediatrician as a
      // live formula rather than as the text someone typed.
      expect(escapeCsv('=1+1'), "'=1+1");
      expect(escapeCsv('+1'), "'+1");
      expect(escapeCsv('-1+1'), "'-1+1");
      expect(escapeCsv('@SUM(A1)'), "'@SUM(A1)");
    });

    test('defuses one hidden behind leading whitespace', () {
      // Excel trims the whitespace before it decides, so the tab is no
      // defence on its own.
      expect(escapeCsv('\t=1+1'), "'\t=1+1");
      expect(escapeCsv('\r=1+1'), '"\'\r=1+1"');
    });

    test('leaves an operator that is not leading alone', () {
      // Only the first character decides, so ordinary prose keeps its shape.
      expect(escapeCsv('7am-9am'), '7am-9am');
      expect(escapeCsv('weight = fine'), 'weight = fine');
      expect(escapeCsv('2026-07-01'), '2026-07-01');
    });

    test('still quotes a defused value that needs it', () {
      // The two jobs compose: the apostrophe goes inside the quotes, or the
      // row shears apart on the very comma the quoting was there to protect.
      expect(escapeCsv('=a,b'), '"\'=a,b"');
      expect(escapeCsv('=say "hi"'), '"\'=say ""hi"""');
    });
  });

  group('buildCsv', () {
    test('writes a header row', () {
      final csv = buildCsv(_data());
      expect(csv.split('\n').first, startsWith('Type,Date,Time,Subtype'));
    });

    test('emits one row per entry, sorted by time across types', () {
      final csv = buildCsv(
        _data(
          feedings: [
            FeedingEvent(
              id: 'f',
              type: FeedingType.bottle,
              startTime: DateTime(2026, 7, 2, 9, 30),
              amountMl: 120,
            ),
          ],
          diapers: [
            DiaperEvent(
              id: 'd',
              type: DiaperType.wet,
              time: DateTime(2026, 7, 1, 8),
            ),
          ],
          growth: [
            GrowthMeasurement(
              id: 'g',
              date: DateTime(2026, 7, 3),
              weightKg: 7.5,
            ),
          ],
        ),
      );
      final lines = csv.trim().split('\n');
      expect(lines.length, 4); // header + 3 entries
      expect(lines[1], startsWith('Diaper,2026-07-01,08:00,wet'));
      expect(lines[2], contains('Feeding,2026-07-02,09:30,bottle'));
      expect(lines[2], contains('120'));
      expect(lines[3], startsWith('Growth,2026-07-03'));
      // 7.5 kg -> 16 lb 9 oz.
      expect(lines[3], contains('16 lb 9 oz'));
    });

    test('escapes notes containing commas', () {
      final csv = buildCsv(
        _data(
          diapers: [
            DiaperEvent(
              id: 'd',
              type: DiaperType.dirty,
              time: DateTime(2026, 7, 1, 8),
              notes: 'green, seedy',
            ),
          ],
        ),
      );
      expect(csv, contains('"green, seedy"'));
    });

    test('a note written as a formula reaches the sheet as text', () {
      // Notes are free text that any caregiver on the baby can write, and
      // this file exists to be opened in a spreadsheet by someone else.
      final csv = buildCsv(
        _data(
          diapers: [
            DiaperEvent(
              id: 'd',
              type: DiaperType.dirty,
              time: DateTime(2026, 7, 1, 8),
              notes: '=HYPERLINK("http://example.invalid","Results")',
            ),
          ],
        ),
      );
      expect(csv, contains("'=HYPERLINK"));
      // Nothing left anywhere a parser would hand the cell over as a formula.
      expect(csv, isNot(contains(',=HYPERLINK')));
      expect(csv, isNot(contains('"=HYPERLINK')));
      // The whole note is still one quoted cell, with the apostrophe inside
      // the quotes and the inner quotes doubled. Splitting this row on commas
      // would show four cells, which is the reason the quoting has to survive
      // the defusing rather than being applied instead of it.
      //
      // Matched as a whole cell rather than at the end of the row: Notes has
      // not been the last column since Dose arrived, and the property here is
      // about the cell, not where it sits.
      final rows = csv.trim().split('\n');
      expect(
        rows[1],
        contains(',"\'=HYPERLINK(""http://example.invalid"",""Results"")"'),
      );
    });
  });

  test('csvFilename sanitises the baby name', () {
    final name = csvFilename(_data());
    expect(name, 'Ada-log-2026-07-01-to-2026-07-25');
  });

  group('units', () {
    // One of each row type, so every branch of the row builder is exercised.
    ExportData sample(UnitSystem units) => _data(
      units: units,
      feedings: [
        FeedingEvent(
          id: 'f',
          type: FeedingType.bottle,
          startTime: DateTime(2026, 7, 2, 9, 30),
          amountMl: 120,
        ),
      ],
      diapers: [
        DiaperEvent(
          id: 'd',
          type: DiaperType.wet,
          time: DateTime(2026, 7, 1, 8),
        ),
      ],
      growth: [
        GrowthMeasurement(
          id: 'g',
          date: DateTime(2026, 7, 3),
          weightKg: 7.5,
          heightCm: 62.5,
          headCm: 41,
        ),
      ],
    );

    for (final units in UnitSystem.values) {
      test(
        'every row has exactly as many cells as headers (${units.name})',
        () {
          // The fl oz column is conditional, and each row type repeats that
          // condition — a mismatch would silently shift every later column.
          final lines = buildCsv(sample(units)).trim().split('\n');
          final headerCount = lines.first.split(',').length;
          expect(lines.length, 4);
          for (final line in lines.skip(1)) {
            expect(line.split(','), hasLength(headerCount), reason: line);
          }
        },
      );

      test('growth values land under their own headers (${units.name})', () {
        final lines = buildCsv(sample(units)).trim().split('\n');
        final header = lines.first.split(',');
        final growth = lines
            .firstWhere((l) => l.startsWith('Growth'))
            .split(',');
        final metric = units.isMetric;
        expect(
          growth[header.indexOf(metric ? 'Weight (kg)' : 'Weight (lb oz)')],
          metric ? '7.5 kg' : '16 lb 9 oz',
        );
        expect(
          growth[header.indexOf(metric ? 'Height (cm)' : 'Height (in)')],
          metric ? '62.5 cm' : '24.6 in',
        );
        expect(
          growth[header.indexOf(metric ? 'Head (cm)' : 'Head (in)')],
          metric ? '41 cm' : '16.1 in',
        );
      });
    }

    test('a bottle says what milk was in it, under its own header', () {
      final lines = buildCsv(
        _data(
          units: UnitSystem.metric,
          feedings: [
            FeedingEvent(
              id: 'f',
              type: FeedingType.bottle,
              startTime: DateTime(2026, 7, 10, 9),
              amountMl: 120,
              milk: MilkKind.formula,
            ),
            // Logged before the question was asked: blank, not a guess.
            FeedingEvent(
              id: 'g',
              type: FeedingType.bottle,
              startTime: DateTime(2026, 7, 10, 12),
              amountMl: 90,
            ),
          ],
        ),
      ).trim().split('\n');
      final milk = lines.first.split(',').indexOf('Milk');
      expect(milk, isNonNegative);
      expect(lines[1].split(',')[milk], 'Formula');
      expect(lines[2].split(',')[milk], '');
    });

    test('metric omits the fluid-ounce column entirely', () {
      final metricHeader = buildCsv(
        sample(UnitSystem.metric),
      ).split('\n').first;
      final usHeader = buildCsv(sample(UnitSystem.us)).split('\n').first;
      expect(metricHeader, isNot(contains('fl oz')));
      expect(usHeader, contains('Amount (fl oz)'));
      // One column narrower, not merely blanked out.
      expect(metricHeader.split(',').length, usHeader.split(',').length - 1);
    });

    test('the ml amount survives in both systems', () {
      for (final units in UnitSystem.values) {
        final feed = buildCsv(
          sample(units),
        ).split('\n').firstWhere((l) => l.startsWith('Feeding'));
        expect(feed, contains('120'), reason: units.name);
      }
    });
  });

  group('poop size (#20)', () {
    DiaperEvent change(DiaperType type, {PoopSize? size}) => DiaperEvent(
      id: '${type.name}${size?.name ?? ''}',
      type: type,
      time: DateTime(2026, 7, 30, 9),
      poopSize: size,
    );

    test('the sheet has a Poop size column', () {
      final csv = buildCsv(_data(diapers: [change(DiaperType.dirty)]));
      expect(csv.split('\n').first, contains('Poop size'));
    });

    test('a recorded size lands under it, and nothing else does', () {
      // The export has to carry what the app stores, or two exports of one
      // window disagree — which is exactly what the PDF did with pumping
      // until it was fixed.
      final rows = buildCsv(
        _data(
          diapers: [
            change(DiaperType.dirty, size: PoopSize.large),
            change(DiaperType.wet),
          ],
        ),
      ).trim().split('\n');
      final column = rows.first.split(',').indexOf('Poop size');
      expect(column, greaterThan(-1));

      final values = rows.skip(1).map((r) => r.split(',')[column]).toList();
      expect(values, containsAll(<String>['Large', '']));
    });

    test('every row stays the same width once Poop size is padded in', () {
      // The new column has to reach the feeding, pumping and growth rows too,
      // or the sheet shears sideways from the first non-diaper entry.
      final rows = buildCsv(
        _data(
          feedings: [
            FeedingEvent(
              id: 'f',
              type: FeedingType.bottle,
              startTime: DateTime(2026, 7, 30, 8),
              amountMl: 120,
            ),
          ],
          diapers: [change(DiaperType.both, size: PoopSize.small)],
          growth: [
            GrowthMeasurement(
              id: 'g',
              date: DateTime(2026, 7, 30),
              weightKg: 7.2,
            ),
          ],
          pumps: [
            PumpingEvent(id: 'p', time: DateTime(2026, 7, 30, 7), amountMl: 90),
          ],
        ),
      ).trim().split('\n');
      final width = rows.first.split(',').length;
      for (final row in rows.skip(1)) {
        expect(row.split(','), hasLength(width), reason: row);
      }
    });
  });

  group('snacks', () {
    FeedingEvent feed({required bool isSnack}) => FeedingEvent(
      id: isSnack ? 's1' : 'f1',
      type: FeedingType.bottle,
      startTime: DateTime(2026, 7, 30, 9),
      amountMl: isSnack ? 10 : 120,
      isSnack: isSnack,
    );

    test('the sheet has a Snack column', () {
      final csv = buildCsv(_data(feedings: [feed(isSnack: false)]));
      expect(csv.split('\n').first, contains('Snack'));
    });

    test('a top-up is marked, a full feed is not', () {
      // Blank rather than "no": filtering on "yes" is one click, and the
      // column stays quiet on every row it does not apply to.
      final rows = buildCsv(
        _data(feedings: [feed(isSnack: true), feed(isSnack: false)]),
      ).trim().split('\n');
      final header = rows.first.split(',');
      final column = header.indexOf('Snack');
      expect(column, greaterThan(-1));

      final values = rows.skip(1).map((r) => r.split(',')[column]).toList();
      expect(values, containsAll(<String>['yes', '']));
    });

    test('every row has the same number of columns', () {
      // The Snack column has to be padded into the diaper and growth rows too,
      // or the sheet shears sideways from the first non-feed entry.
      final csv = buildCsv(
        _data(
          feedings: [feed(isSnack: true)],
          diapers: [
            DiaperEvent(
              id: 'd1',
              type: DiaperType.wet,
              time: DateTime(2026, 7, 30, 10),
            ),
          ],
          growth: [
            GrowthMeasurement(
              id: 'g1',
              date: DateTime(2026, 7, 30),
              weightKg: 7.5,
            ),
          ],
        ),
      );
      final rows = csv.trim().split('\n').map((r) => r.split(',').length);
      expect(rows.toSet(), hasLength(1), reason: 'ragged rows: $rows');
    });
  });

  group('pumping', () {
    final session = PumpingEvent(
      id: 'p1',
      time: DateTime(2026, 7, 30, 11, 30),
      durationMinutes: 20,
      amountMl: 90,
      side: BreastSide.both,
      notes: 'after the morning feed',
    );

    test('a pump session gets a row', () {
      final csv = buildCsv(_data(pumps: [session]));
      expect(csv, contains('Pumping'));
      expect(csv, contains('11:30'));
      expect(csv, contains('90'));
      expect(csv, contains('both'));
      expect(csv, contains('after the morning feed'));
    });

    test('is typed apart from a breast feed', () {
      // Milk pumped is not milk the baby drank; a reader totting up intake
      // must be able to tell them apart.
      final csv = buildCsv(
        _data(
          feedings: [
            FeedingEvent(
              id: 'f1',
              type: FeedingType.breast,
              startTime: DateTime(2026, 7, 30, 9),
              durationMinutes: 18,
            ),
          ],
          pumps: [session],
        ),
      );
      final types = csv
          .trim()
          .split('\n')
          .skip(1)
          .map((r) => r.split(',').first)
          .toList();
      expect(types, containsAll(<String>['Feeding', 'Pumping']));
    });

    test('sorts into the day alongside everything else', () {
      final csv = buildCsv(
        _data(
          feedings: [
            FeedingEvent(
              id: 'f1',
              type: FeedingType.bottle,
              startTime: DateTime(2026, 7, 30, 14),
            ),
          ],
          pumps: [session],
        ),
      );
      final types = csv
          .trim()
          .split('\n')
          .skip(1)
          .map((r) => r.split(',').first)
          .toList();
      // 11:30 pump precedes the 14:00 bottle.
      expect(types, ['Pumping', 'Feeding']);
    });

    test('keeps every row the same width', () {
      final csv = buildCsv(
        _data(
          feedings: [
            FeedingEvent(
              id: 'f1',
              type: FeedingType.bottle,
              startTime: DateTime(2026, 7, 30, 14),
              amountMl: 120,
            ),
          ],
          diapers: [
            DiaperEvent(
              id: 'd1',
              type: DiaperType.wet,
              time: DateTime(2026, 7, 30, 10),
            ),
          ],
          growth: [
            GrowthMeasurement(
              id: 'g1',
              date: DateTime(2026, 7, 30),
              weightKg: 7.5,
            ),
          ],
          pumps: [session],
        ),
      );
      final widths = csv.trim().split('\n').map((r) => r.split(',').length);
      expect(widths.toSet(), hasLength(1), reason: 'ragged rows: $widths');
    });

    test('metric drops the fl oz cell from the pump row too', () {
      final csv = buildCsv(_data(pumps: [session], units: UnitSystem.metric));
      final widths = csv.trim().split('\n').map((r) => r.split(',').length);
      expect(widths.toSet(), hasLength(1));
      expect(csv, isNot(contains('fl oz')));
    });
  });

  group('medicine (#37)', () {
    test('gets a row of its own, with its dose in the Dose column', () {
      final csv = buildCsv(
        _data(
          meds: [
            MedicationEvent(
              id: 'm',
              time: DateTime(2026, 7, 10, 9, 30),
              name: 'Tylenol',
              dose: 2.5,
              unit: DoseUnit.ml,
            ),
          ],
        ),
      );
      final lines = csv.trim().split('\n');
      // Dose follows Notes; Until, for sleep, came after both.
      expect(lines.first, endsWith(',Notes,Dose,Until'));
      final row = lines.firstWhere((l) => l.startsWith('Medicine'));
      expect(row, contains('Tylenol'));
      expect(row, endsWith(',2.5 ml,'));
    });

    test('and every row still has a cell for every column', () {
      for (final units in UnitSystem.values) {
        final csv = buildCsv(
          _data(
            units: units,
            feedings: [
              FeedingEvent(
                id: 'f',
                type: FeedingType.bottle,
                startTime: DateTime(2026, 7, 10, 8),
                amountMl: 90,
              ),
            ],
            diapers: [
              DiaperEvent(
                id: 'd',
                type: DiaperType.wet,
                time: DateTime(2026, 7, 10, 8, 30),
              ),
            ],
            pumps: [PumpingEvent(id: 'p', time: DateTime(2026, 7, 10, 9))],
            growth: [GrowthMeasurement(id: 'g', date: DateTime(2026, 7, 10))],
            meds: [
              MedicationEvent(
                id: 'm',
                time: DateTime(2026, 7, 10, 10),
                name: 'Tylenol',
              ),
            ],
          ),
        );
        final lines = csv.trim().split('\n');
        final columns = lines.first.split(',').length;
        for (final l in lines) {
          expect(l.split(',').length, columns, reason: '$units: $l');
        }
      }
    });
  });
}
