import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/format/unit_system.dart';
import '../../core/router/app_router.dart';
import '../../core/format/volume_format.dart';
import '../../data/models/baby.dart';
import '../../data/models/fridge_bottle.dart';
import '../../data/models/feeding_event.dart';
import '../../data/repositories/repository_providers.dart';
import '../common/banded_track.dart';
import '../common/detail_pill.dart';
import '../common/session_timer.dart';
import '../diaper/diaper_due.dart';
import '../diaper/diaper_format.dart';
import '../feeding/feeding_format.dart';
import '../feeding/nursing_timer.dart';
import '../fridge/fridge_button.dart';
import '../fridge/fridge_order.dart';
import '../pumping/pump_schedule.dart';
import '../pumping/pump_timer.dart';
import '../pumping/pumping_format.dart';
import '../reminders/feed_prediction.dart';
import '../reminders/reminder_providers.dart';
import '../diaper/diaper_quick_log.dart';
import '../feeding/feeding_quick_log.dart';
import '../pumping/pumping_quick_log.dart';
import '../sleep/feed_hold.dart';
import '../sleep/sleep_format.dart';
import '../sleep/sleep_quick_log.dart';
import '../sleep/wake_window.dart';
import '../sleep/wake_window_info.dart';
import '../fridge/bottle_gauge.dart';
import '../insights/day_view_data.dart';
import '../insights/chart_palette.dart';
import '../timeline/day_stats.dart';
import '../timeline/timeline_format.dart';
import '../fridge/bottle_sheet.dart';
import '../fridge/finish_bottle.dart';
import '../away/auto_feed.dart';
import 'home_prefs.dart';

/// Wraps a Home row coloured for its [state] — amber, red or purple — so
/// tests and screen code can find it. Draws nothing of its own.
class AlertRowMark extends StatelessWidget {
  const AlertRowMark({
    super.key,
    required this.state,
    required this.child,
    this.ground,
  });

  /// Null for a row left plain.
  final DueState? state;
  final Widget child;

  /// The colour painted behind the row, for anything drawn on it that has
  /// to cut out against it: the log icons' "+" badge.
  final Color? ground;

  /// What a row's contents sit on at [context]: its tint, or the card.
  static Color groundOf(BuildContext context) =>
      context.findAncestorWidgetOfExactType<AlertRowMark>()?.ground ??
      Theme.of(context).cardTheme.color ??
      Theme.of(context).colorScheme.surfaceContainerLow;

  @override
  Widget build(BuildContext context) => child;
}

/// The Home status card (KAN-179): where feeding, diapers and pumping stand.
///
/// The next appointment used to sit here too, but it is the one thing on Home
/// you cannot act on today — it now lives in the app bar corner
/// (`NextAppointmentButton`), leaving these rows to what you can.
///
/// Feeding keeps its history and its prediction on a single row. They are the
/// same question asked twice — when did they last eat, and when is the next
/// one due — and splitting them across two cards meant scanning two places to
/// answer it.
class HomeStatusCard extends ConsumerWidget {
  const HomeStatusCard({super.key, required this.now});

  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The same rows either way — only the grouping differs, so there is one
    // set of rows to maintain rather than two layouts.
    // In the household's order: see [homeRowOrderProvider].
    final rows = <Widget>[
      for (final row in ref.watch(homeRowOrderProvider))
        ...switch (row) {
          HomeRow.feed => [
            _feedingRow(context, ref),
            ?_solidsRow(context, ref),
          ],
          HomeRow.diaper => [_diaperRow(context, ref)],
          HomeRow.sleep => [?_sleepRow(context, ref)],
          HomeRow.pump => [?_pumpRow(context, ref)],
          HomeRow.fridge => [?_fridgeRow(context, ref)],
        },
    ];

    // A row that is coming due or overdue is coloured behind it: amber as
    // a feed or pump nears its time, a change reaches two hours, a wake
    // window opens or a bottle reaches two days; red once it is past.
    // Seen from across the room rather than read.
    final surface =
        Theme.of(context).cardTheme.color ??
        Theme.of(context).colorScheme.surfaceContainerLow;
    final dark = Theme.of(context).brightness == Brightness.dark;
    Color? tint(Widget row) {
      if (row is! _StatusRow) return null;
      final state = row.alert;
      if (state == null || state == DueState.upcoming) return null;
      // Softer in the dark: at full strength it was a block of bright
      // colour on a black screen, which glares at a night feed.
      return dark
          ? Color.alphaBlend(
              dueColors(context, state).background.withValues(alpha: 0.55),
              surface,
            )
          : dueTint(context, state, surface);
    }

    // Which state a coloured row is in, for [AlertRowMark]. Not a key: two
    // rows can be in the same state at once — a feed and a pump both
    // overdue — and two identical keys in one column throw, which took Home
    // down to an error screen.
    DueState? markFor(Widget row) =>
        tint(row) == null ? null : (row as _StatusRow).alert;

    if (ref.watch(homeStyleProvider) == HomeStyle.tiles) {
      return _HomeTiles(rows: rows, tint: tint, markFor: markFor, now: now);
    }

