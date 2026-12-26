import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/accessibility/page_title.dart';
import '../../core/auth/auth_providers.dart';
import '../../core/launch_action.dart';
import '../../core/router/app_router.dart';
import '../../data/repositories/repository_providers.dart';
import '../activity/activity_filter.dart';
import '../appointments/next_appointment_button.dart';
import '../medication/medication_format.dart';
import '../medication/medication_quick_log.dart';
import '../medication/medicine_sheet.dart';
import '../caregivers/incoming_invites.dart';
import '../checklist/daily_checklist.dart';
import '../../core/layout/app_bar_room.dart';
import '../common/day_time_label.dart';
import '../common/retryable_error.dart';
import '../common/sync_notice.dart';
import '../diaper/diaper_quick_log.dart';
import '../insights/day_timeline_strip.dart';
import '../insights/day_view_data.dart';
import '../insights/diaper_mix_bar.dart';
import '../install/install_guide.dart';
import '../legal/privacy_link.dart';
import '../local/local_migration_banner.dart';
import 'add_baby_dialog.dart';
import 'baby_switcher.dart';
import 'home_access.dart';
import 'home_prefs.dart';
import 'home_status_card.dart';
import '../away/drop_off.dart';
import 'recent_activity_list.dart';
import 'today_summary.dart';

enum _HomeMenuAction { logMedicine, timeline, nursery, settings }

/// A line of Home's ⋮ menu: an icon and what it does.
PopupMenuItem<_HomeMenuAction> _menuItem(
  _HomeMenuAction value,
  IconData icon,
  String label, {
  required String key,
}) => PopupMenuItem(
  key: ValueKey(key),
  value: value,
  child: Row(
    children: [Icon(icon, size: 20), const SizedBox(width: 12), Text(label)],
  ),
);

/// The bar's icon buttons, 44 wide: see the actions on [HomeScreen]'s bar.
final _barButton = IconButton.styleFrom(
  minimumSize: const Size(44, 44),
  padding: const EdgeInsets.all(10),
  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
);

