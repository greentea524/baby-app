import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/app_info.dart';
import '../../core/format/unit_system.dart';
import '../../core/format/volume_format.dart';
import '../../data/models/baby.dart';
import '../../data/models/feeding_event.dart';
import '../../data/repositories/repository_providers.dart';
import '../common/session_timer.dart';
import '../diaper/diaper_due.dart';
import '../diaper/diaper_format.dart';
import '../diaper/diaper_quick_log.dart';
import '../feeding/feeding_format.dart';
import '../feeding/feeding_quick_log.dart';
import '../feeding/nursing_timer.dart';
import '../../data/models/fridge_bottle.dart';
import '../fridge/finish_bottle.dart';
import '../fridge/fridge_button.dart';
import '../medication/medicine_sheet.dart';
import '../pumping/pump_schedule.dart';
import '../pumping/pump_timer.dart';
import '../pumping/pumping_format.dart';
import '../pumping/pumping_quick_log.dart';
import '../reminders/feed_prediction.dart';
import '../sleep/feed_hold.dart';
import '../sleep/sleep_format.dart';
import '../sleep/sleep_quick_log.dart';
import '../reminders/reminder_providers.dart';
import '../timeline/timeline_format.dart';
import 'baby_age.dart';
import 'home_prefs.dart';
import 'home_status_card.dart';
import '../away/auto_feed.dart';
import '../away/drop_off.dart';

/// The app for a tablet propped on a shelf (#29).
///
/// Not Home scaled up — a different decision about how much belongs on
/// screen. Everything here can be read from across a room and tapped while
/// holding a baby, which means a couple of readouts, three buttons, and
/// nothing else: no lists, no charts, no navigation bar.
///
/// Two readouts for most households. A third appears for those who pump,
/// on the same terms Home's row uses — pumping switched on, and a session
/// logged — so nobody who does not pump pays a card for it.
///
/// The text is scaled inside this screen rather than app-wide, because the
/// screens that live in the full app want density. Insights charts and the
/// timeline list both read worse enlarged.
class NurseryScreen extends ConsumerStatefulWidget {
  const NurseryScreen({super.key, this.now});

  /// A fixed clock, for tests. When given, the screen does not tick — a live
  /// timer in a widget test is a pending-timer failure at teardown.
  final DateTime? now;

  /// How much larger than usual this screen reads.
  static const textBoost = 1.35;

  /// The ceiling the boost is applied under.
  ///
  /// It multiplies with the reader's own accessibility setting, so someone
  /// already at 150% would land near 210% and lose the layout entirely. The
  /// boost is a floor to reach, not a factor to stack.
  static const maxTextScale = 1.6;

  /// How often the screen catches up with the clock.
  ///
  /// This mode is left running on a shelf, so nothing else ever rebuilds it.
  /// Without a tick the elapsed times froze at whatever they said when the
  /// mode was entered — on the one screen whose whole content is how long it
  /// has been. Short enough that the displayed minute is never far wrong.
  static const tick = Duration(seconds: 15);

  @override
  ConsumerState<NurseryScreen> createState() => _NurseryScreenState();
}

class _NurseryScreenState extends ConsumerState<NurseryScreen> {
  Timer? _ticker;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    if (widget.now != null) return;
    _ticker = Timer.periodic(
      NurseryScreen.tick,
      (_) => setState(() => _now = DateTime.now()),
    );
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final clock = widget.now ?? _now;
    final baby = ref.watch(currentBabyProvider);
    final scaler = MediaQuery.textScalerOf(context);

    // Whichever is larger, capped: a reader who has already asked for big
    // text keeps it, and nobody is scaled past what the layout survives.
    final boosted = TextScaler.linear(
      scaler.scale(1) < NurseryScreen.textBoost
          ? NurseryScreen.textBoost
          : (scaler.scale(1) > NurseryScreen.maxTextScale
                ? NurseryScreen.maxTextScale
                : scaler.scale(1)),
    );