    return Card(
      margin: const EdgeInsets.all(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          children: [
            for (var i = 0; i < rows.length; i++) ...[
              // Indented to the text, not the icon: the icons then run down
              // the card as one column, and each rule underlines the row it
              // ends rather than cutting across the column.
              // No rule against a coloured row: its own edge does that job.
              if (i > 0 && tint(rows[i]) == null && tint(rows[i - 1]) == null)
                const Divider(
                  height: 1,
                  indent: _StatusRow.textInset,
                  endIndent: 16,
                )
              else if (i > 0)
                const SizedBox(height: 1),
              if (tint(rows[i]) case final colour?)
                // Painted behind the row rather than wrapping it, so the
                // row keeps its width and its text stays in line with the
                // rows above and below.
                AlertRowMark(
                  state: markFor(rows[i]),
                  ground: colour,
                  child: Stack(
                    children: [
                      Positioned.fill(
                        left: 8,
                        right: 8,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: colour,
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                      ),
                      rows[i],
                    ],
                  ),
                )
              else
                rows[i],
            ],
          ],
        ),
      ),
    );
  }

  /// The last milk feed, and when the next one is due.
  Widget _feedingRow(BuildContext context, WidgetRef ref) {
    final last = ref.watch(lastMilkFeedProvider);
    final units = ref.watch(unitSystemProvider);
    final due = ref.watch(nextFeedDueProvider);
    final nursing = ref.watch(nursingTimerProvider);

    DueState? state;
    var held = false;
    Widget? next;
    if (due != null) {
      final at = _keep(TimeOfDay.fromDateTime(due).format(context));
      final settings = ref.watch(reminderSettingsProvider);
      final away = ref.watch(activeStayProvider);
      final raw = feedDueState(due, now: now, within: settings.headsUp);
      // Held for a sleep only where the household asked for it: see
      // [holdFeedWhileAsleepProvider].
      final asleep = ref.watch(showSleepProvider)
          ? ref.watch(activeSleepProvider)
          : null;
      final hold = ref.watch(holdFeedWhileAsleepProvider);
      held = feedHeldForSleep(raw, asleep, hold: hold, now: now);
      state = feedStateWhileAway(
        feedStateWhileAsleep(raw, asleep, hold: hold, now: now),
        away,
      );
      next = DueChip(
        // The bar under the chip, as the fridge's bottles have theirs.
        barBelow: true,
        state: state,
        remaining: feedRemaining(
          due: due,
          interval: Duration(minutes: settings.intervalMinutes),
          now: now,
        ),
        soonFrom: dueSoonShare(
          headsUp: settings.headsUp,
          interval: Duration(minutes: settings.intervalMinutes),
        ),
        overdueFrom: dueOverdueShare(
          interval: Duration(minutes: settings.intervalMinutes),
        ),
        lateFrom: dueLateShare(
          interval: Duration(minutes: settings.intervalMinutes),
        ),
        // "Next feed 2h overdue" reads badly, so the wording flips once it
        // has slipped past.
        text: held
            ? dueLine('Feed', 'when they wake', 'due $at')
            : state.isPast
            ? dueLine('Feed', countdownLabel(due, now: now), 'due $at')
            : away != null && away.autoFeed
            ? autoFeedLine(due, now, at)
            : dueLine('Next feed', countdownLabel(due, now: now), at),
      );
    }

    return _StatusRow(
      // The chip says it in words; the row's tint says it before anything
      // is read.
      alert: state,
      icon: last == null ? Icons.child_care : FeedingFormat.typeIcon(last.type),
      onLog: () => logFeed(context, ref),
      logLabel: nursing != null
          ? 'Resume nursing'
          : ref.watch(bottleShortcutProvider)
          ? 'Log bottle'
          : 'Log feed',
      label: last == null
          ? 'Feed'
          : numberedLabel(
              'Feed',
              // Every milk feed today, bottle or breast; solids count on
              // their own row.
              numberToday(
                ref.watch(recentFeedingsProvider).value ?? const [],
                last,
                (e) => e.startTime,
                now,
                same: (e) => e.type != FeedingType.solids,
              ),
            ),
      empty: last == null,
      headline: last == null
          ? 'No feeds yet'
          : _join(
              _feedWhat(last),
              _keep(FeedingFormat.measure(last, _headlineUnits) ?? ''),
            ),
      when: last?.startTime,
      now: now,
      detail: last == null
          ? null
          : FeedingFormat.extras(
              last,
              units,
              // Said in the headline already, for a bottle.
              milk: last.type != FeedingType.bottle,
              // And for a breastfeed, the side.
              side: last.type != FeedingType.breast,
            ),
      // How much today, beside the clock time, as the diaper row has its
      // counts: what the line under the card used to say on its own.
      tally: _feedTotal(ref, units),
      badge: nursing == null
          ? null
          : ActiveTimerPill(
              key: const ValueKey('home-nursing-timer'),
              verb: 'Nursing',
              timer: nursing.session,
              now: now,
              onPressed: () =>
                  showFeedingQuickLog(context, type: FeedingType.breast),
            ),
      chips: [?next],
    );
  }

  /// "Today: 540 ml · 25 min breast", or as much of it as today has: the
  /// volume is the bottles', said without the word, since only a bottle has
  /// one.
  /// Null before anything has been drunk today.
  Widget? _feedTotal(WidgetRef ref, UnitSystem units) {
    final stats = DayStats.from([
      for (final f in ref.watch(recentFeedingsProvider).value ?? const [])
        if (TimelineFormat.isSameDay(f.startTime, now)) f,
    ], const []);
    final parts = [
      if (stats.bottleMl > 0) formatVolume(stats.bottleMl, units),
      if (stats.breastMinutes > 0)
        '${stats.breastMinutes}\u00a0min\u00a0breast',
    ];
    return parts.isEmpty ? null : TodayTotal(parts: parts);
  }

  /// Solids, with no countdown attached.
  ///
  /// Null until solids have actually been logged — a permanently empty
  /// solids row would be clutter for every family not weaning yet.
  /// Deliberately has no next-feed chip: solids don't drive the milk clock,
  /// and there is no meaningful "next solids" to predict.
  Widget? _solidsRow(BuildContext context, WidgetRef ref) {
    final last = ref.watch(lastSolidsProvider);
    if (last == null) return null;
    final units = ref.watch(unitSystemProvider);

    return _StatusRow(
      icon: FeedingFormat.typeIcon(FeedingType.solids),
      onLog: () => showFeedingQuickLog(context, type: FeedingType.solids),
      logLabel: 'Log solids',
      label: numberedLabel(
        'Solids',
        numberToday(
          ref.watch(recentFeedingsProvider).value ?? const [],
          last,
          (e) => e.startTime,
          now,
          same: (e) => e.type == FeedingType.solids,
        ),
      ),
      headline: _join(
        FeedingFormat.eventLabel(last),
        _keep(FeedingFormat.measure(last, units) ?? ''),
      ),
      when: last.startTime,
      now: now,
      detail: FeedingFormat.extras(last, units),
    );
  }

  Widget _diaperRow(BuildContext context, WidgetRef ref) {
    final last = ref.watch(lastDiaperProvider);
    // Paused while the baby is away: nobody at home can change them.
    final state = diaperStateWhileAway(
      diaperDueState(last?.time, now: now),
      ref.watch(activeStayProvider),
    );
    final notes = last?.notes?.trim() ?? '';
    return _StatusRow(
      // Its own clock, escalating like the feed row above it: amber at two
      // hours since the last change, red at three. The tint is all that says
      // so on this row, so it is said to a screen reader too.
      alert: state,
      alertLabel: switch (state) {
        DueState.late => 'Change well overdue',
        DueState.overdue => 'Change overdue',
        DueState.soon => 'Change due soon',
        _ => null,
      },
      icon: last == null
          ? Icons.baby_changing_station
          : DiaperFormat.typeIcon(last.type),
      onLog: () => showDiaperQuickLog(context),
      logLabel: 'Log diaper',
      label: last == null
          ? 'Diaper'
          : numberedLabel(
              'Diaper',
              numberToday(
                ref.watch(recentDiapersProvider).value ?? const [],
                last,
                (e) => e.time,
                now,
              ),
            ),
      empty: last == null,
      headline: last == null ? 'No changes yet' : DiaperFormat.summary(last),
      when: last?.time,
      now: now,
      detail: notes,
      // Today's changes by what was in them, on the line beside the clock
      // time, which this row otherwise leaves empty — so it costs no height.
      // The Insights day view's bar said the same at three lines' height.
      // Not before the first change ever, when it would count nothing.
      tally: last == null
          ? null
          : DiaperTally(mix: watchTodaysDiaperMix(ref, now)),
    );
  }

  /// The last pump session, and when the next one is due.
  ///
  /// Two things have to be true before it appears. Pumping has to be
  /// switched on — a household that hid the pumping action has said pumping
  /// is not part of their day, the same reading the bottle suggestion chips
  /// take of that preference — and there has to be a session to show, so the
  /// row does not sit empty on the day the setting is first left alone.
  ///
  /// The countdown is a third condition on top of those, and only on the
  /// chip: a cadence has to have been set (see [pumpIntervalProvider], which
  /// is off until it is). Without one the row is what it was before — when
  /// the last session was, and no colour — because there is nothing to be
  /// late for. With one it escalates exactly like the feeding row, chip and
  /// tint together, since a caregiver who set a cadence did so to be told
  /// when it has slipped.
  Widget? _pumpRow(BuildContext context, WidgetRef ref) {
    if (!ref.watch(showPumpingActionProvider)) return null;
    final last = ref.watch(lastPumpingProvider);
    final units = ref.watch(unitSystemProvider);
    final due = ref.watch(nextPumpDueProvider);
    final pumpTimer = ref.watch(pumpTimerProvider);

    DueState? state;
    Widget? next;
    if (due != null) {
      // The heads-up the caregiver already chose for feeds. It is an answer
      // to "how much notice do I want", which does not change subject with
      // the row, and a second dropdown asking it again would be a setting
      // earning its keep only in the settings screen.
      final headsUp = ref.watch(reminderSettingsProvider).headsUp;
      state = feedDueState(due, now: now, within: headsUp);
      final at = _keep(TimeOfDay.fromDateTime(due).format(context));
      next = DueChip(
        // The bar under the chip, as the fridge's bottles have theirs.
        barBelow: true,
        state: state,
        remaining: feedRemaining(
          due: due,
          interval: Duration(minutes: ref.watch(pumpIntervalProvider)),
          now: now,
        ),
        soonFrom: dueSoonShare(
          headsUp: headsUp,
          interval: Duration(minutes: ref.watch(pumpIntervalProvider)),
        ),
        overdueFrom: dueOverdueShare(
          interval: Duration(minutes: ref.watch(pumpIntervalProvider)),
        ),
        lateFrom: dueLateShare(
          interval: Duration(minutes: ref.watch(pumpIntervalProvider)),
        ),
        // Flipped once it has slipped past, the way the feed chip is: "Next
        // pump 40m overdue" reads as a contradiction.
        text: state.isPast
            ? dueLine('Pump', countdownLabel(due, now: now), 'due $at')
            : dueLine('Next pump', countdownLabel(due, now: now), at),
      );
    }

    return _StatusRow(
      alert: state,
      icon: PumpingFormat.icon,
      onLog: () => showPumpingQuickLog(context),
      logLabel: 'Log pump',
      label: last == null
          ? 'Pump'
          : numberedLabel(
              'Pump',
              numberToday(
                ref.watch(recentPumpingProvider).value ?? const [],
                last,
                (e) => e.time,
                now,
              ),
            ),
      empty: last == null,
      headline: last == null
          ? 'No sessions yet'
          : switch ([
              if (last.side != null) FeedingFormat.sideLabel(last.side!),
              if (PumpingFormat.measure(last, _headlineUnits) case final m?)
                _keep(m),
              // How long it took, beside how much: the line under it is
              // today's total now.
              if (last.amountMl != null && last.durationMinutes != null)
                _keep('${last.durationMinutes} min'),
            ]) {
              [] => 'Pumped',
              final parts => parts.join(' · '),
            },
      when: last?.time,
      now: now,
      detail: last?.notes?.trim(),
      tally: switch ([
        for (final p in ref.watch(recentPumpingProvider).value ?? const [])
          if (TimelineFormat.isSameDay(p.time, now)) p.amountMl ?? 0,
      ].fold<double>(0, (a, b) => a + b)) {
        final ml when ml > 0 => TodayTotal(parts: [formatVolume(ml, units)]),
        _ => null,
      },
      badge: pumpTimer == null
          ? null
          : ActiveTimerPill(
              key: const ValueKey('home-pump-timer'),
              verb: 'Pumping',
              timer: pumpTimer,
              now: now,
              onPressed: () => showPumpingQuickLog(context),
            ),
      chips: [?next],
    );
  }

  /// Asleep or awake, and since when, with the one-tap way to say the baby
  /// has just gone down or just woken.
  ///
  /// Either way the row reads as a state and how long it has lasted —
  /// "Asleep · 42m ago", "Awake · 1h 50m ago" — because how long they have
  /// been awake is what decides the next nap, and how long they have been
  /// asleep is what the other caregiver walks in wanting to know.
  ///
  /// A sleep left running past [SleepFormat.forgottenAfter] is marked, and
  /// its button asks for the wake time instead of stamping now: ending it
  /// with one tap would save a fifteen-hour sleep nobody had.
  Widget? _sleepRow(BuildContext context, WidgetRef ref) {
    if (!ref.watch(showSleepProvider)) return null;
    final active = ref.watch(activeSleepProvider);
    final last = ref.watch(lastFinishedSleepProvider);
    final today = SleepFormat.today(
      ref.watch(recentSleepsProvider).value ?? const [],
      now,
    );
    final forgotten = active != null && SleepFormat.looksForgotten(active, now);

    final Widget button;
    if (active == null) {
      button = _SleepButton(
        key: const ValueKey('sleep-start-now'),
        icon: SleepFormat.icon,
        label: 'Asleep now',
        onPressed: () => startSleep(context, ref),
      );
    } else if (forgotten) {
      button = _SleepButton(
        key: const ValueKey('sleep-set-wake'),
        icon: Icons.edit_calendar_outlined,
        label: 'Set wake time',
        onPressed: () {
          unawaited(HapticFeedback.selectionClick());
          showSleepSheet(context, existing: active);
        },
      );
    } else {
      button = _SleepButton(
        key: const ValueKey('sleep-woke-now'),
        icon: Icons.wb_sunny_outlined,
        label: 'Woke up',
        onPressed: () => endSleep(context, ref, active),
      );
    }

    // When the next sleep is likely due, once the baby has woken from one.
    final baby = ref.watch(currentBabyProvider);
    final wake = active != null || last?.end == null || baby == null
        ? null
        : ref.watch(showWakeWindowProvider)
        ? WakeState.of(
            awakeSince: last!.end!,
            window: WakeWindow.forAge(baby.birthDate, now),
            now: now,
          )
        : null;
    // Escalating as the diaper row does. The line under it says the same in
    // words, so there is no label for a screen reader to add.
    final due = sleepDueState(
      wake,
      now: now,
      stay: ref.watch(activeStayProvider),
    );

    return _StatusRow(
      alert: forgotten ? DueState.overdue : due,
      alertLabel: forgotten ? 'Still asleep? Started a long time ago' : null,
      icon: SleepFormat.icon,
      onLog: () => showSleepSheet(context),
      logLabel: 'Log a past sleep',
      label: 'Sleep',
      empty: active == null && last == null,
      headline: active != null
          ? (forgotten ? 'Still asleep?' : 'Asleep')
          : last != null
          ? 'Awake'
          : 'No sleeps yet',
      when: active?.start ?? last?.end,
      now: now,
      detail: active != null
          ? SleepFormat.kind(active, now)
          : last != null
          ? 'After a ${_whole(SleepFormat.length(last.duration(now)))} '
                '${SleepFormat.kind(last, now).toLowerCase()}'
          : null,
      tally: today == null
          ? null
          : TodayTotal(
              parts: [
                _whole(SleepFormat.length(today.total)),
                if (today.naps > 0)
                  today.naps == 1 ? '1\u00a0nap' : '${today.naps}\u00a0naps',
              ],
            ),
      // At the end of the label's line, where the fridge row has its way
      // in, rather than a full-size button on a line of its own under the
      // reading: that line made sleep the tallest row on the card.
      badge: button,
      chips: [?_wakeChip(context, wake, due, baby)],
    );
  }

  /// "Next sleep in 25m · 2:15–3:00 PM": the usual window for the baby's
  /// age, measured from when they woke.
  ///
  /// In the row's own colour, [due]: amber once the window opens, red once
  /// it ends, purple an hour after that.
  ///
  /// Tapping it says how it is worked out: it reads as a prediction, and is
  /// only what is usual at the baby's age.
  Widget? _wakeChip(
    BuildContext context,
    WakeState? wake,
    DueState? due,
    Baby? baby,
  ) {
    if (wake == null) return null;
    String clock(DateTime t) =>
        _keep(TimeOfDay.fromDateTime(t).format(context));
    final span = '${clock(wake.opens)}–${clock(wake.closes)}';
    return DueChip(
      key: const ValueKey('wake-window'),
      // A line, as the feed row's countdown is, without the bar: there is
      // nothing running out.
      barBelow: true,
      // Not the moon, which the row has already: this is what says the line
      // can be tapped, and in its place it takes no width from the times.
      icon: Icons.info_outline,
      onExplain: () => showWakeWindowInfo(context, baby: baby, now: now),
      state: due ?? DueState.upcoming,
      text: switch (wake.phase) {
        WakePhase.early => dueLine(
          'Next sleep',
          countdownLabel(wake.opens, now: now),
          span,
        ),
        WakePhase.open => dueLine(
          'Sleep window',
          'open now',
          'until ${clock(wake.closes)}',
        ),
        WakePhase.past => dueLine(
          'Sleep window',
          'passed',
          'ended ${clock(wake.closes)}',
        ),
      },
    );
  }

  /// What is in the fridge, and the way in to it.
  ///
  /// A row of its own rather than a button on the pump row, where it used to
  /// be: the fridge holds formula and whole milk as well as pumped milk, and
  /// a household that hid pumping still has one. Shown whenever the fridge
  /// is switched on, empty or not — "Empty" is an answer, and the button is
  /// how a first bottle gets added.
  ///
  /// Marked by its oldest bottle, the way the fridge's own cards are: amber
  /// from two days, red from three, purple once one is past its drink-by.
  Widget? _fridgeRow(BuildContext context, WidgetRef ref) {
    if (!ref.watch(showFridgeProvider)) return null;
    final shelf = ref.watch(fridgeShelfProvider);

    int count(bool Function(FridgeBottle b) test) => shelf.where(test).length;
    final past = count((b) => isPastDrinkBy(b.filledAt, now));
    final old = count((b) => BottleAge.of(b.filledAt, now) == BottleAge.old);
    final aging = count(
      (b) => BottleAge.of(b.filledAt, now) == BottleAge.aging,
    );
    // The most pressing one, said once: the fridge screen has the rest.
    String are(int n) => n == 1 ? 'is' : 'are';
    final warning = past > 0
        ? '$past ${are(past)} past drink-by'
        : old > 0
        ? '$old ${are(old)} 3+ days old'
        : aging > 0
        ? '$aging ${are(aging)} 2+ days old'
        : '';

    final next = upNext(shelf);
    final bottles = _bottlePicture(
      shelf,
      Theme.of(context).colorScheme.primary,
      ref.watch(bottleSizesProvider),
    );
    final under = next != null || shelf.length > _maxBeside && bottles != null;

    return _StatusRow(
      // Purple once a bottle is past its drink-by: the fridge's own "late".
      alert: past > 0
          ? DueState.late
          : old > 0
          ? DueState.overdue
          : aging > 0
          ? DueState.soon
          : null,
      // The way into the fridge, at the end of the label's line.
      badge: DetailPill(
        key: const ValueKey('fridge-open'),
        label: 'Open',
        semanticLabel: 'In the fridge',
        onTap: () => context.push(AppRoutes.fridge),
      ),
      icon: FridgeButton.icon,
      onLog: () => showBottleSheet(
        context,
        prefillFrom: unbottledPump(
          ref.read(lastPumpingProvider),
          shelf: shelf,
          feeds: ref.read(recentFeedingsProvider).value ?? const [],
        ),
        pumps: linkablePumps(
          ref.read(recentPumpingProvider).value ?? const [],
          now,
        ),
      ),
      logLabel: 'Add a bottle to the fridge',
      label: 'Fridge',
      empty: shelf.isEmpty,
      headline: switch (shelf.length) {
        0 => 'Empty',
        final n => _join(
          n == 1 ? '1 bottle' : '$n bottles',
          _keep(formatVolume(totalMl(shelf), _headlineUnits)),
        ),
      },
      // Beside the headline while they fit there. Four or more, or any
      // number with one up next, go on the line under it.
      picture: under ? null : bottles,
      chips: [
        if (under)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            // The bottles, and at the right of the same line the button that
            // feeds the one up next: under them it had a line of its own,
            // and made this the tallest row on the card. A Wrap, so that it
            // goes back under them where the two do not fit, on a small
            // phone or at a large text size.
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                ?bottles,
                if (next != null)
                  UpNextButton(
                    short: ref.watch(homeStyleProvider) == HomeStyle.tiles,
                  ),
              ],
            ),
          ),
      ],
      detail: warning,
      now: now,
    );
  }

  /// The bottles themselves, up to [_maxDrawn], drawn filled to their
  /// level, oldest first as on the fridge's own shelf: small bottles say
  /// "this many, and how full" at a glance. Past that a row of drawings is
  /// slower to read than the count the headline already gives, so null.
  static Widget? _bottlePicture(
    List<FridgeBottle> shelf,
    Color marker,
    BottleSizes sizes,
  ) {
    if (shelf.isEmpty || shelf.length > _maxDrawn) return null;
    final anyLarge = shelf.any((b) => isLargeBottle(b.amountMl, sizes));
    const height = 40.0;
    const gap = 4.0;
    const width = height * BottleGauge.aspectRatio;
    // The one up next stands first, as on the shelf, with a bar under it in
    // the app's colour: which bottle the button below is about.
    final next = upNext(shelf);
    final shown = next == null
        ? shelf
        : [
            next,
            for (final b in shelf)
              if (b.id != next.id) b,
          ];
    // The headline says how many and how much; this only says it again.
    return ExcludeSemantics(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (i, b) in shown.indexed) ...[
            if (i > 0) const SizedBox(width: gap),
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  key: ValueKey('home-bottle-${b.id}'),
                  width: width,
                  height: height,
                  child: BottleGauge(
                    amountMl: b.amountMl,
                    kind: b.kind,
                    layers: b.layers,
                    vessel: b.vessel,
                    sizes: sizes,
                    beside: anyLarge,
                  ),
                ),
                // Room for the bar under every bottle, so they stand level.
                if (next != null)
                  Container(
                    key: b.id == next.id
                        ? const ValueKey('home-bottle-up-next')
                        : null,
                    margin: const EdgeInsets.only(top: 3),
                    width: width,
                    height: 3,
                    decoration: BoxDecoration(
                      color: b.id == next.id ? marker : null,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  /// The units a feed, pump or fridge row's headline gives its amount in:
  /// millilitres alone, whatever the caregiver's setting.
  ///
  /// With US units it read "Bottle · 150 ml (5.1 fl oz)", which took two
  /// lines on a phone, and "Breast milk · 150 ml (5.1 fl oz)" more. One
  /// unit is enough to glance at, and millilitres are the one that was
  /// typed and is printed on the bottle (see `VolumeUnit.initial`). The
  /// ounces are still on Home, in today's total on the line under it, and
  /// beside the millilitres everywhere else.
  static const _headlineUnits = UnitSystem.metric;

  /// The most bottles drawn on the row before only the count is given.
  static const _maxDrawn = 6;

  /// The most drawn beside the headline; more go on a line under it.
  static const _maxBeside = 3;

  /// [text] with each number held to the word after it, so "120 ml" and
  /// "2:50 PM" never come apart across a line. Only those spaces: "120 ml
  /// (4.1 fl oz)" can still break between the two.
  static String _keep(String text) =>
      text.replaceAll(RegExp(r'(?<=\d) '), '\u00a0');

  /// [text] held together on one line: "1h 25m", which [_keep] would let
  /// break, since its space follows a letter rather than a number.
  static String _whole(String text) => text.replaceAll(' ', '\u00a0');

  /// What the last feed was, for the feed row's headline, with what used to
  /// take a line of its own under it folded in.
  ///
  /// A bottle by what was in it — "Breast milk · 120 ml" — in place of the
  /// word "Bottle", since the volume already says it was one. A breastfeed
  /// by its side — "Breast · Right · 18 min" — as the pump row gives its
  /// own: "Breastfeeding · 18 min" over a line saying "Right" made the feed
  /// row the tallest on Home (#80).
  static String _feedWhat(FeedingEvent last) => switch (last) {
    FeedingEvent(type: FeedingType.bottle, :final milk?) => [
      milk.label,
      if (last.isSnack) 'Snack',
    ].join(' · '),
    FeedingEvent(type: FeedingType.breast) => [
      'Breast',
      if (last.isSnack) 'Snack',
      if (last.side case final side?) FeedingFormat.sideLabel(side),
    ].join(' · '),
    _ => FeedingFormat.eventLabel(last),
  };

  static String _join(String label, String details) =>
      details.isEmpty ? label : '$label · $details';
}

/// "Next feed in 1h 30m · 4:47 AM", worded to wrap well: the countdown and
/// the time are each held together, and the dot stays at the end of the
/// first line. Wrapped as it was, the second line began with a lone "·".
String dueLine(String lead, String countdown, String time) {
  String keep(String s) => s.replaceAll(' ', '\u00a0');
  // "due 8:06 AM" may break after "due": kept whole, it was too long to
  // follow "20m overdue ·" on a nursery card's second line, and was cut
  // to "due…".
  final clock = time.startsWith('due ')
      ? 'due ${keep(time.substring(4))}'
      : keep(time);
  return '$lead ${keep(countdown)}\u00a0· $clock';
}

/// A countdown to something being due, as a tinted pill.
///
/// It used to be a small grey line under the last feed, which buried the one
/// piece of information on the row you can still act on. A filled chip at
/// [TextTheme.titleSmall] reads as its own thing, and warms through amber to
/// the error palette as the thing it counts to comes due.
///
/// Named for the job rather than for feeds: it carries the pump countdown on
/// the row below as well, and the wording is the caller's to supply.
/// Amber is spelled out rather than taken from the scheme because no Material
/// role means "warning": the seed decides what `tertiary` looks like, and
/// across this app's four accents it lands anywhere from pink to green. A
/// caution colour has to mean caution whichever accent is chosen, the same
/// way `error` does.
const _soonLight = (
  background: Color(0xFFFFE7A8),
  foreground: Color(0xFF5A4200),
);

// Brighter than a Material dark container usually runs. `errorContainer` is
// vivid in this scheme, and a dim amber next to it broke the escalation:
// upcoming and soon both read as "not the red one".
const _soonDark = (
  background: Color(0xFF6B5200),
  foreground: Color(0xFFFFE7A8),
);

/// Overdue in a light theme, hand-picked for the same reason the amber is.
///
/// `errorContainer` reads fine as a solid chip, but this scheme places it a
/// hair from the surface — measured at (243, 227, 230) against a (235, 229,
/// 241) card — so as a tint it all but disappears, and red came out quieter
/// than amber. A warning's last step cannot be its faintest.
///
/// Dark keeps `errorContainer`: the note on [_soonDark] above already
/// records that it is vivid there, which is the whole reason that amber had
/// to be brightened to keep up with it.
const _overdueLight = (
  background: Color(0xFFFFCFCB),
  foreground: Color(0xFF5F1412),
);

/// An hour or more late, in purple: past red, as weather and air-quality
/// scales go, and far enough from it in hue to tell apart on a dim screen
/// at 3am, which a darker red was not.
const _lateLight = (
  background: Color(0xFFE6D3F8),
  foreground: Color(0xFF3B1260),
);
const _lateDark = (
  background: Color(0xFF55287F),
  foreground: Color(0xFFF0E1FF),
);

/// How a feed-due state is coloured, for anything that wants to show it.
///
/// Shared rather than private to [DueChip] because nursery mode tints
/// the whole "Last fed" card with the same escalation, and two copies of the
/// amber would drift apart the first time one of them was adjusted.
({Color background, Color foreground, IconData icon}) dueColors(
  BuildContext context,
  DueState state,
) {
  final theme = Theme.of(context);
  final scheme = theme.colorScheme;
  final soon = theme.brightness == Brightness.dark ? _soonDark : _soonLight;

  final late = theme.brightness == Brightness.dark ? _lateDark : _lateLight;

  return switch (state) {
    DueState.late => (
      background: late.background,
      foreground: late.foreground,
      icon: Icons.notification_important,
    ),
    DueState.overdue => (
      background: theme.brightness == Brightness.dark
          ? scheme.errorContainer
          : _overdueLight.background,
      foreground: theme.brightness == Brightness.dark
          ? scheme.onErrorContainer
          : _overdueLight.foreground,
      icon: Icons.notifications_active,
    ),
    DueState.soon => (
      background: soon.background,
      foreground: soon.foreground,
      icon: Icons.notifications_none,
    ),
    DueState.upcoming => (
      background: scheme.secondaryContainer,
      foreground: scheme.onSecondaryContainer,
      icon: Icons.schedule,
    ),
  };
}

/// [dueColors]'s background, softened onto [on].
///
/// Softened rather than used neat, for two reasons. The next-feed chip sits
/// on top of it and would vanish into a surface of its own exact colour; and
/// the surrounding text is `onSurface`, which is only guaranteed to read
/// against something surface-shaped.
///
/// The strength climbs with the state, and has to. A flat blend does not
/// preserve the escalation: `errorContainer` in this scheme sits close to
/// the surface, while the amber is hand-picked and saturated, so at equal
/// strength red came out *paler* than amber — the last step of a warning
/// reading as the quietest. Measured on the nursery cards, where the two sit
/// side by side and the inversion is plain.
double _tintStrength(DueState state) => switch (state) {
  DueState.upcoming => 0.35,
  DueState.soon => 0.55,
  DueState.overdue => 0.85,
  DueState.late => 0.9,
};

Color dueTint(BuildContext context, DueState state, Color on) =>
    Color.alphaBlend(
      dueColors(
        context,
        state,
      ).background.withValues(alpha: _tintStrength(state)),
      on,
    );

class DueChip extends StatelessWidget {
  const DueChip({
    super.key,
    required this.text,
    required this.state,
    this.remaining,
    this.soonFrom,
    this.overdueFrom,
    this.lateFrom,
    this.icon,
    this.barBelow = false,
    this.onExplain,
  });

  /// Where along the track the due time falls, and an hour past it — see
  /// [dueOverdueShare] and [dueLateShare]. Red between the two, purple to
  /// the left of the second. Null leaves the bar ending at the due time.
  final double? overdueFrom;
  final double? lateFrom;

  final String text;
  final DueState state;

  /// In place of the state's own icon. Its bell says a reminder is coming,
  /// which is not true of every chip.
  final IconData? icon;

  /// How much of the gap to the next feed is left, 1 to 0, drawn as a track
  /// depleting along the chip's own bottom edge. Null draws nothing.
  ///
  /// Inside the chip rather than beside it, because it is the same fact the
  /// words are already stating and belongs to them. It costs no layout on
  /// either screen, and it tells you what the words cannot without doing
  /// arithmetic against your own interval: whether "26m" is a third of the
  /// way through or nine tenths.
  final double? remaining;

  /// Where along the track the heads-up starts — see [dueSoonShare]. The
  /// stretch below it is amber, the rest the app's colour, the way the
  /// fridge's drink-by bar is banded: so how near the chip is to turning
  /// amber can be seen, not only that it has. Null keeps it one colour.
  final double? soonFrom;

  /// The track as a bar of its own under the chip, the bottle cards' time
  /// bar's height and shape, rather than an underline along its edge: how
  /// Home's feed and pump rows show it, so they read like the fridge's.
  final bool barBelow;

  /// Opens an explanation of the line. Only with [barBelow], and with an
  /// [icon] that looks like it answers a tap. Null for a line that says all
  /// there is.
  final VoidCallback? onExplain;

  /// Thick enough to read the bands in, thin enough to stay an underline.
  static const double _trackHeight = 4;

  /// The bottle cards' time bar's height, for [barBelow].
  static const double _barHeight = 8;

  @override
  Widget build(BuildContext context) {
    final (:background, :foreground, icon: stateIcon) = dueColors(
      context,
      state,
    );
    final icon = this.icon ?? stateIcon;
    final inks = warningInks(context);
    // With the bar below, the chip itself carries no underline.
    final left = barBelow ? null : remaining;
    final amber = soonFrom;
    final red = overdueFrom ?? 0.0;
    final purple = lateFrom ?? 0.0;
    final bands = <TrackBand>[
      if (purple > 0) (from: 0.0, to: purple, colour: inks.late),
      if (red > purple) (from: purple, to: red, colour: inks.overdue),
      if (amber != null && amber > red)
        (from: red, to: amber, colour: inks.soon),
      (from: amber ?? red, to: 1.0, colour: inks.ok),
    ];

    if (barBelow) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          _line(context, foreground, icon),
          if (remaining case final rest?) ...[
            const SizedBox(height: 6),
            BandedTrack(
              remaining: rest,
              height: _barHeight,
              cut:
                  Theme.of(context).cardTheme.color ??
                  Theme.of(context).colorScheme.surfaceContainerLow,
              bands: bands,
            ),
          ],
        ],
      );
    }
    return _chip(context, background, foreground, icon, left, bands);
  }

  /// [barBelow]'s words: a plain line over the bar, with no pill round it.
  ///
  /// The pill and the bar under it said the same thing twice and took two
  /// rows' height to do it. The bar carries the colour now, so the words
  /// only need the state's ink, which [dueColors] picks to read on a card as
  /// well as on its own background.
  Widget _line(BuildContext context, Color foreground, IconData icon) {
    final explain = onExplain;
    final line = Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        children: [
          Icon(icon, size: 16, color: foreground),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              text,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: foreground,
                fontWeight: FontWeight.w600,
              ),
              // Four: the clock time is the end of the line, and a tighter limit
              // lost its AM or PM. Half a phone's width, on Home's tiles, takes
              // all four for "Next sleep / in 24m · / 10:44 AM– / 11:29 AM".
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
    if (explain == null) return line;
    return MergeSemantics(
      child: Semantics(
        button: true,
        hint: 'How this works',
        child: InkWell(
          onTap: explain,
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            // Under the line as well as over it: a finger's worth of target.
            padding: const EdgeInsets.only(bottom: 8),
            child: line,
          ),
        ),
      ),
    );
  }

  Widget _chip(
    BuildContext context,
    Color background,
    Color foreground,
    IconData icon,
    double? left,
    List<TrackBand> bands,
  ) {
    return Container(
      margin: const EdgeInsets.only(top: 8),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(10),
      ),
      // The track runs to the chip's edge, so the corners have to cut it.
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          if (left != null)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: BandedTrack(
                remaining: left,
                height: _trackHeight,
                rounded: false,
                cut: background,
                bands: bands,
              ),
            ),
          Padding(
            padding: EdgeInsets.fromLTRB(
              10,
              6,
              10,
              left == null ? 6 : 6 + _trackHeight,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 16, color: foreground),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    text,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      color: foreground,
                      fontWeight: FontWeight.w600,
                    ),
                    // Three lines before an ellipsis: at a large text size the
                    // clock time is the end of the line, and the first thing
                    // a short limit would lose. On a nursery card "Pump / 20m
                    // overdue · due / 8:06 AM" takes all three, and two cut
                    // it to "due…". A sleep's two clock times on one of Home's
                    // tiles take a fourth.
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// One row: what it is, what happened, when, and what is coming.
///
/// Read in three passes, each down one edge of the card. The small capital
/// label says which row is which; the bold line under it is what happened —
/// "Bottle · 120 ml" — and the right-hand column is when, "2h 20m ago" over
/// the clock time, lined up from row to row so the times can be compared
/// without reading anything else. Detail too long for the headline gets a
/// line of its own under it rather than an ellipsis, and whatever is coming
/// next — a countdown, a wait — runs the full width underneath.
///
/// The rows used to lead with "Last fed" and the time ago, with what was fed
/// and the clock time run together into one grey line that the notes pushed
/// out of sight. Every row was the same shape of sentence, so nothing in it
/// stood out, and the one thing that varies — what happened — was the
/// first to be cut.
class _StatusRow extends StatelessWidget {
  const _StatusRow({
    required this.icon,
    required this.label,
    required this.headline,
    required this.now,
    this.when,
    this.detail,
    this.tally,
    this.chips = const [],
    this.alert,
    this.alertLabel,
    this.picture,
    this.onLog,
    this.logLabel,
    this.badge,
    this.empty = false,
  });

