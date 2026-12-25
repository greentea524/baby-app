import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:baby_app/features/common/banded_track.dart';
import 'package:baby_app/features/home/home_status_card.dart';
import 'package:baby_app/features/reminders/feed_prediction.dart';

/// The warning ink of the Home row that [label] sits in — amber, red or
/// purple, as [warningInks] spells them — or null for a row left plain.
///
/// Read from the row's tint ([AlertRowMark]). The rows used to carry a
/// coloured dot by the label as well, and the tests read that; the tint was
/// always the same state, and is all there is now.
Color? rowAlertInk(WidgetTester tester, Finder label) {
  final mark = find.ancestor(of: label, matching: find.byType(AlertRowMark));
  if (mark.evaluate().isEmpty) return null;
  final state = tester.widget<AlertRowMark>(mark.first).state;
  final inks = warningInks(tester.element(label.first));
  return switch (state) {
    DueState.soon => inks.soon,
    DueState.overdue => inks.overdue,
    DueState.late => inks.late,
    _ => null,
  };
}