    return MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: boosted),
      child: Scaffold(
        body: SafeArea(
          child: Padding(
            // Less of a margin where there is no height to spare.
            padding: EdgeInsets.all(_short(context) ? 12 : 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // On a phone on its side the header sits over the clock's
                // own half of the screen instead: see below.
                if (!_short(context)) ...[
                  _Header(baby: baby, now: widget.now),
                  const SizedBox(height: 12),
                ],
                // While the baby is away, with the pick-up: whoever is at
                // the tablet sees it as well.
                const AwayBanner(margin: EdgeInsets.only(bottom: 12)),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      // How many cards there will be has to be known before
                      // any of them is built: it decides how wide a column
                      // each one gets, and that decides which shape the card
                      // takes. Cheap to ask — these are the same providers
                      // the pump card reads.
                      final pumping =
                          ref.watch(showPumpingActionProvider) &&
                          (ref.watch(lastPumpingProvider) != null ||
                              ref.watch(pumpTimerProvider) != null);
                      // A phone on its side: the clock has the left of the
                      // screen and the cards stand in a column on the right.
                      final short = _short(context);
                      final across = short
                          ? 1
                          : _across(constraints, pumping ? 3 : 2);
                      final compact =
                          short ||
                          _cardWidth(constraints, across) < _compactCardWidth;
                      // A phone upright: one card to a row, and four buttons
                      // would not fit across.
                      final narrow = constraints.maxWidth < _narrowWidth;
                      // Beside or under a clock this size the cards cannot
                      // be full height, so each gives up a line and its
                      // reading a size: in the column beside the clock, and
                      // three down a phone.
                      final dense = short || (across == 1 && pumping);
                      final tight = dense;
                      // Three in the column beside the clock leave no room
                      // for the countdowns; the cards' colour still warns.
                      final footers = !(short && pumping);

                      final lastFed = ref.watch(lastMilkFeedProvider);
                      final due = ref.watch(nextFeedDueProvider);
                      final away = ref.watch(activeStayProvider);
                      final nursing = ref.watch(nursingTimerProvider);
                      final rawDue = due == null
                          ? null
                          : feedDueState(
                              due,
                              now: clock,
                              within: ref
                                  .watch(reminderSettingsProvider)
                                  .headsUp,
                            );
                      // Waiting for the baby to wake, where the household
                      // asked for that: as on Home.
                      final asleep = ref.watch(showSleepProvider)
                          ? ref.watch(activeSleepProvider)
                          : null;
                      final hold = ref.watch(holdFeedWhileAsleepProvider);
                      final held =
                          rawDue != null &&
                          feedHeldForSleep(
                            rawDue,
                            asleep,
                            hold: hold,
                            now: clock,
                          );
                      final dueState = rawDue == null
                          ? null
                          : feedStateWhileAway(
                              feedStateWhileAsleep(
                                rawDue,
                                asleep,
                                hold: hold,
                                now: clock,
                              ),
                              away,
                            );
                      // One size for every card's reading, the largest the
                      // longest of them fits. Each used to shrink on its own
                      // to fit its card, so "45 min ago" stood a size larger
                      // than the "2 hr 20 min ago" beside it.
                      final headline = _sharedHeadline(
                        context,
                        dense: dense,
                        width: _contentWidth(
                          short
                              ? (constraints.maxWidth - 16) * 2 / 5
                              : _cardWidth(constraints, across),
                          compact: compact,
                          tight: tight,
                        ),
                        readings: [
                          ?lastFed?.startTime,
                          ?ref.watch(lastDiaperProvider)?.time,
                          if (pumping) ?ref.watch(lastPumpingProvider)?.time,
                        ].map((t) => FeedingFormat.timeAgo(t, now: clock)),
                      );
                      final fed = _Readout(
                        compact: compact,
                        headlineSize: headline,
                        dense: dense,
                        tight: tight,
                        icon: Icons.local_drink_outlined,
                        // Which of today's feeds it was, as on Home.
                        label: lastFed == null
                            ? 'Last fed'
                            : numberedLabel(
                                'Last fed',
                                numberToday(
                                  ref.watch(recentFeedingsProvider).value ??
                                      const [],
                                  lastFed,
                                  (e) => e.startTime,
                                  clock,
                                  same: (e) => e.type != FeedingType.solids,
                                ),
                              ),
                        event: lastFed,
                        timeOf: (e) => e.startTime,
                        now: clock,
                        // How much, not just how long ago. Home has carried
                        // it all along; standing at the cot is exactly where
                        // the question gets asked.
                        detail: lastFed == null
                            ? null
                            : FeedingFormat.measure(
                                lastFed,
                                ref.watch(unitSystemProvider),
                              ),
                        // Inside the card it belongs to. Loose underneath, it
                        // was a chip floating between two cards with nothing
                        // saying which one it was about — and it is about
                        // this one: when they last ate, when they next need
                        // to, one thing to read.
                        footer: _combineFooter(
                          nursing == null
                              ? null
                              : ActiveTimerPill(
                                  key: const ValueKey('nursery-nursing-timer'),
                                  verb: 'Nursing',
                                  timer: nursing.session,
                                  now: clock,
                                  onPressed: () => showFeedingQuickLog(
                                    context,
                                    type: FeedingType.breast,
                                  ),
                                ),
                          !footers
                              ? null
                              : _nextFeed(
                                  context,
                                  clock,
                                  due,
                                  dueState,
                                  feedRemaining(
                                    due: due,
                                    interval: Duration(
                                      minutes: ref
                                          .watch(reminderSettingsProvider)
                                          .intervalMinutes,
                                    ),
                                    now: clock,
                                  ),
                                  dueSoonShare(
                                    headsUp: ref
                                        .watch(reminderSettingsProvider)
                                        .headsUp,
                                    interval: Duration(
                                      minutes: ref
                                          .watch(reminderSettingsProvider)
                                          .intervalMinutes,
                                    ),
                                  ),
                                  ref,
                                  held: held,
                                ),
                        ),
                        // The same escalation the chip carries, on the whole
                        // card. From a doorway the colour arrives before any
                        // of the words do, which is the point of this screen.
                        dueState: dueState,
                      );
                      final lastChanged = ref.watch(lastDiaperProvider);
                      final changed = _Readout(
                        headlineSize: headline,
                        compact: compact,
                        icon: Icons.baby_changing_station,
                        label: lastChanged == null
                            ? 'Last changed'
                            : numberedLabel(
                                'Last changed',
                                numberToday(
                                  ref.watch(recentDiapersProvider).value ??
                                      const [],
                                  lastChanged,
                                  (e) => e.time,
                                  clock,
                                ),
                              ),
                        dense: dense,
                        tight: tight,
                        event: lastChanged,
                        timeOf: (e) => e.time,
                        now: clock,
                        // So the pair reads as one design. Without it this
                        // card was two lines against the feed card's four,
                        // and side by side at matched heights the emptiness
                        // was the loudest thing on the screen.
                        detail: lastChanged == null
                            ? null
                            : DiaperFormat.summary(lastChanged),
                        // Today's wet and dirty counts, as on Home, where the
                        // feed card has its next-feed chip: "has there been a
                        // dirty one today?" is asked at the cot as often as
                        // "when was the last?". Not before the first change.
                        footer: lastChanged == null || !footers
                            ? null
                            : DiaperTally(
                                mix: watchTodaysDiaperMix(ref, clock),
                                style: Theme.of(context).textTheme.titleMedium
                                    ?.copyWith(
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.onSurfaceVariant,
                                    ),
                              ),
                        // The feed card's escalation, on its own clock: amber
                        // at two hours since the last change, red at three.
                        // Written when the feed card got its colour that this
                        // one had no state of its own — it has one now.
                        dueState: diaperStateWhileAway(
                          diaperDueState(lastChanged?.time, now: clock),
                          away,
                        ),
                      );

                      final readouts = <Widget>[
                        fed,
                        changed,
                        if (pumping)
                          _pumped(
                            context,
                            ref,
                            clock,
                            compact,
                            dense: dense,
                            tight: tight,
                            footer: footers,
                            headlineSize: headline,
                          ),
                      ];
                      final cards = _cards(
                        readouts,
                        across,
                        gap: dense ? 8 : _cardGap,
                      );

                      // Centred in whatever is left, and scrollable if
                      // that is not enough. With the buttons pinned to the
                      // bottom, top-aligned cards leave a hole in the
                      // middle of the screen.
                      final cardArea = LayoutBuilder(
                        builder: (context, space) => SingleChildScrollView(
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              minHeight: space.maxHeight,
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [cards],
                            ),
                          ),
                        ),
                      );
                      final day = Text(
                        TimelineFormat.weekdayDate(clock),
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.labelLarge?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                        maxLines: 1,
                      );
                      final buttons = _LogButtons(
                        now: widget.now,
                        slim: short || narrow,
                        upNextAbove: narrow,
                      );

                      // The clock is what this screen is for from across a
                      // room: a tablet on a shelf, or a phone propped by the
                      // bed, is the nearest clock at 3am. So it is drawn as
                      // large as the screen allows and the cards take what
                      // is left, not the other way round.
                      if (short) {
                        // A bedside clock: the time fills the left of the
                        // screen, under the header, and the readings stand
                        // in a column on the right.
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Expanded(
                                    flex: 3,
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        _Header(baby: baby, now: widget.now),
                                        Expanded(
                                          child: _BigClock(clock: clock),
                                        ),
                                        day,
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 16),
                                  Expanded(flex: 2, child: cardArea),
                                ],
                              ),
                            ),
                            const SizedBox(height: 8),
                            buttons,
                          ],
                        );
                      }
                      // The cards whole before the clock at full size. The
                      // clock used to take its share first, and on an iPad
                      // on its side in a browser — whose bars take a slice
                      // of the height — the cards were left too little and
                      // lost their countdowns and bars off the bottom.
                      return CustomMultiChildLayout(
                        delegate: _TallLayout(
                          clockCap: _clockHeight(constraints),
                          gapAboveButtons: narrow ? 12 : 16,
                        ),
                        children: [
                          LayoutId(
                            id: _TallSlot.clock,
                            child: _BigClock(clock: clock),
                          ),
                          LayoutId(id: _TallSlot.day, child: day),
                          LayoutId(
                            id: _TallSlot.cards,
                            // Scrolls only if even a small clock leaves
                            // too little: very large text on a small
                            // screen.
                            child: SingleChildScrollView(child: cards),
                          ),
                          LayoutId(id: _TallSlot.buttons, child: buttons),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// The pump card.
  ///
  /// Built only when the caller has established there is one to build — the
  /// same two conditions Home's row applies, pumping switched on and
  /// something logged, asked in the layout above because the count decides
  /// the column width. A nursery screen is the one place an empty card costs
  /// most: there are only two or three things on it, and a permanently blank
  /// third would be a third of the screen saying nothing.
  ///
  /// Carries the cadence countdown when one is set, exactly as the feed card
  /// carries its own. Without a cadence it is a reading and nothing more.
  Widget _pumped(
    BuildContext context,
    WidgetRef ref,
    DateTime clock,
    bool compact, {
    bool dense = false,
    bool tight = false,
    bool footer = true,
    double? headlineSize,
  }) {
    final last = ref.watch(lastPumpingProvider);
    final due = ref.watch(nextPumpDueProvider);
    final pumpTimer = ref.watch(pumpTimerProvider);
    final state = due == null
        ? null
        : feedDueState(
            due,
            now: clock,
            within: ref.watch(reminderSettingsProvider).headsUp,
          );

    return _Readout(
      compact: compact,
      dense: dense,
      tight: tight,
      headlineSize: headlineSize,
      icon: PumpingFormat.icon,
      label: last == null
          ? 'Last pumped'
          : numberedLabel(
              'Last pumped',
              numberToday(
                ref.watch(recentPumpingProvider).value ?? const [],
                last,
                (e) => e.time,
                clock,
              ),
            ),
      event: last,
      timeOf: (e) => e.time,
      now: clock,
      // The measure, not the full detail: notes are sentences, and this line
      // is read from a doorway.
      detail: last == null
          ? null
          : PumpingFormat.measure(last, ref.watch(unitSystemProvider)),
      footer: _combineFooter(
        pumpTimer == null
            ? null
            : ActiveTimerPill(
                key: const ValueKey('nursery-pump-timer'),
                verb: 'Pumping',
                timer: pumpTimer,
                now: clock,
                onPressed: () => showPumpingQuickLog(context),
              ),
        footer ? _nextPump(context, clock, due, state, ref) : null,
      ),
      dueState: state,
    );
  }

  Widget? _combineFooter(Widget? a, Widget? b) => switch ((a, b)) {
    (null, null) => null,
    (final only?, null) || (null, final only?) => only,
    (final first?, final second?) => Wrap(
      spacing: 8,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [first, second],
    ),
  };

  /// The pump countdown, worded like the feed one and flipped the same way.
  Widget? _nextPump(
    BuildContext context,
    DateTime clock,
    DateTime? due,
    DueState? state,
    WidgetRef ref,
  ) {
    if (due == null || state == null) return null;
    final at = TimeOfDay.fromDateTime(due).format(context);
    return DueChip(
      state: state,
      remaining: feedRemaining(
        due: due,
        interval: Duration(minutes: ref.watch(pumpIntervalProvider)),
        now: clock,
      ),
      soonFrom: dueSoonShare(
        headsUp: ref.watch(reminderSettingsProvider).headsUp,
        interval: Duration(minutes: ref.watch(pumpIntervalProvider)),
      ),
      overdueFrom: dueOverdueShare(
        interval: Duration(minutes: ref.watch(pumpIntervalProvider)),
      ),
      lateFrom: dueLateShare(
        interval: Duration(minutes: ref.watch(pumpIntervalProvider)),
      ),
      text: state.isPast
          ? dueLine('Pump', countdownLabel(due, now: clock), 'due $at')
          : dueLine('Next pump', countdownLabel(due, now: clock), at),
    );
  }

  /// The readouts laid out [across] to a row.
  ///
  /// Rows of that many, stacked. Three cards on a tablet is one row; on a
  /// phone held upright it is three rows, which is the same widget either
  /// way.
  Widget _cards(List<Widget> readouts, int across, {double gap = _cardGap}) {
    if (across == 1) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < readouts.length; i++) ...[
            if (i > 0) SizedBox(height: gap),
            readouts[i],
          ],
        ],
      );
    }

    final rows = <Widget>[];
    for (var i = 0; i < readouts.length; i += across) {
      final row = readouts.sublist(
        i,
        i + across > readouts.length ? readouts.length : i + across,
      );
      rows.add(
        // IntrinsicHeight so a row matches the taller of its cards.
        // Stretching instead asks for infinite height inside the scroll view
        // below, which is an assertion rather than a layout.
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var j = 0; j < row.length; j++) ...[
                if (j > 0) const SizedBox(width: _cardGap),
                Expanded(child: row[j]),
              ],
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < rows.length; i++) ...[
          if (i > 0) const SizedBox(height: _cardGap),
          rows[i],
        ],
      ],
    );
  }

  /// The one thing on this screen you can act on, so it stays.
  Widget? _nextFeed(
    BuildContext context,
    DateTime clock,
    DateTime? due,
    DueState? state,
    double? remaining,
    double? soonFrom,
    WidgetRef ref, {
    bool held = false,
  }) {
    if (due == null || state == null) return null;
    final at = TimeOfDay.fromDateTime(due).format(context);
    final interval = Duration(
      minutes: ref.watch(reminderSettingsProvider).intervalMinutes,
    );
    return DueChip(
      state: state,
      remaining: remaining,
      soonFrom: soonFrom,
      overdueFrom: dueOverdueShare(interval: interval),
      lateFrom: dueLateShare(interval: interval),
      text: held
          ? dueLine('Feed', 'when they wake', 'due $at')
          : state.isPast
          ? dueLine('Feed', countdownLabel(due, now: clock), 'due $at')
          : ref.watch(activeStayProvider)?.autoFeed ?? false
          ? autoFeedLine(due, clock, at)
          : dueLine('Next feed', countdownLabel(due, now: clock), at),
    );
  }
}

