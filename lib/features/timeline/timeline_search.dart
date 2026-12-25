import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/activity_entry.dart';
import '../../data/models/daily_check.dart';
import '../../data/repositories/repository_providers.dart';
import '../activity/activity_filter.dart';
import '../activity/activity_tile.dart';
import '../checklist/daily_checklist.dart';
import '../diaper/diaper_format.dart';
import '../feeding/feeding_format.dart';
import '../medication/medication_format.dart';
import '../sleep/sleep_format.dart';

/// Stable key distinguishing entries merged from overlapping day and recent
/// history streams.
String entryIdentity(ActivityEntry entry) => switch (entry) {
  FeedingEntry(:final event) => 'feeding:${event.id}',
  DiaperEntry(:final event) => 'diaper:${event.id}',
  PumpingEntry(:final event) => 'pumping:${event.id}',
  MedicationEntry(:final event) => 'med:${event.id}',
  SleepEntry(:final event) => 'sleep:${event.id}',
  CheckEntry(:final event) => 'check:${event.id}',
  StayEntry(:final stay, :final pickUp) =>
    'stay:${stay.id}:${pickUp ? 'out' : 'in'}',
};

/// Lower-level searchable text for [entry], covering titles, notes,
/// medication names, solid foods, diaper types/sizes, check labels, and carers.
String searchTextOf(
  ActivityEntry entry, {
  List<ChecklistItem> checklist = const [],
}) {
  final parts = <String>[];
  void add(String? value) {
    final trimmed = value?.trim();
    if (trimmed != null && trimmed.isNotEmpty) parts.add(trimmed);
  }

  switch (entry) {
    case FeedingEntry(:final event):
      add(FeedingFormat.eventLabel(event));
      if (event.side != null) add(FeedingFormat.sideLabel(event.side!));
      add(event.milk?.label);
      add(event.notes);
    case DiaperEntry(:final event):
      add('Diaper');
      add(DiaperFormat.typeLabel(event.type));
      add(event.poopSize?.label);
      add(event.notes);
    case PumpingEntry(:final event):
      add('Pumping');
      if (event.side != null) add(FeedingFormat.sideLabel(event.side!));
      add(event.notes);
    case MedicationEntry(:final event):
      add(MedicationFormat.label);
      add(event.name);
      add(MedicationFormat.dose(event));
      add(event.notes);
    case SleepEntry(:final event):
      add(SleepFormat.label);
      add(SleepFormat.title(event, event.end ?? event.start));
      add(event.notes);
    case CheckEntry(:final event):
      final resolved = checkLabel(event, checklist);
      add(resolved);
      if (event.label != null && event.label!.trim() != resolved) {
        add(event.label);
      }
    case StayEntry(:final stay, :final pickUp):
      add(stay.carer);
      add(pickUp ? 'Picked up Back home' : 'Dropped off Away');
      add(stay.milk?.label);
  }
  return parts.join(' ');
}

/// Deduplicates [entries], matches every whitespace-separated keyword in
/// [query] case-insensitively against [searchTextOf], and sorts newest-first.
///
/// Returns an empty list when [query] is blank so the UI can show a prompt
/// before any keyword is typed.
List<ActivityEntry> searchActivities(
  Iterable<ActivityEntry> entries,
  String query, {
  List<ChecklistItem> checklist = const [],
  ActivityFilter filter = ActivityFilter.all,
}) {
  final terms = query
      .trim()
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .where((t) => t.isNotEmpty)
      .toList();
  if (terms.isEmpty) return const [];

  final seen = <String>{};
  final matches = <ActivityEntry>[];
  for (final entry in entries) {
    if (!seen.add(entryIdentity(entry))) continue;
    if (!filter.matches(entry)) continue;
    final haystack = searchTextOf(entry, checklist: checklist).toLowerCase();
    if (terms.every(haystack.contains)) {
      matches.add(entry);
    }
  }
  matches.sort((a, b) => b.time.compareTo(a.time));
  return matches;
}