  /// Where the text starts: the padding, the icon, and the gap after it.
  /// The card's dividers start here too.
  static const double textInset = 16 + 48 + 16;

  final IconData icon;

  /// What the row is about, set small and in capitals above the headline:
  /// "Feed". A name rather than a phrase like "Last fed", so it reads as a
  /// heading and not as the start of a sentence.
  final String label;

  /// What happened: "Bottle · 120 ml", or what to say when nothing has.
  final String headline;

  /// When it happened, for the time column. Null leaves the column out.
  final DateTime? when;
  final DateTime now;

  /// Anything else worth knowing — the milk, the notes — on a
  /// muted line of its own. Empty or null for none.
  final String? detail;

  /// A small reading of its own on the line under the headline, level with
  /// the clock time, before [detail]: the diaper row's counts for today.
  final Widget? tally;

  /// What happens next, each across the row's full width under the text.
  final List<Widget> chips;

  /// Whether this row is asking for something: the card tints the row
  /// amber when it soon will be, red once it is, purple well past it.
  ///
  /// It once carried a dot beside the label as well; see [_Eyebrow] for why
  /// that went.
  final DueState? alert;

  /// What [alert] means, for a screen reader — given only where nothing
  /// else on the row says it in words. A row with a chip has the chip.
  final String? alertLabel;