class _Header extends ConsumerWidget {
  const _Header({required this.baby, required this.now});

  final Baby? baby;

  /// The screen's clock, when fixed for a test; null for the live one.
  final DateTime? now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                baby?.name ?? appName,
                style: theme.textTheme.titleLarge,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              if (baby != null)
                Text(
                  babyAgeLabel(baby!.birthDate),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
        ),
        // Medicine has no card here — it is not a clock to read from the
        // doorway the way feeds are — but "can I give this yet?" gets asked
        // at the cot all the same. One tap answers it.
        // The way into the fridge, as Home has. In the header rather than on
        // the pump card's title line, where it cut "Last pumped" short and
        // stood that card's reading lower than its neighbours'.
        if (ref.watch(showFridgeProvider)) ...[
          const FridgeButton(),
          const SizedBox(width: 8),
        ],
        MedicineButton(now: now),
        const SizedBox(width: 8),
        // The only way out. The navigation bar is hidden in this mode, so
        // without this the device is stuck here and Settings is unreachable.
        IconButton(
          icon: const Icon(Icons.close_fullscreen),
          tooltip: 'Leave nursery mode',
          onPressed: () => ref
              .read(displayModeProvider.notifier)
              .setMode(DisplayMode.normal),
        ),
      ],
    );
  }
}

