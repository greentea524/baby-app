import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/accessibility/page_title.dart';
import '../../data/models/baby.dart';
import '../../data/models/daily_check.dart';
import '../../data/repositories/repository_providers.dart';
import '../common/move_handle.dart';
import 'checklist_logic.dart';
import 'timed_item_sheet.dart';

/// Settings' line for the daily checklist: what is on it, and the way in.
class ChecklistSettingsTile extends ConsumerWidget {
  const ChecklistSettingsTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final baby = ref.watch(currentBabyProvider);
    if (baby == null) return const SizedBox.shrink();
    final items = baby.checklist;
    return ListTile(
      leading: const Icon(Icons.checklist),
      title: const Text('Daily checklist'),
      subtitle: Text(
        items.isEmpty
            ? 'Off — add daily items like vitamin D (shared with caregivers)'
            : '${items.map((i) => i.timed
                  ? '${i.label} ${i.minutes} min'
                  : i.perDay == 1
                  ? i.label
                  : '${i.label} ×${i.perDay}').join(', ')} · Shared with caregivers',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => const ChecklistSettingsScreen(),
        ),
      ),
    );
  }
}

/// Choosing what is on the daily checklist, and in what order.
///
/// The list is the baby's, not this phone's: every caregiver sees the same
/// items. Each change is saved as it is made, with nothing to confirm.
class ChecklistSettingsScreen extends ConsumerStatefulWidget {
  const ChecklistSettingsScreen({super.key});

  @override
  ConsumerState<ChecklistSettingsScreen> createState() =>
      _ChecklistSettingsScreenState();
}