  /// Drawn at the trailing edge, beside the headline: the fridge's bottles.
  final Widget? picture;

  /// Logs another of what this row reports — tapping its icon. The way to
  /// log from Home: the row's icon is the button, so the reading and the way
  /// to add to it are one thing, and there is no separate row of log buttons
  /// above the card saying the same three words again.
  final VoidCallback? onLog;

  /// What [onLog] does, for its tooltip and for a screen reader: "Log feed".
  final String? logLabel;

  /// Something small at the end of the label's line: the way into the
  /// row's own screen, for a row that leads anywhere — the fridge's
  /// [DetailPill]. Nothing else on a row answers a tap that does not look
  /// like it would.
  final Widget? badge;

  /// Nothing logged yet: "No sessions yet". Drawn as one quiet line, the
  /// label and [headline] side by side in muted type, with its log icon and
  /// anything it offers (a button, the fridge's way in) kept.
  ///
  /// A row with nothing in it used to stand as tall and as bold as one with
  /// a reading, so a new household's card was mostly the words "yet" and
  /// "Empty" in a large face, and the rows that did say something had to be
  /// found among them.
  final bool empty;

  VoidCallback? get _onLogPressed => switch (onLog) {
    final log? => () {
      unawaited(HapticFeedback.selectionClick());
      log();
    },
    null => null,
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (empty) return _buildEmpty(context, theme);
    final at = when;
    final trailing = [?picture];
    final log = _onLogPressed;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        // The icon sits level with the label rather than centred on a row
        // whose height now changes with its chips.
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          switch (log) {
            final onPressed? => _LogIcon(
              icon: icon,
              label: logLabel ?? 'Log',
              onPressed: onPressed,
            ),
            null => CircleAvatar(
              radius: 24,
              backgroundColor: theme.colorScheme.primaryContainer,
              child: Icon(icon, color: theme.colorScheme.onPrimaryContainer),
            ),
          },
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Eyebrow(
                  label: label,
                  alert: alert,
                  alertLabel: alertLabel,
                  trailing: badge,
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    Expanded(
                      child: _Reading(
                        headline: headline,
                        detail: detail,
                        tally: tally,
                        ago: at == null
                            ? null
                            : FeedingFormat.shortAgo(at, now: now),
                        clock: at == null
                            ? null
                            : FeedingFormat.clockStamp(context, at, now: now),
                      ),
                    ),
                    for (final it in trailing) ...[
                      const SizedBox(width: 8),
                      it,
                    ],
                  ],
                ),
                ...chips,
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmpty(BuildContext context, ThemeData theme) {
    final muted = theme.colorScheme.onSurfaceVariant;
    final log = _onLogPressed;
    final line = LayoutBuilder(
      builder: (context, c) => Row(
        children: [
          Expanded(
            child: InkWell(
              onTap: log,
              borderRadius: BorderRadius.circular(8),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Semantics(
                      button: log != null,
                      label: log == null
                          ? '$label. $headline'
                          : '$label. $headline. Tap to log',
                      excludeSemantics: true,
                      // Side by side where they fit; the headline under the label
                      // where they do not, at a large text size on a small phone.
                      child: Wrap(
                        spacing: 12,
                        runSpacing: 2,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            label.toUpperCase(),
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: muted,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 1.1,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            headline,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: muted,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (log != null)
                            Text(
                              'Tap to log',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.primary,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (badge case final b?) ...[
            const SizedBox(width: 8),
            _LineEnd(width: c.maxWidth, child: b),
          ],
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          switch (log) {
            final onPressed? => _LogIcon(
              icon: icon,
              label: logLabel ?? 'Log',
              onPressed: onPressed,
            ),
            null => CircleAvatar(
              radius: 24,
              backgroundColor: theme.colorScheme.primaryContainer,
              child: Icon(icon, color: theme.colorScheme.onPrimaryContainer),
            ),
          },
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [line, ...chips],
            ),
          ),
        ],
      ),
    );
  }
}

/// A row's label, small and in capitals.
///
/// It used to carry a coloured dot in front whenever the row was warning.
/// The row is tinted in exactly those states, though, so the dot said again
/// what the whole row already said, and on an overdue feed it was one of
/// four signals at once (tint, dot, chip text, bar). The tint and the words
/// stay; the dot went. What it told a screen reader, [alertLabel], is now
/// spoken with the label.
class _Eyebrow extends StatelessWidget {
  const _Eyebrow({
    required this.label,
    this.alert,
    this.alertLabel,
    this.trailing,
  });

  final String label;
  final DueState? alert;
  final String? alertLabel;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final warning = switch (alert) {
      DueState.soon || DueState.overdue || DueState.late => alertLabel,
      _ => null,
    };

    return LayoutBuilder(
      builder: (context, c) => Row(
        children: [
          // Taking the rest of the line, so a badge after it sits at the
          // row's right edge, over the times.
          Expanded(
            child: Semantics(
              label: warning == null ? label : '$label. $warning',
              excludeSemantics: true,
              child: Text(
                // Spelt out in capitals rather than by a text transform, so
                // the label is the same everywhere it is measured.
                label.toUpperCase(),
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 1.1,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
          if (trailing case final t?) ...[
            const SizedBox(width: 8),
            _LineEnd(width: c.maxWidth, child: t),
          ],
        ],
      ),
    );
  }
}

/// What happened on the left, when on the right: [headline] level with
/// [ago], [detail] level with [clock].
///
/// The time column takes what it needs and the headline the rest, wrapping
/// if it has to — neither is ever cut short. When the times would take more
/// than [_maxTimeShare] of the width, as at a large text size on a phone,
/// they move onto a line of their own under the detail instead of
/// squeezing what happened into a sliver.
class _Reading extends StatelessWidget {
  const _Reading({
    required this.headline,
    this.detail,
    this.tally,
    this.ago,
    this.clock,
  });

  final String headline;
  final String? detail;
  final Widget? tally;
  final String? ago;
  final String? clock;

  static const _maxTimeShare = 0.5;

  /// The widest elapsed time a row commonly shows: hours run to one digit
  /// between feeds, and figures are tabular, so any such time is this wide.
  static const _widestAgo = '9h 59m ago';
  static const _gap = 12.0;

  static double _widthOf(String text, TextStyle? style, TextScaler scaler) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final strong = theme.textTheme.titleMedium?.copyWith(
      fontWeight: FontWeight.w600,
    );
    // Tabular figures, so "2h 15m" and "11:55" line up digit for digit with
    // the rows above and below.
    final agoStyle = strong?.copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final clockStyle = theme.textTheme.bodyMedium?.copyWith(
      color: muted,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final detailStyle = theme.textTheme.bodyMedium?.copyWith(color: muted);
    final extra = detail;
    final hasDetail = extra != null && extra.isNotEmpty;

    final head = Text(headline, style: strong);
    final more = hasDetail
        ? Text(
            extra,
            style: detailStyle,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          )
        : null;

    final ago = this.ago;
    final clock = this.clock;
    if (ago == null || clock == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [head, ?tally, ?more],
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final scaler = MediaQuery.textScalerOf(context);
        // Measured against the widest elapsed time a row usually shows as
        // well as its own, so every row on the card makes the same choice:
        // decided by each row's own "4h ago" or "2h 20m ago", the card
        // came out half in columns and half stacked.
        final timeWidth = [
          _widthOf(_widestAgo, agoStyle, scaler),
          _widthOf(ago, agoStyle, scaler),
          _widthOf(clock, clockStyle, scaler),
        ].reduce((a, b) => a > b ? a : b);

        if (timeWidth + _gap > constraints.maxWidth * _maxTimeShare) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              head,
              ?tally,
              ?more,
              Text('$ago · $clock', style: clockStyle),
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [head, ?tally, ?more],
              ),
            ),
            const SizedBox(width: _gap),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(ago, style: agoStyle),
                Text(clock, style: clockStyle),
              ],
            ),
          ],
        );
      },
    );
  }
}

