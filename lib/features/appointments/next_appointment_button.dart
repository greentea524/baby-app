import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/router/app_router.dart';
import '../../data/models/appointment.dart';
import '../../data/repositories/repository_providers.dart';
import '../timeline/timeline_format.dart';
import 'appointment_format.dart';

/// The next appointment, as an icon among Home's app-bar actions.
///
/// It used to be a two-line pill — "Jan 25, 9:15 AM / 6 month" — in a row of
/// its own under the bar. That row cost every visit to Home a strip of the
/// screen for something weeks away, and the pill never lined up with the
/// name above it or the card below. As an icon it costs nothing beyond a
/// corner, and the date is a hold away (the tooltip) or a tap (Visits).
///
/// A dot on it when the visit is today or tomorrow: the one time the date
/// is worth catching the eye without being asked for.
///
/// Renders nothing when there is no upcoming visit, so the corner stays empty
/// for anyone not using appointments rather than showing a dead button.
class NextAppointmentButton extends ConsumerWidget {
  const NextAppointmentButton({super.key, this.now});

  /// Injectable clock, for deterministic day labels in tests.
  final DateTime? now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(appointmentsProvider).value ?? const [];
    final clock = now ?? DateTime.now();
    final upcoming = splitAppointments(all, clock).upcoming;
    if (upcoming.isEmpty) return const SizedBox.shrink();

    return NextAppointmentIcon(
      appt: upcoming.first,
      now: clock,
      onTap: () => context.go(AppRoutes.appointments),
    );
  }
}

/// The button itself, without the data lookup — so it can be tested without a
/// signed-in Firebase session.
class NextAppointmentIcon extends StatelessWidget {
  const NextAppointmentIcon({
    super.key,
    required this.appt,
    required this.now,
    required this.onTap,
  });

  final Appointment appt;
  final DateTime now;
  final VoidCallback onTap;

  /// "Today" / "Tomorrow" / "Aug 6".
  ///
  /// Shorter than [TimelineFormat.dayLabel]: a weekday ("Mon, Aug 6") tells
  /// you less than the appointment's name does.
  static String dayLabel(DateTime at, {required DateTime now}) {
    final days = AppointmentFormat.daysUntil(at, now: now);
    return switch (days) {
      0 => 'Today',
      1 => 'Tomorrow',
      _ => TimelineFormat.shortDate(at),
    };
  }

  /// "Next visit: Tomorrow, 2:00 PM · Jabs": what the pill used to show,
  /// now the tooltip and what a screen reader says.
  static String describe(
    BuildContext context,
    Appointment appt, {
    required DateTime now,
  }) =>
      'Next visit: ${dayLabel(appt.at, now: now)}, '
      '${TimeOfDay.fromDateTime(appt.at).format(context)} · '
      '${AppointmentFormat.title(appt)}';

  @override
  Widget build(BuildContext context) {
    final soon = AppointmentFormat.daysUntil(appt.at, now: now) <= 1;
    return IconButton(
      key: const ValueKey('next-appointment'),
      tooltip: describe(context, appt, now: now),
      onPressed: onTap,
      icon: Badge(
        key: const ValueKey('next-appointment-soon'),
        isLabelVisible: soon,
        smallSize: 9,
        backgroundColor: Theme.of(context).colorScheme.tertiary,
        child: Icon(AppointmentFormat.kindIcon(appt.kind)),
      ),
    );
  }
}
