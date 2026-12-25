import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format/unit_system.dart';
import '../../data/models/activity_entry.dart';
import '../../data/models/care_stay.dart';
import '../../data/models/daily_check.dart';
import '../../data/repositories/repository_providers.dart';
import '../away/drop_off.dart';
import '../checklist/daily_checklist.dart';
import '../checklist/timed_item_sheet.dart';
import '../common/event_tile.dart';
import '../diaper/diaper_format.dart';
import '../diaper/diaper_quick_log.dart';
import '../feeding/feeding_format.dart';
import '../feeding/feeding_quick_log.dart';
import '../medication/medication_format.dart';
import '../medication/medication_quick_log.dart';
import '../pumping/pumping_format.dart';
import '../pumping/pumping_quick_log.dart';
import '../sleep/sleep_format.dart';
import '../sleep/sleep_quick_log.dart';

/// How an [ActivityTile] labels when something happened.
enum ActivityTimeDisplay {
  /// "2 hr ago", with the absolute stamp underneath.
  relative,

  /// Just the clock time. For views already scoped to one day, where
  /// repeating the date on every row would be noise.
  clock,

  /// Clock time, prefixed with a short date when it isn't today. For lists
  /// that span days, where a bare "9:30 PM" is ambiguous.
  stamp,
}

/// Renders one [ActivityEntry] (feed or diaper) as a swipe/tap [EventTile],
/// wiring edit and delete to the right repository. Shared by the home
/// recent list and the daily timeline.
class ActivityTile extends ConsumerWidget {
  const ActivityTile({
    super.key,
    required this.entry,
    this.now,
    this.timeDisplay = ActivityTimeDisplay.relative,
  });

  final ActivityEntry entry;

  /// Injectable clock for deterministic times in tests.
  final DateTime? now;

  final ActivityTimeDisplay timeDisplay;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final units = ref.watch(unitSystemProvider);

    final trailing = switch (timeDisplay) {
      ActivityTimeDisplay.relative => FeedingFormat.timeAgo(
        entry.time,
        now: now,
      ),
      ActivityTimeDisplay.clock => TimeOfDay.fromDateTime(
        entry.time,
      ).format(context),
      ActivityTimeDisplay.stamp => FeedingFormat.clockStamp(
        context,
        entry.time,
        now: now,
      ),
    };
    // Only the relative label needs a second line: "2 hr ago" is easy to scan
    // but you often want to know it was actually 9:30 AM. The absolute modes
    // already lead with that.
    final trailingDetail = timeDisplay == ActivityTimeDisplay.relative
        ? FeedingFormat.clockStamp(context, entry.time, now: now)
        : null;