/// Collapsible search app bar shown only while Timeline search is open (#72).
class TimelineSearchAppBar extends StatelessWidget
    implements PreferredSizeWidget {
  const TimelineSearchAppBar({
    super.key,
    required this.controller,
    required this.onChanged,
    required this.onClear,
    required this.onClose,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;
  final VoidCallback onClose;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    return AppBar(
      titleSpacing: 0,
      leading: IconButton(
        key: const ValueKey('timeline-search-close'),
        icon: const Icon(Icons.arrow_back),
        tooltip: 'Close search',
        onPressed: onClose,
      ),
      title: TextField(
        key: const ValueKey('timeline-search-field'),
        controller: controller,
        autofocus: true,
        textInputAction: TextInputAction.search,
        decoration: const InputDecoration(
          hintText: 'Search notes, foods, medicines…',
          border: InputBorder.none,
        ),
        onChanged: onChanged,
      ),
      actions: [
        ListenableBuilder(
          listenable: controller,
          builder: (context, _) {
            if (controller.text.isEmpty) return const SizedBox.shrink();
            return IconButton(
              key: const ValueKey('timeline-search-clear'),
              icon: const Icon(Icons.clear),
              tooltip: 'Clear search',
              onPressed: onClear,
            );
          },
        ),
      ],
    );
  }
}

/// Cross-day search results body for [TimelineScreen] (#72).
///
/// Each matching row reuses [ActivityTile] so tapping edits the entry directly,
/// paired with a button to jump the Timeline to that entry's day.
class TimelineSearchBody extends ConsumerWidget {
  const TimelineSearchBody({
    super.key,
    required this.query,
    required this.currentDayEntries,
    required this.checklist,
    required this.onJumpToDay,
  });

  final String query;
  final List<ActivityEntry> currentDayEntries;
  final List<ChecklistItem> checklist;
  final ValueChanged<DateTime> onJumpToDay;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final feedings = ref.watch(recentFeedingsProvider);
    final diapers = ref.watch(recentDiapersProvider);
    final pumping = ref.watch(recentPumpingProvider);
    final meds = ref.watch(recentMedsProvider);
    final sleeps = ref.watch(recentSleepsProvider);
    final checks = ref.watch(recentChecksProvider);
    final stays = ref.watch(recentStaysProvider);

    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      return _SearchPlaceholder(
        icon: Icons.search,
        title: 'Search history',
        subtitle: 'Find past notes, solid foods, medicines, or care logs.',
      );
    }

    final stayList = stays.value ?? const [];
    final candidates = <ActivityEntry>[
      ...currentDayEntries,
      for (final f in feedings.value ?? const []) FeedingEntry(f),
      for (final d in diapers.value ?? const []) DiaperEntry(d),
      for (final p in pumping.value ?? const []) PumpingEntry(p),
      for (final m in meds.value ?? const []) MedicationEntry(m),
      for (final s in sleeps.value ?? const []) SleepEntry(s),
      for (final c in checks.value ?? const []) CheckEntry(c),
      for (final st in stayList) ...[
        StayEntry(st),
        if (st.pickedUpAt != null) StayEntry(st, pickUp: true),
      ],
    ];

    final matches = searchActivities(candidates, trimmed, checklist: checklist);

    final anyLoading = [
      feedings,
      diapers,
      pumping,
      meds,
      sleeps,
      checks,
      stays,
    ].any((stream) => stream.isLoading && !stream.hasValue);

    if (matches.isEmpty) {
      if (anyLoading) {
        return const Center(child: CircularProgressIndicator());
      }
      return _SearchPlaceholder(
        icon: Icons.search_off,
        title: 'No matches for "$trimmed"',
        subtitle:
            'Searches notes, solid foods, medicines, and titles across '
            'recent logs and the selected day.',
      );
    }

    final now = DateTime.now();
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Text(
            '${matches.length} ${matches.length == 1 ? 'result' : 'results'}',
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: muted),
          ),
        ),
        Expanded(
          child: ListView.builder(
            itemCount: matches.length,
            itemBuilder: (context, index) {
              final entry = matches[index];
              return Row(
                children: [
                  Expanded(
                    child: ActivityTile(
                      entry: entry,
                      now: now,
                      timeDisplay: ActivityTimeDisplay.stamp,
                    ),
                  ),
                  IconButton(
                    key: ValueKey('jump-${entryIdentity(entry)}'),
                    icon: const Icon(Icons.calendar_today_outlined, size: 20),
                    tooltip: 'Go to day',
                    onPressed: () => onJumpToDay(entry.time),
                  ),
                  const SizedBox(width: 4),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

class _SearchPlaceholder extends StatelessWidget {
  const _SearchPlaceholder({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 48, color: scheme.outline),
            const SizedBox(height: 12),
            Text(
              title,
              style: Theme.of(context).textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Text(
              subtitle,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