/// Whether the screen is short: a phone on its side. The clock takes the
/// left of it and the cards the right, and the buttons slim to a line.
bool _short(BuildContext context) =>
    MediaQuery.sizeOf(context).height < _shortHeight;

/// Under this tall, the screen is [_short]. A phone on its side is 390 to
/// 430; the smallest tablet on its side is 744.
const double _shortHeight = 520;

/// Under this wide, the buttons cannot sit four across and the bottle up
/// next takes a row of its own: a phone upright.
const double _narrowWidth = 480;

/// The width a card's reading has: the card's, less its padding and, in the
/// roomy shape, the icon beside it.
double _contentWidth(
  double cardWidth, {
  required bool compact,
  required bool tight,
}) => cardWidth - 2 * (tight ? 10 : 18) - (compact ? 0 : 26 + 2 * 12 + 14);

/// The font size every card's reading is drawn at: its style's own, or less
/// if the widest of [readings] would not fit [width] at that. Null for the
/// style's own size.
double? _sharedHeadline(
  BuildContext context, {
  required bool dense,
  required double width,
  required Iterable<String> readings,
}) {
  final theme = Theme.of(context);
  final style =
      (dense ? theme.textTheme.headlineSmall : theme.textTheme.displaySmall)
          ?.copyWith(fontWeight: FontWeight.w600);
  final size = style?.fontSize;
  if (size == null || width <= 0) return null;
  final scaler = MediaQuery.textScalerOf(context);
  var widest = 0.0;
  for (final text in readings) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    if (painter.width > widest) widest = painter.width;
    painter.dispose();
  }
  if (widest <= width) return null;
  return size * width / widest;
}