    return switch (entry) {
      FeedingEntry(:final event) => EventTile(
        key: ValueKey('feed_${event.id}'),
        icon: FeedingFormat.typeIcon(event.type),
        title: FeedingFormat.eventLabel(event),
        subtitle: FeedingFormat.details(event, units),
        trailing: trailing,
        trailingDetail: trailingDetail,
        confirmTitle: 'Delete feed?',
        deletedMessage: 'Feed deleted',
        onTap: () => showFeedingQuickLog(context, existing: event),
        onDelete: () async =>
            ref.read(feedingRepositoryProvider)?.delete(event.id),
      ),
      DiaperEntry(:final event) => EventTile(
        key: ValueKey('diaper_${event.id}'),
        icon: DiaperFormat.typeIcon(event.type),
        title: DiaperFormat.typeLabel(event.type),
        subtitle: DiaperFormat.details(event),
        trailing: trailing,
        trailingDetail: trailingDetail,
        confirmTitle: 'Delete diaper change?',
        deletedMessage: 'Diaper change deleted',
        onTap: () => showDiaperQuickLog(context, existing: event),
        onDelete: () async =>
            ref.read(diaperRepositoryProvider)?.delete(event.id),
      ),
      PumpingEntry(:final event) => EventTile(
        key: ValueKey('pump_${event.id}'),
        icon: PumpingFormat.icon,
        title: PumpingFormat.label,
        subtitle: PumpingFormat.details(event, units),
        trailing: trailing,
        trailingDetail: trailingDetail,
        confirmTitle: 'Delete pumping?',
        deletedMessage: 'Pumping deleted',
        onTap: () => showPumpingQuickLog(context, existing: event),
        onDelete: () async =>
            ref.read(pumpingRepositoryProvider)?.delete(event.id),
      ),
      MedicationEntry(:final event) => EventTile(
        key: ValueKey('med_${event.id}'),
        icon: MedicationFormat.icon,
        title: event.name,
        subtitle: MedicationFormat.details(event),
        trailing: trailing,
        trailingDetail: trailingDetail,
        confirmTitle: 'Delete medicine?',
        deletedMessage: 'Medicine deleted',
        onTap: () => showMedicationQuickLog(context, existing: event),
        onDelete: () async =>
            ref.read(medicationRepositoryProvider)?.delete(event.id),
      ),
      SleepEntry(:final event) => EventTile(
        key: ValueKey('sleep_${event.id}'),
        icon: SleepFormat.icon,
        title: SleepFormat.title(event, now ?? DateTime.now()),
        subtitle: SleepFormat.details(
          event,
          now ?? DateTime.now(),
          clock: (t) => TimeOfDay.fromDateTime(t).format(context),
        ),
        trailing: trailing,
        trailingDetail: trailingDetail,
        confirmTitle: 'Delete sleep?',
        deletedMessage: 'Sleep deleted',
        onTap: () => showSleepSheet(context, existing: event),
        onDelete: () async =>
            ref.read(sleepRepositoryProvider)?.delete(event.id),
      ),
      StayEntry(:final stay, :final pickUp) => _stayTile(
        context,
        ref,
        stay,
        pickUp,
        trailing,
        trailingDetail,
      ),
      CheckEntry(:final event) => _checkTile(
        context,
        ref,
        event,
        trailing,
        trailingDetail,
      ),
    };
  }

  /// A drop-off, or the pick-up that ended it. Tapping shows the feeds
  /// logged automatically meanwhile; deleting a drop-off takes the stay back,
  /// deleting a pick-up says the baby is still away.
  Widget _stayTile(
    BuildContext context,
    WidgetRef ref,
    CareStay stay,
    bool pickUp,
    String trailing,
    String? trailingDetail,
  ) {
    final who = stay.carer.trim();
    final repo = ref.read(staysRepositoryProvider);
    String away() {
      final d = stay.pickedUpAt!.difference(stay.droppedAt);
      final h = d.inHours;
      final m = d.inMinutes % 60;
      return [if (h > 0) '${h}h', if (m > 0 || h == 0) '${m}m'].join(' ');
    }

    return EventTile(
      key: ValueKey('stay_${stay.id}_${pickUp ? 'up' : 'off'}'),
      icon: pickUp ? Icons.home_outlined : awayIcon,
      title: pickUp ? 'Picked up' : 'Dropped off',
      subtitle: [
        if (who.isNotEmpty) pickUp ? 'From $who' : 'With $who',
        if (pickUp) 'away ${away()}',
        if (!pickUp && stay.autoFeed) 'feeds logged automatically',
      ].join(' · '),
      trailing: trailing,
      trailingDetail: trailingDetail,
      confirmTitle: pickUp ? 'Undo the pick-up?' : 'Delete drop-off?',
      deletedMessage: pickUp ? 'Pick-up taken back' : 'Drop-off deleted',
      onTap: () => showStaySheet(context, stay),
      onDelete: () async =>
          pickUp ? repo?.setPickedUp(stay.id, null) : repo?.delete(stay.id),
    );
  }

  /// A tick off the daily checklist. Tapping says when it was done, as on
  /// Home, with the way to untick it; deleting it is the same untick.
  Widget _checkTile(
    BuildContext context,
    WidgetRef ref,
    DailyCheck event,
    String trailing,
    String? trailingDetail,
  ) {
    final items = ref.watch(currentBabyProvider)?.checklist ?? const [];
    final label = checkLabel(event, items);
    Future<void> untick() async =>
        ref.read(checksRepositoryProvider)?.delete(event.id);

    return EventTile(
      key: ValueKey('check_${event.id}'),
      icon: checkIcon(event, items),
      title: label,
      subtitle: [
        'Daily checklist',
        if (event.minutes case final m?) minutesLabel(m),
      ].join(' · '),
      trailing: trailing,
      trailingDetail: trailingDetail,
      confirmTitle: 'Untick $label?',
      deletedMessage: '$label unticked',
      onTap: () => showTickDetails(
        context,
        label: label,
        tick: event,
        now: now,
        onUntick: () => untick().catchError((_) {}),
      ),
      onDelete: untick,
    );
  }
}