/// Today's diapers in one short line — "■ 3 wet  ■ 2 dirty" — each square
/// in the colour the Insights day view gives it.
///
/// A wet-and-dirty change counts in both, which is how the question is
/// asked ("how many wet, how many dirty?") and keeps the line to two
/// counts: a third, for "both", did not fit beside the clock time on a
/// phone and pushed the row a line taller. Insights still splits them.
///
/// Both always, a nought included — "0 dirty" late in the day is the one
/// count anyone is looking for.
/// Today's diaper changes, by what was in them, as of [now].
DiaperMix watchTodaysDiaperMix(WidgetRef ref, DateTime now) => diaperMix([
  for (final d in ref.watch(recentDiapersProvider).value ?? const [])
    if (TimelineFormat.isSameDay(d.time, now)) d,
]);

/// Today's wet and dirty counts on one line — "■ 3 wet   ■ 2 dirty" — on
/// Home's diaper row and the nursery's diaper card.
class DiaperTally extends StatelessWidget {
  const DiaperTally({super.key, required this.mix, this.style});

  final DiaperMix mix;

  /// The line's text style; Home's muted body text when null. The squares
  /// are sized from it, so they keep step with the nursery's larger text.
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colours = DayColours.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final style =
        this.style ?? theme.textTheme.bodyMedium?.copyWith(color: muted);
    // 9pt beside 14pt text, as Home has it, and scaled with the text: a
    // WidgetSpan's child is not, so at a large text size a fixed square
    // shrank beside the numbers.
    final square = MediaQuery.textScalerOf(
      context,
    ).scale((style?.fontSize ?? 14) * 9 / 14);
    final parts = [
      (count: mix.wet + mix.both, label: 'wet', colour: colours.wet),
      (count: mix.withPoop, label: 'dirty', colour: colours.diaper),
    ];