enum _TallSlot { clock, day, cards, buttons }

/// The clock over the cards over the buttons, on any screen but a phone on
/// its side.
///
/// The buttons and the date are laid out first, then the cards at their
/// own height, and the clock gets what is left — up to [clockCap], its
/// size when nothing else is short of room, and never under
/// [_minClock]. Any height still over is split above and below the cards,
/// so they sit centred between the date and the buttons.
class _TallLayout extends MultiChildLayoutDelegate {
  _TallLayout({required this.clockCap, required this.gapAboveButtons});

  final double clockCap;
  final double gapAboveButtons;

  static const double _gapUnderDay = 8;

  @override
  void performLayout(Size size) {
    final w = size.width;
    BoxConstraints across({double max = double.infinity}) =>
        BoxConstraints(minWidth: w, maxWidth: w, maxHeight: max);

    final buttons = layoutChild(_TallSlot.buttons, across(max: size.height));
    final day = layoutChild(_TallSlot.day, across(max: size.height));
    final fixed = buttons.height + gapAboveButtons + day.height + _gapUnderDay;
    final forCards = size.height - fixed - _minClock;
    final cards = layoutChild(
      _TallSlot.cards,
      across(max: forCards < 0 ? 0 : forCards),
    );
    final left = size.height - fixed - cards.height;
    final clock = left < clockCap
        ? (left < _minClock ? _minClock : left)
        : clockCap;
    layoutChild(
      _TallSlot.clock,
      BoxConstraints.tightFor(width: w, height: clock),
    );

    final slack = left - clock;
    positionChild(_TallSlot.clock, Offset.zero);
    positionChild(_TallSlot.day, Offset(0, clock));
    positionChild(
      _TallSlot.cards,
      Offset(
        0,
        clock + day.height + _gapUnderDay + (slack > 0 ? slack / 2 : 0),
      ),
    );
    positionChild(_TallSlot.buttons, Offset(0, size.height - buttons.height));
  }

  @override
  bool shouldRelayout(_TallLayout old) =>
      old.clockCap != clockCap || old.gapAboveButtons != gapAboveButtons;
}

/// The smallest the clock is drawn, where it stops being a clock to read
/// across a room.
const double _minClock = 72;

/// How tall the clock is drawn, given the room under the header.
///
/// As tall as the width lets its digits be, up to a good share of the
/// height: on a phone upright and a tablet upright the width decides, on a
/// tablet on its side the height does. Never under 72, where it stops being
/// a clock to read across a room.
double _clockHeight(BoxConstraints space) {
  final fromHeight = space.maxHeight * 0.42;
  final fromWidth = space.maxWidth * _BigClock.aspect;
  final smaller = fromHeight < fromWidth ? fromHeight : fromWidth;
  return smaller < 72 ? 72 : smaller;
}

/// The time, as large as the box it is given allows.
///
/// The digits are the clock; "AM" or "PM" rides small beside them, since at
/// the digits' size it took a third of the width, and the width is what
/// limits how tall the digits can be on anything held upright.
///
/// Sized against the widest time there is, not the time it is: a clock
/// fitted to its own digits would jump in size at 9:59, when "9:59" becomes
/// "10:00". Figures are tabular for the same reason.
class _BigClock extends StatelessWidget {
  const _BigClock({required this.clock});

  final DateTime clock;

  /// Height over width of the widest time, "00:00 AM": how tall the clock
  /// can be drawn in a given width.
  static const aspect = 0.33;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final said = TimeOfDay.fromDateTime(clock).format(context);
    // "2:00 PM" is digits and a period; "14:00" is digits alone.
    final parts = said.split(RegExp(r'\s+'));
    final digits = parts.firstWhere(
      (p) => p.contains(RegExp(r'\d')),
      orElse: () => said,
    );
    final period = parts.where((p) => p != digits).join(' ');

    Widget face(String time, {Key? key}) => Text.rich(
      key: key,
      TextSpan(
        children: [
          TextSpan(text: time),
          if (period.isNotEmpty)
            TextSpan(
              text: ' $period',
              style: TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.w600,
                color: scheme.onSurfaceVariant,
              ),
            ),
        ],
      ),
      style: TextStyle(
        fontSize: 100,
        height: 1,
        fontWeight: FontWeight.w700,
        color: scheme.onSurface,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
      maxLines: 1,
      // The screen's text boost is for reading, not for this: it is
      // already as large as its box.
      textScaler: TextScaler.noScaling,
    );