class _ChecklistSettingsScreenState
    extends ConsumerState<ChecklistSettingsScreen> {
  /// What is shown, ahead of the profile coming back with it: a dragged item
  /// has to land where it was dropped at once, not a frame later.
  List<ChecklistItem>? _items;

  void _save(Baby baby, List<ChecklistItem> items) {
    setState(() => _items = items);
    final repo = ref.read(babiesRepositoryProvider);
    if (repo == null) return;
    final messenger = ScaffoldMessenger.of(context);
    // Not waited on, like every other write: offline it would not finish
    // until the phone reconnects, and the local cache has it already.
    unawaited(
      Future.sync(() => repo.updateChecklist(baby.id, items)).catchError((
        Object e,
      ) {
        messenger.showSnackBar(
          SnackBar(content: Text('Could not save the checklist: $e')),
        );
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Someone else's change, arriving: it replaces what is shown.
    ref.listen(currentBabyProvider.select((b) => b?.checklist), (_, next) {
      if (next != null) setState(() => _items = next);
    });
    final baby = ref.watch(currentBabyProvider);
    final theme = Theme.of(context);

    if (baby == null) {
      return Scaffold(
        appBar: AppBar(title: const PageTitle('Daily checklist')),
        body: const Center(child: Text('Add a baby first.')),
      );
    }
    final items = _items ?? baby.checklist;
    final full = items.length >= ChecklistItem.maxItems;
    void move(int from, int to) {
      final next = [...items];
      next.insert(to, next.removeAt(from));
      _save(baby, next);
    }

    final presets = [
      for (final p in checklistPresets)
        if (!items.any((i) => i.id == p.id)) p,
    ];

    return Scaffold(
      appBar: AppBar(title: const PageTitle('Daily checklist')),
      body: ReorderableListView(
        buildDefaultDragHandles: false,
        header: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Text(
            'Things to do each day. They show on Home to tick off, and '
            'start fresh each morning. Tap one to rename it, have it done '
            'more than once a day, or give it minutes to reach — thirty '
            'minutes of tummy time, timed or added a session at a time. '
            'Drag the handle to move one, or tap it to move it up or down. '
            'Everyone caring for ${baby.name} sees the same list.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        onReorderItem: move,
        footer: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Add', style: theme.textTheme.titleSmall),
              const SizedBox(height: 8),
              if (full)
                Text(
                  'That is the most the checklist holds.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                )
              else
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final p in presets)
                      ActionChip(
                        key: ValueKey('add-${p.id}'),
                        avatar: Icon(checklistIcon(p.icon)),
                        label: Text(p.label),
                        onPressed: () => _save(baby, [...items, p]),
                      ),
                    ActionChip(
                      key: const ValueKey('add-own'),
                      avatar: const Icon(Icons.add),
                      label: const Text('Your own…'),
                      onPressed: () async {
                        final got = await _askItem(context);
                        if (got == null || !mounted) return;
                        _save(baby, [
                          ...items,
                          ChecklistItem(
                            id: 'own-${DateTime.now().millisecondsSinceEpoch}',
                            label: got.label,
                            perDay: got.minutes == null ? got.perDay : 1,
                            minutes: got.minutes,
                          ),
                        ]);
                      },
                    ),
                  ],
                ),
            ],
          ),
        ),
        children: [
          for (final (i, item) in items.indexed)
            ListTile(
              key: ValueKey(item.id),
              leading: Icon(checklistIcon(item.icon)),
              title: Text(item.label),
              subtitle: item.timed
                  ? Text('${minutesLabel(item.minutes!)} a day')
                  : item.perDay == 1
                  ? null
                  : Text('${item.perDay} times a day'),
              onTap: () async {
                final got = await _askItem(context, initial: item);
                if (got == null || !mounted) return;
                // Same id, so the streak carries over to the new name.
                _save(baby, [
                  for (final it in items)
                    it.id == item.id
                        ? it.withGoal(
                            label: got.label,
                            perDay: got.perDay,
                            minutes: got.minutes,
                          )
                        : it,
                ]);
              },
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Remove ${item.label}',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => _save(baby, [
                      for (final it in items)
                        if (it.id != item.id) it,
                    ]),
                  ),
                  MoveHandle(
                    label: item.label,
                    index: i,
                    count: items.length,
                    onMove: move,
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// What the item dialog hands back.
typedef _ItemAnswer = ({String label, int perDay, int? minutes});

/// Asks for an item's name and its daily goal: a number of times, or of
/// minutes. Cancelled, blank, or unchanged gives null.
Future<_ItemAnswer?> _askItem(
  BuildContext context, {
  ChecklistItem? initial,
}) async {
  final got = await showDialog<_ItemAnswer>(
    context: context,
    builder: (_) => _ItemDialog(initial: initial),
  );
  if (got == null) return null;
  final label = got.label.trim();
  if (label.isEmpty) return null;
  if (initial != null &&
      label == initial.label &&
      got.minutes == initial.minutes &&
      (got.minutes != null || got.perDay == initial.perDay)) {
    return null;
  }
  return (label: label, perDay: got.perDay, minutes: got.minutes);
}

/// The steps a minutes goal moves in.
const _minuteStep = 5;

class _ItemDialog extends StatefulWidget {
  const _ItemDialog({this.initial});

  final ChecklistItem? initial;

  @override
  State<_ItemDialog> createState() => _ItemDialogState();
}

class _ItemDialogState extends State<_ItemDialog> {
  late final _label = TextEditingController(text: widget.initial?.label);
  late int _perDay = widget.initial?.perDay ?? 1;
  late int _minutes = widget.initial?.minutes ?? 30;
  late bool _timed = widget.initial?.timed ?? false;

  @override
  void dispose() {
    _label.dispose();
    super.dispose();
  }

  void _done() => Navigator.pop(context, (
    label: _label.text,
    perDay: _perDay,
    minutes: _timed ? _minutes : null,
  ));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final value = _timed ? _minutes : _perDay;
    final canLower = _timed ? _minutes > _minuteStep : _perDay > 1;
    final canRaise = _timed
        ? _minutes + _minuteStep <= ChecklistItem.maxMinutes
        : _perDay < ChecklistItem.maxPerDay;

    return AlertDialog(
      title: Text(widget.initial == null ? 'Add to the checklist' : 'Edit'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _label,
            autofocus: widget.initial == null,
            maxLength: ChecklistItem.maxLabel,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(hintText: 'e.g. Read a book'),
            onSubmitted: (_) => _done(),
          ),
          const SizedBox(height: 8),
          // Counted is ticked a tap at a time on Home, "2/5"; timed fills
          // up by the minute, "12/30 min", from a timer or minutes added.
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(
                value: false,
                label: Text('Times'),
                icon: Icon(Icons.check),
              ),
              ButtonSegment(
                value: true,
                label: Text('Minutes'),
                icon: Icon(Icons.timer_outlined),
              ),
            ],
            selected: {_timed},
            onSelectionChanged: (v) => setState(() => _timed = v.first),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  _timed ? 'Minutes a day' : 'Times a day',
                  style: theme.textTheme.bodyLarge,
                ),
              ),
              IconButton(
                tooltip: 'Fewer',
                icon: const Icon(Icons.remove),
                onPressed: canLower
                    ? () => setState(
                        () => _timed ? _minutes -= _minuteStep : _perDay--,
                      )
                    : null,
              ),
              SizedBox(
                width: 36,
                child: Text(
                  '$value',
                  key: const ValueKey('per-day'),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium,
                ),
              ),
              IconButton(
                tooltip: 'More',
                icon: const Icon(Icons.add),
                onPressed: canRaise
                    ? () => setState(
                        () => _timed ? _minutes += _minuteStep : _perDay++,
                      )
                    : null,
              ),
            ],
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _done,
          child: Text(widget.initial == null ? 'Add' : 'Save'),
        ),
      ],
    );
  }
}
