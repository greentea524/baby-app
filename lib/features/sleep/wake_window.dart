import '../../data/models/care_stay.dart';
import '../reminders/feed_prediction.dart';

/// How long a baby of a given age usually manages awake between sleeps, and
/// where "now" falls against it.
///
/// A guide, not a rule, and worded as one everywhere it shows: babies vary,
/// and a range that suits most four-month-olds will be wrong for some. The
/// ranges are the ones commonly published for the first two years; past two
/// most children are down to one nap and a window stops being much help, so
/// none is offered.
class WakeWindow {
  const WakeWindow(this.shortest, this.longest);

  final Duration shortest;
  final Duration longest;

  /// Age in days up to (not including) which each range applies.
  static const _table = <(int, WakeWindow)>[
    (28, WakeWindow(Duration(minutes: 35), Duration(minutes: 60))),
    (84, WakeWindow(Duration(minutes: 60), Duration(minutes: 90))),
    (152, WakeWindow(Duration(minutes: 75), Duration(minutes: 120))),
    (213, WakeWindow(Duration(hours: 2), Duration(hours: 3))),
    (305, WakeWindow(Duration(minutes: 150), Duration(minutes: 210))),
    (426, WakeWindow(Duration(hours: 3), Duration(hours: 4))),
    (730, WakeWindow(Duration(hours: 4), Duration(hours: 6))),
  ];

  /// The usual window for a baby born on [birthDate], as of [now]. Null from
  /// two years old, and for a birth date in the future.
  static WakeWindow? forAge(DateTime birthDate, DateTime now) {
    final born = DateTime(birthDate.year, birthDate.month, birthDate.day);
    final today = DateTime(now.year, now.month, now.day);
    // Calendar days, not 24-hour spans: a clock change would otherwise
    // shave a day off the age for a night.
    final days = DateTime.utc(
      today.year,
      today.month,
      today.day,
    ).difference(DateTime.utc(born.year, born.month, born.day)).inDays;
    if (days < 0) return null;
    for (final (upTo, window) in _table) {
      if (days < upTo) return window;
    }
    return null;
  }

  @override
  bool operator ==(Object other) =>
      other is WakeWindow &&
      other.shortest == shortest &&
      other.longest == longest;

  @override
  int get hashCode => Object.hash(shortest, longest);
}

/// Where a waking stands against its window.
enum WakePhase {
  /// Not yet into the window.
  early,

  /// Inside it: a good time for the next sleep.
  open,

  /// Past the end of it.
  past,
}

/// One waking measured against a [WakeWindow]: when the window opens and
/// closes, and which side of it [now] is on.
class WakeState {
  const WakeState({
    required this.awakeSince,
    required this.opens,
    required this.closes,
    required this.phase,
  });

  final DateTime awakeSince;
  final DateTime opens;
  final DateTime closes;
  final WakePhase phase;

  /// How long past the end of the window the reading is still offered.
  ///
  /// Beyond that the likelier story is a nap nobody logged, and "the window
  /// closed four hours ago" would be telling the household off for it.
  static const staleAfter = Duration(hours: 2);

  /// [awakeSince] measured against [window] as of [now]; null when there is
  /// no window, or the waking has gone on long enough to be suspect.
  static WakeState? of({
    required DateTime awakeSince,
    required WakeWindow? window,
    required DateTime now,
  }) {
    if (window == null) return null;
    final opens = awakeSince.add(window.shortest);
    final closes = awakeSince.add(window.longest);
    if (now.isBefore(awakeSince)) return null;
    if (now.difference(closes) > staleAfter) return null;
    final phase = now.isBefore(opens)
        ? WakePhase.early
        : now.isBefore(closes)
        ? WakePhase.open
        : WakePhase.past;
    return WakeState(
      awakeSince: awakeSince,
      opens: opens,
      closes: closes,
      phase: phase,
    );
  }
}

/// The sleep card's colour for a baby awake as [wake] says: amber once the
/// window opens, red once it ends, purple an hour after that.
///
/// The feed clock's own rule, as the diaper card's is, with the end of the
/// window as the due time. Null, so no colour, where there is no window to
/// go by, and while the baby is away on [stay]: nobody at home can put them
/// down.
DueState? sleepDueState(
  WakeState? wake, {
  required DateTime now,
  CareStay? stay,
}) {
  if (wake == null || stay != null) return null;
  return feedDueState(
    wake.closes,
    now: now,
    within: wake.closes.difference(wake.opens),
  );
}