    return Semantics(
      label: said,
      excludeSemantics: true,
      child: FittedBox(
        child: Stack(
          alignment: Alignment.center,
          children: [
            // The widest it gets, unseen, so the box never changes size.
            Opacity(
              opacity: 0,
              child: face(digits.length > 4 ? digits : '00:00'),
            ),
            face(digits, key: const ValueKey('nursery-clock')),
          ],
        ),
      ),
    );
  }
}

/// The card's vertical rhythm: related lines close together, the footer
/// clearly apart from them.
///
/// Written down as three constants rather than sprinkled through the build,
/// because the previous values were 4, nothing, nothing and 10 — three lines
/// jammed flush and then a hole, which is what a card with no rhythm looks
/// like.
const double _gapLabel = 6;
const double _gapHeadline = 4;
const double _gapFooter = 14;

/// One "how long ago" card.
///
/// A card rather than bare text: on a screen with only two readings on it,
/// each needs an edge of its own or the pair reads as one paragraph. The
/// icon carries which is which at a glance, so the label does not have to be
/// read from across the room to tell them apart.
class _Readout<T> extends StatelessWidget {
  const _Readout({
    required this.icon,
    required this.label,
    required this.event,
    required this.timeOf,
    required this.now,
    this.compact = false,
    this.dense = false,
    this.tight = false,
    this.detail,
    this.footer,
    this.dueState,
    this.action,
    this.headlineSize,
  });

  /// The reading's size, shared by every card on the screen so they match.
  /// Null for the style's own.
  final double? headlineSize;

  /// One line shorter: the clock time and the measure move up beside the
  /// label, and the reading keeps its size. For three cards down a phone,
  /// which at full height pushed the third off the screen.
  final bool dense;

  /// Less padding and smaller gaps, where height is short.
  final bool tight;

  /// A button at the card's top-right, level with its label, for a card that
  /// leads somewhere — the pump card, into the fridge.
  ///
  /// Up there rather than in the footer, which already holds the countdown:
  /// the footer is what happens next, and a way into another screen is not
  /// that.
  final Widget? action;

  /// Whether the column this card sits in is too narrow to spend 64pt on an
  /// icon beside the text — see [_compactCardWidth].
  ///
  /// Passed in rather than measured with a `LayoutBuilder`, which cannot be
  /// asked for an intrinsic height and so cannot live inside the
  /// [IntrinsicHeight] that squares a row of these up. The layout knows the
  /// column width before it builds the cards; this is that answer handed
  /// down.
  final bool compact;

  final IconData icon;
  final String label;
  final T? event;
  final DateTime Function(T) timeOf;
  final DateTime now;

  /// The measurement that goes with the reading — how much was fed — on its
  /// own line under the clock.
  ///
  /// Not appended to the clock stamp: in US units a volume reads "120 ml
  /// (4.1 fl oz)", and on the end of a line that already ellipsises, the
  /// number would be the first thing to disappear.
  final String? detail;

  /// Sits under the times, inside the card. The next-feed chip belongs to the
  /// feed card rather than floating between the two.
  final Widget? footer;