/// Home dashboard: last-fed / last-changed indicators, quick-log entry
/// points for feeds (KAN-130) and diapers (KAN-131), and recent activity.
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key, this.now});

  /// A fixed clock, for tests. When given, the screen does not tick, and
  /// what it shows does not depend on the time of day the test runs at.
  final DateTime? now;

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen>
    with WidgetsBindingObserver {
  // Ticks so relative "time ago" labels stay fresh without a stream write.
  Timer? _ticker;
  DateTime _now = DateTime.now();
  bool _launchHandled = false;

  /// Opens the quick-log sheet requested by a PWA shortcut (KAN-166), once
  /// a baby is available. Runs at most once per launch.
  void _maybeHandleLaunchAction(bool hasBaby) {
    if (_launchHandled || !hasBaby) return;
    final action = ref.read(launchActionProvider);
    if (action != 'feed' && action != 'diaper') return;
    _launchHandled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(launchActionProvider.notifier).consume();
      if (!mounted) return;
      if (action == 'feed') {
        logFeed(context, ref);
      } else {
        showDiaperQuickLog(context);
      }
    });
  }

  @override
  void initState() {
    super.initState();
    if (widget.now != null) return;
    WidgetsBinding.instance.addObserver(this);
    _ticker = Timer.periodic(
      const Duration(seconds: 30),
      (_) => setState(() => _now = DateTime.now()),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (widget.now == null && state == AppLifecycleState.resumed) {
      setState(() => _now = DateTime.now());
    }
  }

  @override
  void dispose() {
    if (widget.now == null) {
      WidgetsBinding.instance.removeObserver(this);
    }
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final now = widget.now ?? _now;
    final babiesAsync = ref.watch(babiesStreamProvider);
    final baby = ref.watch(currentBabyProvider);
    final showList =
        ref.watch(homeActivityScopeProvider) == HomeActivityScope.recent;
    _maybeHandleLaunchAction(baby != null);

    // Three things want this bar and only the name is flexible, so without
    // this it absorbed every shortfall — down to 10pt on a 390pt phone (#29).
    // The medicine button, while medicine is being given: in the corner
    // rather than a row of the status card, so a course that has ended
    // leaves nothing behind once the button goes.
    final medicine = baby != null && watchMedicineButtonShown(ref, now);
    // The drop-off is an icon in the bar, and only while the baby is at
    // home — away, the banner over the status card has the pick-up. It used
    // to be a button in a row of its own under the bar, which cost every
    // visit a strip of the screen, and then an item in the ⋮ menu, which hid
    // it.
    final dropOff =
        baby != null &&
        ref.watch(showDropOffProvider) &&
        ref.watch(activeStayProvider) == null;
    // Measured with room for the appointment as it was when it was a pill
    // in the bar, wider than the icons there now, so the clock keeps to the
    // same screens it did: a tablet, not a phone, which shows the time just
    // above anyway.
    final room = AppBarRoom.of(context, medicine: medicine);
    final showClock = baby != null && room.showsClock;
    final double corner =
        (medicine ? AppBarRoom.medicineWidth : 0) +
        (showClock ? AppBarRoom.clockWidth : 0);

    return Scaffold(
      appBar: AppBar(
        // The time, in the corner the companion used to decorate. Wider than
        // the default leading slot, which was sized for a 48pt drawing —
        // and scaled down to fit rather than allowed to overflow, since the
        // bar's height is fixed and the reader's text size is not.
        //
        // Only where there is room for the name as well. On a phone there is
        // not, and dropping it there is right twice over: the name needs the
        // width, and iOS is already showing the time a few points above.
        //
        // The medicine button goes before it, at the very corner.
        leadingWidth: corner > 0 ? corner : null,
        leading: corner == 0
            ? null
            : Row(
                children: [
                  if (medicine)
                    const SizedBox(
                      width: AppBarRoom.medicineWidth,
                      child: Center(child: MedicineButton()),
                    ),
                  if (showClock)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(left: 12),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: DayTimeLabel(
                            clock: now,
                            timeStyle: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.w600),
                            dayStyle: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onSurfaceVariant,
                                ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
        title: PageTitle(
          'Home',
          button: baby == null ? null : const BabySwitcher(),
        ),
        // Left, not centred as the theme has every other screen's title.
        // Those are a single word; this is a block — avatar, name, age,
        // chevron — and centred it floated in the bar with a gap on its left
        // and lined up with nothing under it. At 8, plus the switcher's own
        // 8 of padding, the avatar starts on the same line as the status card
        // below.
        centerTitle: false,
        titleSpacing: 8,
        // Settings, now it is no longer a tab: a gear in the corner, where
        // it is seen without taking room from the things used every day.
        //
        // Before it, the drop-off (see above), and the calendar into Visits
        // with the next visit in its tooltip and a dot when it is today or
        // tomorrow. Visits was a tab; it is a page opened from here now.
        //
        // Each 44 wide rather than 48, the least a thumb wants: four at 48
        // took 192 points of a phone's width and cut the baby's age short.
        actions: [
          if (dropOff)
            IconButton(
              key: const ValueKey('drop-off'),
              icon: const Icon(awayIcon),
              tooltip: 'Drop off',
              style: _barButton,
              onPressed: () => showDropOffSheet(context),
            ),
          if (baby != null) NextAppointmentButton(now: now, style: _barButton),
          // Everything reached now and then, under one button: the full
          // timeline, nursery mode, Settings, and logging medicine while the
          // medicine button is not in the corner. Each had a button of its
          // own, on the bar or beside the list, for something not used on
          // every visit.
          PopupMenuButton<_HomeMenuAction>(
            key: const ValueKey('home-more-menu'),
            tooltip: 'More',
            style: _barButton,
            onSelected: (action) {
              switch (action) {
                case _HomeMenuAction.logMedicine:
                  showMedicationQuickLog(context);
                case _HomeMenuAction.timeline:
                  // Today, not wherever the day was left: selectedDayProvider
                  // is global and sticky, and Insights can push it to a day
                  // weeks back (#32).
                  ref.read(selectedDayProvider.notifier).setDay(DateTime.now());
                  context.push(AppRoutes.timeline);
                case _HomeMenuAction.nursery:
                  ref
                      .read(displayModeProvider.notifier)
                      .setMode(DisplayMode.nursery);
                case _HomeMenuAction.settings:
                  context.push(AppRoutes.settings);
              }
            },
            itemBuilder: (_) => [
              if (baby != null) ...[
                _menuItem(
                  _HomeMenuAction.timeline,
                  Icons.timeline,
                  'Timeline',
                  key: 'home-menu-timeline',
                ),
                _menuItem(
                  _HomeMenuAction.nursery,
                  Icons.crib_outlined,
                  'Nursery mode',
                  key: 'home-menu-nursery',
                ),
                // Its own button's while that is in the corner.
                if (!medicine)
                  _menuItem(
                    _HomeMenuAction.logMedicine,
                    MedicationFormat.icon,
                    'Log medicine',
                    key: 'home-menu-medicine',
                  ),
                const PopupMenuDivider(),
              ],
              _menuItem(
                _HomeMenuAction.settings,
                Icons.settings_outlined,
                'Settings',
                key: 'open-settings',
              ),
            ],
          ),
        ],
      ),
      body: babiesAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => RetryableError(
          message: 'Could not load your baby right now.',
          onRetry: () => ref.invalidate(babiesStreamProvider),
        ),
        data: (_) => baby == null
            ? ListView(
                children: const [
                  LocalMigrationBanner(),
                  IncomingInvitesBanner(),
                  InstallBanner(),
                  _EmptyHome(),
                ],
              )
            // One scroll view for the whole screen. The status card and the
            // activity list used to be a fixed block above a list with its
            // own scroll area, so on a short screen — or at a large text
            // size — the cards held their full height and squeezed the list
            // into whatever was left. Now everything scrolls together and
            // nothing has to be given up.
            : CustomScrollView(
                slivers: [
                  const SliverToBoxAdapter(child: LocalMigrationBanner()),
                  const SliverToBoxAdapter(child: IncomingInvitesBanner()),
                  // Only in an iPhone or iPad browser tab, until put away.
                  const SliverToBoxAdapter(child: InstallBanner()),
                  SliverToBoxAdapter(
                    child: SyncNotice(
                      key: const ValueKey('home-sync-banner'),
                      sync: ref.watch(homeSyncProvider),
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                      pendingText:
                          'Saving offline — other devices will sync once back online.',
                      offlineText: 'Offline — showing saved entries.',
                    ),
                  ),
                  // Logging is what the app is opened for, and it starts
                  // here: each row's icon is its log button.
                  // "With Grandparents since 8:10 AM", and the pick-up.
                  SliverToBoxAdapter(child: AwayBanner(now: now)),
                  SliverToBoxAdapter(child: HomeStatusCard(now: now)),
                  // Today's checklist, when the household keeps one: under
                  // the readings, since it is ticked rather than logged.
                  SliverToBoxAdapter(child: DailyChecklistCard(now: now)),
                  // Today is the same day the Insights day view draws, shown
                  // here so the glance does not cost a tab change. Recent is
                  // the running log, which has a kind filter in the header;
                  // the charts do not.
                  SliverPersistentHeader(
                    pinned: true,
                    delegate: _PinnedActivityControls(
                      extent: _RecentHeader.headerHeight(context),
                      background: Theme.of(context).colorScheme.surface,
                    ),
                  ),
                  if (showList)
                    RecentActivityList(now: now)
                  else
                    SliverToBoxAdapter(child: _TodayCharts(now: now)),
                ],
              ),
      ),
    );
  }
}

/// The activity list's scope, with the way through to the full daily
/// timeline. The list below is the short version of the same data, so this is
/// a "see all" link rather than a separate destination (KAN-175).
///
/// Deliberately a single line at every text size. It is pinned to the top of
/// the list, and a pinned header has to be told its height before it lays
/// anything out — a row that might wrap to two lines cannot be measured in
/// advance, and guessing short would clip it. That is why the timeline link
/// is an icon here rather than the labelled button it used to be.
class _RecentHeader extends ConsumerWidget {
  const _RecentHeader();

  /// How tall the header is at [context]'s text size.
  ///
  /// Floors at 48 because an [IconButton] is 48 high whatever the text size,
  /// and the first attempt sized this from the text alone — which came out
  /// exactly 8 pixels short and overflowed at every scale.
  static double headerHeight(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(40).clamp(48, 88) + 10;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scope = ref.watch(homeActivityScopeProvider);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 4, 0),
      child: Row(
        children: [
          // Replaces a plain "Recent" heading: the word was already there
          // saying what the list held, so making it the control costs no
          // room and one tap now changes what the list holds.
          //
          // Shrunk to fit if the row is short of room, as at a large text
          // size on a phone, rather than pushing the links off the edge.
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: SegmentedButton<HomeActivityScope>(
                style: const ButtonStyle(
                  visualDensity: VisualDensity(horizontal: -2, vertical: -2),
                  tapTargetSize: MaterialTapTargetSize.padded,
                ),
                showSelectedIcon: false,
                segments: [
                  for (final s in HomeActivityScope.values)
                    ButtonSegment(value: s, label: Text(s.label)),
                ],
                selected: {scope},
                onSelectionChanged: (s) => ref
                    .read(homeActivityScopeProvider.notifier)
                    .setScope(s.first),
              ),
            ),
          ),
          // The list's kind filter, folded into one link that opens a menu.
          // It was a row of chips of its own under this header, scrolling
          // sideways: a strip of the screen, pinned, on every visit, for
          // something reached for now and then. Only for the list; the
          // day charts have nothing to filter by kind.
          if (scope == HomeActivityScope.recent) const _FilterLink(),
        ],
      ),
    );
  }
}

