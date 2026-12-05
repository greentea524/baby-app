import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../core/format/unit_system.dart';
import '../../core/format/volume_format.dart';
import '../growth/growth_metric.dart';
import '../growth/growth_units.dart';
import '../timeline/timeline_format.dart';
import '../medication/medication_format.dart';
import '../sleep/sleep_format.dart';
import 'export_data.dart';
import 'report_summary.dart';

/// Builds a printable summary report to share with a pediatrician
/// (KAN-165): header, overall figures, a per-day table, and growth history.
Future<Uint8List> buildPdfReport(ExportData data) async {
  final summary = ReportSummary.from(data);
  final units = data.units;
  final doc = pw.Document();

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(32),
      build: (context) => [
        _header(data),
        pw.SizedBox(height: 16),
        _overview(summary, units),
        pw.SizedBox(height: 20),
        if (summary.daily.isNotEmpty) ...[
          _sectionTitle('Daily breakdown'),
          pw.SizedBox(height: 6),
          _dailyTable(summary, units),
          pw.SizedBox(height: 20),
        ],
        if (data.growth.isNotEmpty) ...[
          _sectionTitle('Growth measurements'),
          pw.SizedBox(height: 6),
          _growthTable(data, units),
          pw.SizedBox(height: 20),
        ],
        if (data.meds.isNotEmpty) ...[
          _sectionTitle('Medicine'),
          pw.SizedBox(height: 6),
          _medicineTable(data),
        ],
        if (data.isEmpty)
          pw.Text(ascii('No entries were logged in this period.')),
      ],
    ),
  );

  return doc.save();
}

pw.Widget _header(ExportData data) {
  final sex = data.baby.sex?.name;
  return pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      pw.Text(
        ascii('${data.baby.name} - activity summary'),
        style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold),
      ),
      pw.SizedBox(height: 4),
      pw.Text(
        ascii(
          'Born ${_date(data.baby.birthDate)}'
          '${sex == null ? '' : ' ($sex)'}',
        ),
      ),
      pw.Text('Period ${_date(data.start)} to ${_date(data.endInclusive)}'),
      pw.Text(
        'Generated ${_date(DateTime.now())}',
        style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
      ),
    ],
  );
}

pw.Widget _overview(ReportSummary s, UnitSystem units) {
  final cells = <List<String>>[
    ['Total feeds', '${s.totalFeeds}'],
    ['Feeds per day (avg)', s.feedsPerDay.toStringAsFixed(1)],
    [
      'Avg interval between feeds',
      TimelineFormat.interval(s.avgFeedIntervalMinutes),
    ],
    [
      'Bottle total',
      units.isMetric
          ? '${_num(s.totalBottleMl)} ml'
          : '${_num(s.totalBottleMl)} ml (${formatFlOz(s.totalBottleMl)} fl oz)',
    ],
    ['Breastfeeding total', '${s.totalBreastMinutes} min'],
    // Its own rows, never folded into the bottle total: pumping is output
    // from the parent, and the same milk usually comes back as a bottle
    // already counted above. Only shown when there was any, so reports for
    // families who do not pump stay as short as they were.
    if (s.totalPumps > 0) ...[
      ['Pump sessions', '${s.totalPumps}'],
      [
        'Pumped total',
        units.isMetric
            ? '${_num(s.totalPumpedMl)} ml'
            : '${_num(s.totalPumpedMl)} ml '
                  '(${formatFlOz(s.totalPumpedMl)} fl oz)',
      ],
    ],
    // Listed apart from the feed count, and only when there were any: a
    // pediatrician reading "feeds per day" should not have top-ups folded in,
    // but the volume above does include them.
    if (s.totalSnacks > 0)
      ['Snacks / top-ups', '${s.totalSnacks} (not counted as feeds)'],
    ['Total diaper changes', '${s.totalDiapers}'],
    // Only for a household that logs sleep, like pumping above.
    if (!s.sleep.isEmpty) ...[
      ['Sleep per day (avg)', SleepFormat.length(s.sleep.perDay)],
      ['Naps per day (avg)', s.sleep.napsPerDay.toStringAsFixed(1)],
    ],
    if (s.sleep.longest case final l?) ['Longest sleep', SleepFormat.length(l)],
    ['Days with activity', '${s.daily.length}'],
  ];
  return pw.Table(
    border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.5),
    columnWidths: const {0: pw.FlexColumnWidth(3), 1: pw.FlexColumnWidth(2)},
    children: [
      for (final row in cells)
        pw.TableRow(children: [_cell(row[0]), _cell(row[1], bold: true)]),
    ],
  );
}