  /// Colours the card with the reading's due state (upcoming, soon, or overdue).
  ///
  /// Softened once via [dueTint] onto `scheme.surfaceContainerHigh` with
  /// graduated strength per state, so `DueChip` remains distinct on top of it
  /// and `onSurface` text stays legible in both themes.
  final DueState? dueState;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Container(
      padding: EdgeInsets.all(tight ? 10 : 18),
      decoration: BoxDecoration(
        color: dueState == null
            ? scheme.surfaceContainerHigh
            : dueTint(context, dueState!, scheme.surfaceContainerHigh),
        borderRadius: BorderRadius.circular(24),
      ),
      // Narrow, the icon moves onto the label's line and the reading gets
      // the card's full width. It is the headline that has to survive the
      // squeeze — the icon is recognisable at any size, and a number scaled
      // down to fit beside it is the one thing this screen cannot afford.
      child: compact
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (dense && event != null)
                  // Measured, which this shape can be: it is only ever one
                  // to a row, outside the IntrinsicHeight that squares up a
                  // row of cards.
                  LayoutBuilder(
                    builder: (context, c) => Row(
                      children: [
                        _badge(scheme, size: 18, pad: 6),
                        const SizedBox(width: 10),
                        // Its own width, up to most of the line: past that
                        // it is cut short rather than pushing the time off
                        // the card, as it did at a large text size.
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: (c.maxWidth - 38) * 0.6,
                          ),
                          child: _label(theme, scheme),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _stamp(
                            context,
                            theme,
                            scheme,
                            alignment: Alignment.centerRight,
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  Row(
                    children: [
                      _badge(scheme, size: 18, pad: tight ? 6 : 8),
                      const SizedBox(width: 10),
                      Expanded(child: _label(theme, scheme)),
                      // Small where height is short, so the row it shares
                      // with the label is no taller than its neighbours'.
                      if (action case final it?)
                        tight
                            ? SizedBox.square(
                                dimension: 34,
                                child: FittedBox(child: it),
                              )
                            : it,
                    ],
                  ),
                SizedBox(height: tight ? 2 : _gapLabel),
                ..._body(context, theme, scheme),
              ],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _badge(scheme, size: 26, pad: 12),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _label(theme, scheme),
                      const SizedBox(height: _gapLabel),
                      ..._body(context, theme, scheme),
                    ],
                  ),
                ),
                if (action case final it?) ...[const SizedBox(width: 8), it],
              ],
            ),
    );
  }

  Widget _badge(
    ColorScheme scheme, {
    required double size,
    required double pad,
  }) => Container(
    padding: EdgeInsets.all(pad),
    decoration: BoxDecoration(
      color: scheme.primaryContainer,
      shape: BoxShape.circle,
    ),
    child: Icon(icon, size: size, color: scheme.onPrimaryContainer),
  );

  Widget _label(ThemeData theme, ColorScheme scheme) => Text(
    label,
    style: theme.textTheme.labelLarge?.copyWith(color: scheme.onSurfaceVariant),
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
  );

  /// When it was, and the measure that goes with it: "12:59 AM · 120 ml".
  ///
  // One supporting line, not two. As separate lines the
  // clock and the measurement were the same size and only a
  // shade apart, so neither claimed the rank — they read as
  // two labels rather than a fact and its footnote. Together
  // the card is four things: what it is, how long ago, the
  // detail, what happens next.
  //
  // Scaled down rather than clipped, like the headline. In
  // US units a volume reads "150 ml (5.1 fl oz)", which does
  // not fit a phone-width card at the boost this mode
  // applies, and an amount trailing off into an ellipsis is
  // the one thing this line exists to avoid.
  Widget _stamp(
    BuildContext context,
    ThemeData theme,
    ColorScheme scheme, {
    Alignment alignment = Alignment.centerLeft,
  }) {
    final e = event as T;
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: alignment,
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: FeedingFormat.clockStamp(context, timeOf(e), now: now),
            ),
            if (detail case final it?)
              TextSpan(
                text: ' · $it',
                // Carried at full strength: the clock says
                // when, this says what, and what is the part
                // being asked for.
                style: TextStyle(
                  color: scheme.onSurface,
                  fontWeight: FontWeight.w600,
                ),
              ),
          ],
        ),
        style: theme.textTheme.titleMedium?.copyWith(
          color: scheme.onSurfaceVariant,
        ),
        maxLines: 1,
      ),
    );
  }

  /// Everything under the label: the elapsed time, its supporting line, and
  /// the footer. The same in both shapes — only where the icon sits differs.
  List<Widget> _body(
    BuildContext context,
    ThemeData theme,
    ColorScheme scheme,
  ) {
    final e = event;
    return [
      if (e == null)
        Text('Nothing logged yet', style: theme.textTheme.titleLarge)
      else ...[
        // The elapsed time is the headline: from across a room it
        // is the only number that matters.
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            FeedingFormat.timeAgo(timeOf(e), now: now),
            // A size down where the card has given up height to the
            // clock: still the largest thing on it.
            style:
                (dense
                        ? theme.textTheme.headlineSmall
                        : theme.textTheme.displaySmall)
                    ?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurface,
                      fontSize: headlineSize,
                    ),
            maxLines: 1,
          ),
        ),
        if (!dense) ...[
          const SizedBox(height: _gapHeadline),
          _stamp(context, theme, scheme),
        ],
      ],
      if (footer case final it?) ...[
        SizedBox(height: tight ? 6 : _gapFooter),
        Align(alignment: Alignment.centerLeft, child: it),
      ],
    ];
  }
}

/// The gap between cards, horizontally and vertically.
const double _cardGap = 16;

/// The narrowest a card may be and still say what it is from across a room.
///
/// Set by the smallest iPad: 768pt upright leaves 728 for cards, so three of
/// them come to 232 each. That is the case this number exists to admit —
/// every other tablet, in either orientation, has more room than that.
///
/// A phone is the other side of it. Upright at 390pt there are 350 to share,
/// and two columns of 167 would be a pair of slivers, so it keeps stacking.
const double _minCardWidth = 228;

/// Below this, a card turns its icon from a column into a header line.
///
/// The icon beside the text costs 64pt of every card — fine on a card with
/// width to spare, a quarter of one that is three across a tablet, and spent
/// on the one element that stays recognisable at any size. Moving it onto
/// the label's line hands that width back to the reading.
///
/// Set where the roomy shape stops being able to show its headline
/// unscaled, so the two never disagree about which is better: below this a
/// card with the icon beside it would be shrinking the number to fit, and
/// above it both shapes render the same text at the same size and the
/// roomier one wins on looks. A threshold placed lower than this would let a
/// *wider* card show *less* text than a narrower one.
const double _compactCardWidth = 520;

/// What each card gets when [across] of them share the width.
double _cardWidth(BoxConstraints c, int across) =>
    (c.maxWidth - _cardGap * (across - 1)) / across;

/// How many cards sit beside each other rather than stacked.
///
/// As many as fit at [_minCardWidth], never more than there are. Width
/// alone, with no test of orientation: an iPad held upright has the width
/// for three cards and used to stack them anyway, which left the readings
/// in a tall column down the middle of a screen that had room to line them
/// up. The question was always how much width there is, not which way round
/// the device is.
///
/// Measured on the *available* width, after the nursery cap, so it does not
/// depend on the size of the screen behind it.
int _across(BoxConstraints c, int cards) {
  final fits = ((c.maxWidth + _cardGap) / (_minCardWidth + _cardGap)).floor();
  return fits < 1 ? 1 : (fits > cards ? cards : fits);
}

/// Bottle, diaper and pumping — each straight into its sheet with the kind
/// already chosen, so there is no chooser step asking again.
///
/// Breast is deliberately absent: anything this screen does not carry is
/// still a tap away through the full app.
///
/// Pumping follows the same preference the Home button does, so a household
/// that has turned it off does not meet it again here.
class _LogButtons extends ConsumerWidget {
  const _LogButtons({this.now, this.slim = false, this.upNextAbove = false});

  /// A fixed clock, for tests.
  final DateTime? now;

  /// One line each, icon beside label, where height or width is short.
  final bool slim;