/// An icon with its name under it, for the two links beside the scope
/// toggle.
///
/// They were bare icons, a line chart and a cot, and neither said what it
/// did until it was long-pressed. A caption under the icon rather than
/// beside it, so the pair fits beside the toggle on a phone, and the row
/// stays one line high — the pinned header's height is fixed in advance
/// (see [_RecentHeader.headerHeight]), and the caption scales inside it.
class _HeaderLink extends StatelessWidget {
  const _HeaderLink({
    super.key,
    required this.icon,
    required this.label,
    required this.tooltip,
    required this.onPressed,
    this.active = false,
  });

  final IconData icon;
  final String label;
  final String tooltip;
  final VoidCallback onPressed;

  /// In the primary colour, for a link whose setting is in force: the
  /// filter, while one is applied.
  final bool active;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colour = active
        ? theme.colorScheme.primary
        : theme.colorScheme.onSurfaceVariant;
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(12),
        child: ConstrainedBox(
          // No wider than 76, so three fit beside the toggle on a small
          // phone; a caption longer than that shrinks to fit it.
          constraints: const BoxConstraints(
            minWidth: 56,
            maxWidth: 76,
            minHeight: 48,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 22, color: colour),
                const SizedBox(height: 2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    style: theme.textTheme.labelSmall?.copyWith(color: colour),
                    maxLines: 1,
                    // Growing with the reader's text size, but not past
                    // 130%: three captions at 200% took most of a phone's
                    // width and left the Recent / Today toggle none. The
                    // icon and its tooltip say it at any size.
                    textScaler: MediaQuery.textScalerOf(
                      context,
                    ).clamp(maxScaleFactor: 1.3),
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

/// The list's kind filter: a link like its neighbours, opening a menu of
/// the kinds.
///
/// While a kind is applied the link says which, "Feeds" in place of
/// "Filter", in the primary colour: the list is showing less than it
/// usually does, and that has to be seen without opening anything. All, at
/// the top of the menu, puts it back.
class _FilterLink extends ConsumerWidget {
  const _FilterLink();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(activityFilterProvider);
    final filtering = selected != ActivityFilter.all;
    return MenuAnchor(
      builder: (context, controller, _) => _HeaderLink(
        key: const ValueKey('activity-filter'),
        icon: filtering ? selected.icon : Icons.filter_list,
        label: filtering ? selected.label : 'Filter',
        tooltip: filtering
            ? 'Showing ${selected.label.toLowerCase()} only'
            : 'Filter the list',
        active: filtering,
        onPressed: () =>
            controller.isOpen ? controller.close() : controller.open(),
      ),
      menuChildren: [
        for (final filter in watchOfferedFilters(ref))
          MenuItemButton(
            key: ValueKey('activity-filter-${filter.name}'),
            leadingIcon: Icon(filter.icon, size: 20),
            trailingIcon: filter == selected
                ? const Icon(Icons.check, size: 20)
                : null,
            onPressed: () =>
                ref.read(activityFilterProvider.notifier).select(filter),
            child: Text(filter.label),
          ),
      ],
    );
  }
}

/// Keeps the scope toggle and the kind filter on screen while the rows
/// scroll under them.
///
/// Home is one scroll view, so without this the controls for the list
/// disappear as soon as you start reading it — which is exactly when you
/// want to change what it is showing.
class _PinnedActivityControls extends SliverPersistentHeaderDelegate {
  const _PinnedActivityControls({
    required this.extent,
    required this.background,
  });

  final double extent;
  final Color background;

  @override
  double get maxExtent => extent;

  @override
  double get minExtent => extent;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlaps) =>
      // Sized to exactly [extent], not merely no taller than it. A pinned
      // header whose child comes out shorter than its declared extent fails
      // the sliver's own geometry check — "layoutExtent exceeds
      // paintExtent" — so the header takes the height it claimed.
      SizedBox(
        height: extent,
        // Opaque, or the rows would scroll visibly behind the controls.
        child: ColoredBox(color: background, child: const _RecentHeader()),
      );

  @override
  bool shouldRebuild(_PinnedActivityControls old) =>
      old.extent != extent || old.background != background;
}

/// Today at a glance: the same two charts the Insights day view draws.
///
/// Built from the recent streams Home already subscribes to rather than the
/// range query behind Insights — they hold the last fifty of each, which
/// covers a day comfortably, and it means the charts move the instant
/// something is logged instead of on a refetch.
class _TodayCharts extends ConsumerWidget {
  const _TodayCharts({required this.now});

  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(todayEventsProvider(calendarDay(now)));
    // Not limited to today: "none yet" means something different at six in
    // the morning than at six in the evening, and what separates them is
    // when the last one actually was.
    final recentDiapers = ref.watch(recentDiapersProvider).value ?? const [];

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DayTimelineStrip(
            now: now,
            marks: dayMarks(
              day: now,
              feedings: today.feedings,
              diapers: today.diapers,
              pumps: today.pumps,
            ),
            // From the recent stream, not today's: last night began
            // yesterday, and its morning belongs on this strip.
            sleeps: daySleepBands(
              day: now,
              sleeps: ref.watch(recentSleepsProvider).value ?? const [],
              now: now,
            ),
          ),
          const SizedBox(height: 20),
          DiaperMixBar(
            mix: diaperMix(today.diapers),
            lastWithPoop: lastWithPoop(recentDiapers),
            now: now,
          ),
        ],
      ),
    );
  }
}

