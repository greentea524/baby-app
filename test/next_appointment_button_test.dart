import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:baby_app/data/models/appointment.dart';
import 'package:baby_app/features/appointments/next_appointment_button.dart';

/// The next visit is an icon among the app bar's actions: the kind's icon,
/// the date and time in its tooltip, a dot when the visit is today or
/// tomorrow, and the Visits tab when tapped.
void main() {
  final now = DateTime(2026, 7, 30, 9);

  Appointment at(DateTime when, {String? title, AppointmentKind? kind}) =>
      Appointment(
        id: 'a1',
        at: when,
        kind: kind ?? AppointmentKind.checkup,
        title: title,
      );

  Future<void> pumpButton(
    WidgetTester tester,
    Appointment appt, {
    VoidCallback? onTap,
  }) => tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        appBar: AppBar(
          title: const Text('Home'),
          actions: [
            NextAppointmentIcon(appt: appt, now: now, onTap: onTap ?? () {}),
          ],
        ),
      ),
    ),
  );

  String tooltip(WidgetTester tester) => tester
      .widget<IconButton>(find.byKey(const ValueKey('next-appointment')))
      .tooltip!;

  bool dotShown(WidgetTester tester) => tester
      .widget<Badge>(find.byKey(const ValueKey('next-appointment-soon')))
      .isLabelVisible;

  group('dayLabel', () {
    test('collapses today and tomorrow, dates the rest', () {
      expect(
        NextAppointmentIcon.dayLabel(DateTime(2026, 7, 30, 14), now: now),
        'Today',
      );
      expect(
        NextAppointmentIcon.dayLabel(DateTime(2026, 7, 31, 14), now: now),
        'Tomorrow',
      );
      expect(
        NextAppointmentIcon.dayLabel(DateTime(2026, 8, 6, 14), now: now),
        'Aug 6',
      );
    });
  });

  testWidgets('is an icon, with no date or name on the bar', (tester) async {
    await pumpButton(
      tester,
      at(DateTime(2026, 8, 6, 14), title: '4-month jabs'),
    );
    expect(find.byType(IconButton), findsOneWidget);
    expect(find.textContaining('Aug 6'), findsNothing);
    expect(find.textContaining('jabs'), findsNothing);
  });

  testWidgets('says when and what in its tooltip', (tester) async {
    await pumpButton(
      tester,
      at(DateTime(2026, 8, 6, 14), title: '4-month jabs'),
    );
    expect(tooltip(tester), 'Next visit: Aug 6, 2:00 PM · 4-month jabs');
  });

  testWidgets('falls back to the kind when untitled', (tester) async {
    await pumpButton(
      tester,
      at(DateTime(2026, 8, 6, 14), kind: AppointmentKind.dental),
    );
    expect(tooltip(tester), endsWith('· Dental'));
  });

  testWidgets('carries the kind icon', (tester) async {
    await pumpButton(
      tester,
      at(DateTime(2026, 8, 6, 14), kind: AppointmentKind.vaccination),
    );
    expect(find.byIcon(Icons.vaccines_outlined), findsOneWidget);
  });

  group('the dot', () {
    testWidgets('shows for a visit today', (tester) async {
      await pumpButton(tester, at(DateTime(2026, 7, 30, 16)));
      expect(dotShown(tester), isTrue);
      expect(tooltip(tester), startsWith('Next visit: Today'));
    });

    testWidgets('shows for a visit tomorrow', (tester) async {
      await pumpButton(tester, at(DateTime(2026, 7, 31, 8)));
      expect(dotShown(tester), isTrue);
    });

    testWidgets('stays off for one further out', (tester) async {
      await pumpButton(tester, at(DateTime(2026, 8, 1, 8)));
      expect(dotShown(tester), isFalse);
    });
  });

  testWidgets('tapping opens the appointments screen', (tester) async {
    var tapped = false;
    await pumpButton(
      tester,
      at(DateTime(2026, 8, 6, 14)),
      onTap: () => tapped = true,
    );
    await tester.tap(find.byKey(const ValueKey('next-appointment')));
    expect(tapped, isTrue);
  });
}
