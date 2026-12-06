import '../../data/models/sleep_event.dart';
import '../reminders/feed_prediction.dart';
import 'sleep_format.dart';

/// Whether a feed due by [state] is being held for the baby's sleep: the
/// household asked for it ([hold]), a sleep is running ([asleep]), and the
/// feed is past due.
///
/// Never for a timer that looks forgotten. Fourteen hours "asleep" is far
/// likelier a "Woke up" nobody tapped, and holding a feed on the strength of
/// it would quieten the one reminder that matters.
bool feedHeldForSleep(
  DueState state,
  SleepEvent? asleep, {
  required bool hold,
  required DateTime now,
}) =>
    hold &&
    asleep != null &&
    !SleepFormat.looksForgotten(asleep, now) &&
    state.isPast;

/// The feed clock's state while it is held for a sleep: amber, not red or
/// purple. Still coloured, so it is plain that a feed is waiting; no longer
/// asking anyone to act on it now.
DueState feedStateWhileAsleep(
  DueState state,
  SleepEvent? asleep, {
  required bool hold,
  required DateTime now,
}) => feedHeldForSleep(state, asleep, hold: hold, now: now)
    ? DueState.soon
    : state;