    return Semantics(
      label:
          'Today: ${[for (final p in parts) '${p.count} ${p.label}'].join(', ')}',
      excludeSemantics: true,
      // One run of text rather than a row of pieces, so at a large text
      // size it wraps like any other line instead of overflowing.
      child: Text.rich(
        TextSpan(
          style: style,
          children: [
            for (final (i, p) in parts.indexed) ...[
              if (i > 0) const TextSpan(text: '   '),
              WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                child: Container(
                  width: square,
                  height: square,
                  decoration: BoxDecoration(
                    // A nought's square is left empty, like the count beside
                    // it is: there is nothing of that colour today.
                    color: p.count == 0
                        ? theme.colorScheme.surfaceContainerHighest
                        : p.colour,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              TextSpan(text: '\u00a0${p.count}\u00a0${p.label}'),
            ],
          ],
        ),
      ),
    );
  }
}

/// How much today, on a row's line beside the clock time: "Today: 540 ml".
///
/// The feed and pump rows' counterpart to [DiaperTally]. It is what the
/// "Today" line under the card used to say, moved onto the rows it is
/// about, where it costs no height of its own. One run of text, so at a
/// large text size it wraps like any other line.
class TodayTotal extends StatelessWidget {
  const TodayTotal({super.key, required this.parts});

