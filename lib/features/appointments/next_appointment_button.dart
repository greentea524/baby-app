import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/router/app_router.dart';
import '../../data/models/appointment.dart';
import '../../data/repositories/repository_providers.dart';
import '../timeline/timeline_format.dart';
import 'appointment_format.dart';

/// The way into Visits, as a calendar among Home's app-bar actions, and the
/// next visit when there is one.
///
/// Visits was a tab of its own, which this icon switched to: a tab with no
/// way back to Home but the tab bar. Now Visits is a page opened over Home,
/// with a back button, and this icon is how it is reached — so it is always
/// here, not only while a visit is coming up.
///
/// The next visit's date is a hold away (the tooltip). A dot on the icon when
/// it is today or tomorrow: the one time the date is worth catching the eye
/// without being asked for.
class NextAppointmentButton extends ConsumerWidget {
  const NextAppointmentButton({super.key, this.now, this.style});

  /// Injectable clock, for deterministic day labels in tests.
  final DateTime? now;

  /// The bar's button style, so this sits as its neighbours do.
  final ButtonStyle? style;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(appointmentsProvider).value ?? const [];
    final clock = now ?? DateTime.now();
    final upcoming = splitAppointments(all, clock).upcoming;

    return NextAppointmentIcon(
      appt: upcoming.firstOrNull,
      now: clock,
      style: style,
      onTap: () => context.push(AppRoutes.appointments),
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
    this.style,
  });

  /// The next visit, or null when none is booked.
  final Appointment? appt;
  final DateTime now;
  final VoidCallback onTap;
  final ButtonStyle? style;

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

  /// "Next visit: Tomorrow, 2:00 PM · Jabs": the tooltip, and what a screen
  /// reader says. Just "Visits" with none booked.
  static String describe(
    BuildContext context,
    Appointment? appt, {
    required DateTime now,
  }) => appt == null
      ? 'Visits'
      : 'Next visit: ${dayLabel(appt.at, now: now)}, '
            '${TimeOfDay.fromDateTime(appt.at).format(context)} · '
            '${AppointmentFormat.title(appt)}';

  @override
  Widget build(BuildContext context) {
    final next = appt;
    final soon =
        next != null && AppointmentFormat.daysUntil(next.at, now: now) <= 1;
    return IconButton(
      key: const ValueKey('next-appointment'),
      tooltip: describe(context, next, now: now),
      style: style,
      onPressed: onTap,
      icon: Badge(
        key: const ValueKey('next-appointment-soon'),
        isLabelVisible: soon,
        smallSize: 9,
        backgroundColor: Theme.of(context).colorScheme.tertiary,
        // The same calendar whether a visit is booked or not, so the way
        // into Visits looks the same every time.
        child: const Icon(Icons.event_outlined),
      ),
    );
  }
}
