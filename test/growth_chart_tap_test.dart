import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:baby_app/core/format/unit_system.dart';
import 'package:baby_app/features/growth/growth_chart.dart';
import 'package:baby_app/features/growth/growth_metric.dart';

/// Tapping the growth chart reads a measurement out (#46), as the trend
/// charts do: date, value, age and percentile.
void main() {
  final birth = DateTime(2026, 2, 1);
  final points = <GrowthPoint>[
    (ageMonths: 0, value: 3.4),
    (ageMonths: ageInMonths(birth, DateTime(2026, 5, 1)), value: 6.1),
    (ageMonths: ageInMonths(birth, DateTime(2026, 8, 1)), value: 7.9),
  ];

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GrowthChart(
            points: points,
            metric: GrowthMetric.weight,
            units: UnitSystem.metric,
            birthDate: birth,
            percentileOf: (p) => p.value > 7 ? 50 : 25,
          ),
        ),
      ),
    );
  }

  String readout(WidgetTester tester) =>
      tester.widget<Text>(find.byKey(const ValueKey('growth-readout'))).data!;

  testWidgets('says it can be tapped until it is', (tester) async {
    await pump(tester);
    expect(readout(tester), 'Tap the chart to read a measurement');
  });

  testWidgets('a tap reads out the nearest measurement', (tester) async {
    await pump(tester);
    final chart = tester.getRect(find.byType(CustomPaint).last);
    // Near the right edge: the last measurement.
    await tester.tapAt(Offset(chart.right - 20, chart.center.dy));
    await tester.pump();
    expect(readout(tester), startsWith('Aug 1 · 7.9 kg · 5.9 mo'));
    expect(readout(tester), endsWith('50th percentile'));

    // Near the left: the first, in days because it is under a month.
    await tester.tapAt(Offset(chart.left + 40, chart.center.dy));
    await tester.pump();
    expect(readout(tester), startsWith('Feb 1 · 3.4 kg · 0 days'));
  });

  testWidgets('the same point again puts the readout away', (tester) async {
    await pump(tester);
    final chart = tester.getRect(find.byType(CustomPaint).last);
    final at = Offset(chart.right - 20, chart.center.dy);
    await tester.tapAt(at);
    await tester.pump();
    await tester.tapAt(at);
    await tester.pump();
    expect(readout(tester), 'Tap the chart to read a measurement');
  });
}