  /// What there was today, each already worded: "540 ml bottle".
  final List<String> parts;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Text.rich(
      TextSpan(
        style: theme.textTheme.bodyMedium?.copyWith(color: muted),
        children: [
          TextSpan(
            text: 'Today: ',
            style: TextStyle(color: theme.colorScheme.primary),
          ),
          // Each figure held together and the dot held to the one before it,
          // so a wrap falls after a dot, or before a figure's ounces: never
          // inside "(8.1 fl oz)", and never before a dot, where the next line
          // would open "· 49 min breast" as a fragment (#80).
          TextSpan(
            text: [
              for (final p in parts)
                p.replaceAll(' ', '\u00a0').replaceAll('\u00a0(', ' ('),
            ].join('\u00a0· '),
          ),
        ],
      ),
    );
  }
}

/// Which of today's [events] [last] is, counting from one: 3 for the third
/// feed of the day. Only those [same] keeps are counted, when it is given.
///
/// Null when [last] is not from today: a number on last night's feed would
/// be counting a day that is over.
int? numberToday<T>(
  List<T> events,
  T last,
  DateTime Function(T) timeOf,
  DateTime now, {
  bool Function(T)? same,
}) {
  final at = timeOf(last);
  if (!TimelineFormat.isSameDay(at, now)) return null;
  return events
      .where(
        (e) =>
            (same == null || same(e)) &&
            TimelineFormat.isSameDay(timeOf(e), now) &&
            !timeOf(e).isAfter(at),
      )
      .length;
}