  /// The bottle up next on a row of its own over the others: a phone
  /// upright, where four across cut its label to "Up ne…". The rest then go
  /// two rows of two when there are more than three, for the same reason.
  final bool upNextAbove;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The bottle up next, fed in one tap: first, as the one most likely
    // wanted when there is one. In the row on a wide screen, so it costs the
    // cards no height on a phone on its side; over it on a narrow one.
    final next = ref.watch(showFridgeProvider)
        ? upNext(ref.watch(fridgeShelfProvider))
        : null;
    final units = ref.watch(unitSystemProvider);
    final upNextButton = next == null
        ? null
        : _BigButton(
            key: const ValueKey('up-next-finished'),
            slim: slim,
            icon: Icons.check_circle_outline,
            label: 'Up next · ${formatVolume(next.amountMl, units)}',
            onPressed: () =>
                finishBottle(context, ref, next, now ?? DateTime.now()),
          );
    final buttons = [
      if (upNextButton case final it? when !upNextAbove) it,
      _BigButton(
        slim: slim,
        icon: FeedingFormat.typeIcon(FeedingType.bottle),
        label: 'Bottle',
        onPressed: () {
          unawaited(HapticFeedback.selectionClick());
          showFeedingQuickLog(context, type: FeedingType.bottle);
        },
      ),
      _BigButton(
        slim: slim,
        icon: Icons.baby_changing_station,
        label: 'Diaper',
        onPressed: () {
          unawaited(HapticFeedback.selectionClick());
          showDiaperQuickLog(context);
        },
      ),
      if (ref.watch(showPumpingActionProvider))
        _BigButton(
          slim: slim,
          icon: Icons.opacity,
          label: 'Pump',
          onPressed: () {
            unawaited(HapticFeedback.selectionClick());
            showPumpingQuickLog(context);
          },
        ),
      if (ref.watch(showSleepProvider)) _sleepButton(context, ref),
    ];

    Widget rowOf(List<Widget> these) => Row(
      children: [
        for (var i = 0; i < these.length; i++) ...[
          if (i > 0) SizedBox(width: slim ? 8 : 12),
          Expanded(child: these[i]),
        ],
      ],
    );
    // A phone upright fits three across and no more: four cut every label
    // to its first letter. Past three they go two rows, two to a row.
    final Widget row;
    if (upNextAbove && buttons.length > 3) {
      final half = (buttons.length + 1) ~/ 2;
      row = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          rowOf(buttons.sublist(0, half)),
          const SizedBox(height: 8),
          rowOf(buttons.sublist(half)),
        ],
      );
    } else {
      row = rowOf(buttons);
    }
    if (upNextButton == null || !upNextAbove) return row;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [upNextButton, const SizedBox(height: 8), row],
    );
  }

  /// Home's one-tap start and stop, at this screen's size: "Asleep" puts the
  /// baby down, "Woke up" ends it. The word on the button is the state the
  /// tap moves to, so from across the room it also says which one they are
  /// in now.
  ///
  /// A timer left running past the point it looks forgotten opens the sheet
  /// instead, as Home's does, so a stray tap cannot save a twenty-hour nap.
  Widget _sleepButton(BuildContext context, WidgetRef ref) {
    final active = ref.watch(activeSleepProvider);
    final clock = now ?? DateTime.now();
    if (active == null) {
      return _BigButton(
        key: const ValueKey('nursery-sleep-start'),
        slim: slim,
        icon: SleepFormat.icon,
        label: 'Asleep',
        onPressed: () => startSleep(context, ref),
      );
    }
    if (SleepFormat.looksForgotten(active, clock)) {
      return _BigButton(
        key: const ValueKey('nursery-sleep-set-wake'),
        slim: slim,
        icon: Icons.edit_calendar_outlined,
        label: 'Woke up?',
        onPressed: () {
          unawaited(HapticFeedback.selectionClick());
          showSleepSheet(context, existing: active);
        },
      );
    }
    return _BigButton(
      key: const ValueKey('nursery-sleep-end'),
      slim: slim,
      icon: Icons.wb_sunny_outlined,
      label: 'Woke up',
      onPressed: () => endSleep(context, ref, active),
    );
  }
}

class _BigButton extends StatelessWidget {
  const _BigButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.slim = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  /// Icon beside the label on one line, not over it.
  final bool slim;

  @override
  Widget build(BuildContext context) {
    // Size and weight only, with no colour of its own.
    //
    // Passing `textTheme.titleMedium` here carried the theme's colour with
    // it — a near-black `onSurface` — which overrode the button's own
    // foreground and put black text on a filled blue button. Leaving colour
    // null lets it inherit from the button, which is right in both themes and
    // stays right if the button's colours ever change.
    final text = Flexible(
      child: Text(
        label,
        style: TextStyle(
          fontSize: Theme.of(context).textTheme.titleMedium?.fontSize,
          fontWeight: FontWeight.w600,
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );

    // Dark, the deep container colour rather than the bright primary. Four
    // of these are the largest things on the screen, and at full primary
    // they lit a dark room; the container keeps them plainly buttons, in
    // the app's colour, at a fraction of the glow.
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final background = dark ? scheme.primaryContainer : null;
    final foreground = dark ? scheme.onPrimaryContainer : null;

    if (slim) {
      return FilledButton(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: background,
          foregroundColor: foreground,
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [Icon(icon, size: 22), const SizedBox(width: 6), text],
        ),
      );
    }
    return FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: background,
        foregroundColor: foreground,
        padding: const EdgeInsets.symmetric(vertical: 20),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [Icon(icon, size: 30), const SizedBox(height: 6), text],
      ),
    );
  }
}