pw.Widget _dailyTable(ReportSummary s, UnitSystem units) {
  // The column is dropped entirely for families who do not pump, rather than
  // printed as a row of zeros across every day.
  final pumped = s.totalPumps > 0;
  final slept = s.hasSleep;
  return pw.Table(
    border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.5),
    children: [
      pw.TableRow(
        decoration: const pw.BoxDecoration(color: PdfColors.grey200),
        children: [
          _cell('Date', bold: true),
          _cell('Feeds', bold: true),
          _cell('Bottle (ml)', bold: true),
          if (!units.isMetric) _cell('Bottle (fl oz)', bold: true),
          _cell('Breast (min)', bold: true),
          if (pumped) _cell('Pumped (ml)', bold: true),
          _cell('Diapers', bold: true),
          if (slept) _cell('Sleep', bold: true),
        ],
      ),
      for (final row in s.daily)
        pw.TableRow(
          children: [
            _cell(_date(row.day)),
            _cell('${row.stats.feedCount}'),
            _cell(_num(row.stats.bottleMl)),
            if (!units.isMetric)
              _cell(
                row.stats.bottleMl == 0 ? '' : formatFlOz(row.stats.bottleMl),
              ),
            _cell('${row.stats.breastMinutes}'),
            if (pumped) _cell(_num(row.stats.pumpedMl)),
            _cell('${row.stats.diaperCount}'),
            if (slept)
              _cell(
                row.stats.sleep.total == Duration.zero
                    ? ''
                    : SleepFormat.length(row.stats.sleep.total),
              ),
          ],
        ),
    ],
  );
}

pw.Widget _growthTable(ExportData data, UnitSystem units) {
  return pw.Table(
    border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.5),
    children: [
      pw.TableRow(
        decoration: const pw.BoxDecoration(color: PdfColors.grey200),
        children: [
          _cell('Date', bold: true),
          _cell('Age (mo)', bold: true),
          _cell(units.isMetric ? 'Weight (kg)' : 'Weight (lb oz)', bold: true),
          _cell(units.isMetric ? 'Height (cm)' : 'Height (in)', bold: true),
          _cell(units.isMetric ? 'Head (cm)' : 'Head (in)', bold: true),
        ],
      ),
      for (final m in data.growth)
        pw.TableRow(
          children: [
            _cell(_date(m.date)),
            _cell(ageInMonths(data.baby.birthDate, m.date).toStringAsFixed(1)),
            _cell(m.weightKg == null ? '' : formatWeight(m.weightKg!, units)),
            _cell(m.heightCm == null ? '' : formatLength(m.heightCm!, units)),
            _cell(m.headCm == null ? '' : formatLength(m.headCm!, units)),
          ],
        ),
    ],
  );
}

/// Every dose in the window, in order: what a pediatrician asks for when
/// medicine has been given.
pw.Widget _medicineTable(ExportData data) {
  final doses = [...data.meds]..sort((a, b) => a.time.compareTo(b.time));
  return pw.Table(
    border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.5),
    children: [
      pw.TableRow(
        decoration: const pw.BoxDecoration(color: PdfColors.grey200),
        children: [
          _cell('Date', bold: true),
          _cell('Time', bold: true),
          _cell('Medicine', bold: true),
          _cell('Dose', bold: true),
          _cell('Notes', bold: true),
        ],
      ),
      for (final m in doses)
        pw.TableRow(
          children: [
            _cell(_date(m.time)),
            _cell(_clock(m.time)),
            _cell(m.name),
            _cell(MedicationFormat.dose(m) ?? ''),
            _cell(m.notes ?? ''),
          ],
        ),
    ],
  );
}

String _clock(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

pw.Widget _sectionTitle(String text) => pw.Text(
  ascii(text),
  style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold),
);

pw.Widget _cell(String text, {bool bold = false}) => pw.Padding(
  padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 4),
  child: pw.Text(
    ascii(text),
    style: pw.TextStyle(
      fontSize: 10,
      fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
    ),
  ),
);

/// The PDF package's built-in Helvetica only covers WinAnsi, so typographic
/// dashes and similar would silently drop out of the report. Fold them to
/// ASCII equivalents before drawing.
String ascii(String text) => text
    .replaceAll('—', '-') // em dash
    .replaceAll('–', '-') // en dash
    .replaceAll('•', '-') // bullet
    .replaceAll('‘', "'")
    .replaceAll('’', "'")
    .replaceAll('“', '"')
    .replaceAll('”', '"');

String _date(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

String _num(double? v) {
  if (v == null || v == 0) return v == 0 ? '0' : '';
  return v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);
}

extension on ExportData {
  /// The last day actually covered (end is exclusive).
  DateTime get endInclusive => end.subtract(const Duration(days: 1));
}