/// "Feed #3", or just [label] without a number. Held together, so the
/// number never wraps away from what it counts.
String numberedLabel(String label, int? n) =>
    n == null ? label : '$label\u00a0#$n';

/// Opens the feed sheet the way this household has asked for it: straight
/// to a bottle when that shortcut is on, otherwise asking what kind.
///
/// Shared by the feeding row's icon and the app's "Log feed" launch
/// shortcut, which are the same intent arriving two ways and would be a bug
/// apart.
void logFeed(BuildContext context, WidgetRef ref) {
  final activeNursing = ref.read(nursingTimerProvider) != null;
  showFeedingQuickLog(
    context,
    type: activeNursing
        ? FeedingType.breast
        : ref.read(bottleShortcutProvider)
        ? FeedingType.bottle
        : null,
  );
}

/// The sleep row's one-tap start or stop, only as wide as its words, as the
/// fridge row's up-next button is.
class _SleepButton extends StatelessWidget {
  const _SleepButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    // Pill-sized, to sit on the label's line: 32 high, as tall as that line
    // can take without pushing the reading far down. Not the padded 48 of a
    // full button, which is what the line under the reading cost.
    return FilledButton.tonalIcon(
      style: FilledButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        minimumSize: const Size(0, 32),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.compact,
        textStyle: Theme.of(
          context,
        ).textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w600),
      ),
      onPressed: onPressed,
      icon: Icon(icon, size: 16),
      label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
    );
  }
}

/// [child] at the end of a line, allowed most of it but not all: a pill
/// on a row's label line, which at a large text size on a small phone
/// would otherwise run past the edge rather than shorten its words.
class _LineEnd extends StatelessWidget {
  const _LineEnd({required this.width, required this.child});

  /// The whole line's width.
  final double width;
  final Widget child;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: BoxConstraints(maxWidth: width * 0.7),
    child: child,
  );
}

/// A row's icon as its log button: the same picture, filled and pressable,
/// with a small plus on it so it reads as "add one" and not as decoration.
///
/// The full 48pt touch target, a little bigger than the plain icon it
/// replaces, so a thumb finds it without aiming.
class _LogIcon extends StatelessWidget {
  const _LogIcon({
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: 48,
      height: 48,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: IconButton.filledTonal(
              tooltip: label,
              onPressed: onPressed,
              style: IconButton.styleFrom(
                padding: EdgeInsets.zero,
                minimumSize: const Size(48, 48),
                backgroundColor: scheme.primaryContainer,
                foregroundColor: scheme.onPrimaryContainer,
              ),
              icon: Icon(icon),
            ),
          ),
          Positioned(
            right: -2,
            bottom: -2,
            child: IgnorePointer(
              child: Container(
                width: 20,
                height: 20,
                decoration: BoxDecoration(
                  color: scheme.primary,
                  shape: BoxShape.circle,
                  // Cut out against what the icon sits on — the card, or
                  // the row's tint — not the page behind the card (#45).
                  border: Border.all(
                    color: AlertRowMark.groundOf(context),
                    width: 2,
                  ),
                ),
                child: Icon(Icons.add, size: 14, color: scheme.onPrimary),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Home as tiles (see [HomeStyle.tiles]): a card for each row, two to a
/// line where they fit, each with its countdown where it has one.
///
/// Drawn from the very rows the list draws, so the readings, the colours
/// and the log buttons are the same ones; only the layout differs.
class _HomeTiles extends StatelessWidget {
  const _HomeTiles({
    required this.rows,
    required this.tint,
    required this.markFor,
    required this.now,
  });

  final List<Widget> rows;
  final Color? Function(Widget) tint;
  final DueState? Function(Widget) markFor;
  final DateTime now;

  static const double gap = 12;

  @override
  Widget build(BuildContext context) {
    Widget tileFor(Widget row) {
      if (row is! _StatusRow) return row;
      return AlertRowMark(
        state: markFor(row),
        ground: tint(row),
        child: _StatusTile(row: row, colour: tint(row)),
      );
    }

    bool wide(Widget row) => row is! _StatusRow;

    // Two to a line, in the rows' order; a wide one takes a line of its own.
    // One to a line where two would be too narrow for their text: a small
    // phone, or a large text size.
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final width = MediaQuery.sizeOf(context).width.clamp(0.0, 600.0) - 32;
    final twoUp = (width - gap) / 2 >= 150 * scale;
    final lines = <Widget>[];
    Widget? waiting;
    // A tile left on its own keeps its half, so the grid stays a grid.
    void flush() {
      if (waiting case final w?) {
        lines.add(
          Row(
            children: [
              Expanded(child: w),
              const SizedBox(width: gap),
              const Spacer(),
            ],
          ),
        );
      }
      waiting = null;
    }

    for (final row in rows) {
      final tile = tileFor(row);
      if (!twoUp || wide(row)) {
        flush();
        lines.add(tile);
      } else if (waiting case final first?) {
        lines.add(
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: first),
                const SizedBox(width: gap),
                Expanded(child: tile),
              ],
            ),
          ),
        );
        waiting = null;
      } else {
        waiting = tile;
      }
    }
    flush();

    return Padding(
      key: const ValueKey('home-tiles'),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < lines.length; i++) ...[
            if (i > 0) const SizedBox(height: gap),
            lines[i],
          ],
        ],
      ),
    );
  }
}

/// One of Home's rows as a card: its icon, the way to log another at the
/// top right, what it is, the latest reading and when.
class _StatusTile extends StatelessWidget {
  const _StatusTile({required this.row, this.colour});

  final _StatusRow row;

  /// Its due colour, or null to sit plain.
  final Color? colour;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = scheme.onSurfaceVariant;
    final log = row._onLogPressed;
    final at = row.when;
    final chips = row.chips;

    final top = Row(
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: scheme.primaryContainer,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(row.icon, color: scheme.onPrimaryContainer, size: 22),
        ),
        const SizedBox(width: 8),
        // The row's own way in (the fridge's Open, a running timer) where
        // it has one, else the plus to log another. Scaled down rather than
        // squeezed when the text is large.
        if (row.badge case final b?)
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              // Its own node: joined to the card's, a screen reader heard
              // the two as one button and could only press one of them.
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Semantics(container: true, child: b),
              ),
            ),
          )
        else ...[
          const Spacer(),
          if (log != null)
            IconButton(
              tooltip: row.logLabel ?? 'Log',
              onPressed: log,
              icon: const Icon(Icons.add),
            ),
        ],
      ],
    );

    // With a plus on it, the plus is the button, and the card around it only a
    // bigger target for a finger: a second stop that does the same thing would
    // be in the way of a keyboard or a screen reader. With a button of its own
    // there instead, the card is the one way to log, so it says so.
    final cardLogs = row.badge != null && log != null;

    return Card(
      margin: EdgeInsets.zero,
      color: colour,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Semantics(
        button: cardLogs ? true : null,
        hint: cardLogs ? row.logLabel ?? 'Log' : null,
        child: InkWell(
          onTap: log,
          excludeFromSemantics: !cardLogs,
          canRequestFocus: cardLogs,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 8, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                top,
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        row.label,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        row.headline,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: row.empty ? muted : null,
                        ),
                      ),
                      if (at != null)
                        Text(
                          '${FeedingFormat.shortAgo(at, now: row.now)}'
                          ' · ${FeedingFormat.clockStamp(context, at, now: row.now)}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: muted,
                          ),
                        ),
                      // The fridge's bottles, under its reading rather than
                      // beside it, where a half-width card has room.
                      if (row.picture case final p?) ...[
                        const SizedBox(height: 6),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: FittedBox(fit: BoxFit.scaleDown, child: p),
                        ),
                      ],
                      // The diaper's counts, but not the feed's or the pump's
                      // "Today:" total: on a card that size it crowded out
                      // the countdown, and the list and Insights still say it.
                      if (row.tally case final t? when t is! TodayTotal) ...[
                        const SizedBox(height: 4),
                        t,
                      ],
                      for (final c in chips) ...[const SizedBox(height: 6), c],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