/// What Home shows before there is a baby to log against. Which of these is
/// right depends on who is signed in — see [homeEmptyState].
class _EmptyHome extends ConsumerWidget {
  const _EmptyHome();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = homeEmptyState(
      mayStartHousehold: ref.watch(mayStartHouseholdProvider),
      incomingInvites: ref.watch(incomingInvitesProvider),
    );
    return switch (state) {
      HomeEmptyState.loading => const Padding(
        padding: EdgeInsets.all(48),
        child: Center(child: CircularProgressIndicator()),
      ),
      HomeEmptyState.addBaby => const _NoBabyPrompt(),
      // The banner above this is the whole answer, so this only says so.
      HomeEmptyState.awaitingInvite => const _EmptyMessage(
        icon: Icons.mark_email_read_outlined,
        title: 'Accept the invitation above to start logging',
      ),
      HomeEmptyState.locked => const _LockedOutPrompt(),
    };
  }
}

class _NoBabyPrompt extends StatelessWidget {
  const _NoBabyPrompt();

  @override
  Widget build(BuildContext context) {
    return _EmptyMessage(
      icon: Icons.child_care,
      title: 'Add your baby to start logging',
      body: const MedicalNotice(),
      action: FilledButton.icon(
        onPressed: () => showAddBabyDialog(context),
        icon: const Icon(Icons.add),
        label: const Text('Add baby'),
      ),
    );
  }
}

/// Shown to someone who signed in successfully but was never invited.
///
/// The address is on screen because that is the one thing they can act on:
/// an invitation goes to a specific Google account, and signing in with the
/// wrong one of your own accounts looks exactly like not being invited.
class _LockedOutPrompt extends ConsumerWidget {
  const _LockedOutPrompt();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final email = ref.watch(authStateProvider).value?.email;
    return _EmptyMessage(
      icon: Icons.lock_outline,
      title: 'Access is by invitation',
      body: Column(
        children: [
          if (email != null)
            Text(
              'You\'re signed in as $email, which hasn\'t been invited.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium,
            ),
          const SizedBox(height: 8),
          Text(
            'If you were invited, check it went to this address — or sign '
            'in with the account it was sent to.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
      action: OutlinedButton.icon(
        onPressed: () => ref.read(authRepositoryProvider).signOut(),
        icon: const Icon(Icons.logout),
        label: const Text('Use a different account'),
      ),
    );
  }
}

/// The shared shape of all three: icon, headline, optional detail, optional
/// action, centred in the empty body.
class _EmptyMessage extends StatelessWidget {
  const _EmptyMessage({
    required this.icon,
    required this.title,
    this.body,
    this.action,
  });

  final IconData icon;
  final String title;
  final Widget? body;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 64, color: theme.colorScheme.primary),
            const SizedBox(height: 16),
            Text(
              title,
              style: theme.textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            if (body != null) ...[const SizedBox(height: 12), body!],
            if (action != null) ...[const SizedBox(height: 16), action!],
          ],
        ),
      ),
    );
  }
}
