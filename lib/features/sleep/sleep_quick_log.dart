import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/sleep_event.dart';
import '../../data/repositories/repository_providers.dart';
import '../common/action_snack_bar.dart';
import '../common/app_sheet.dart';
import '../common/delete_entry_button.dart';
import '../common/event_time_row.dart';
import '../common/save_and_close.dart';
import 'sleep_format.dart';

/// Starts a sleep now: the one-tap way in, from Home.
///
/// Written straight away with no sheet, since the moment to tap it is the
/// moment the baby has just gone down and the phone is in one hand. Undo
/// takes it back, for a tap that missed.
void startSleep(BuildContext context, WidgetRef ref) {
  final repo = ref.read(sleepRepositoryProvider);
  final messenger = ScaffoldMessenger.of(context);
  if (repo == null) {
    messenger.showSnackBar(const SnackBar(content: Text('No baby selected.')));
    return;
  }
  unawaited(HapticFeedback.lightImpact());
  final added = repo.addNow(SleepEvent(id: '', start: DateTime.now()));
  _report(added.written, messenger, 'Could not start the sleep');
  messenger.showSnackBar(
    actionSnackBar(
      content: const Text('Asleep — sleep timer started'),
      actionLabel: 'Undo',
      onAction: () => _report(
        repo.delete(added.id),
        messenger,
        'Could not take the sleep back',
      ),
      duration: const Duration(seconds: 4),
    ),
  );
}

/// Ends [sleep] now, saying how long it ran, with an undo that puts it back
/// to still asleep.
void endSleep(BuildContext context, WidgetRef ref, SleepEvent sleep) {
  final repo = ref.read(sleepRepositoryProvider);
  final messenger = ScaffoldMessenger.of(context);
  if (repo == null) {
    messenger.showSnackBar(const SnackBar(content: Text('No baby selected.')));
    return;
  }
  unawaited(HapticFeedback.lightImpact());
  final now = DateTime.now();
  // Never at or before the start, which the rules refuse: possible only for
  // a start stamped a moment ahead by another device's clock.
  final end = now.isAfter(sleep.start)
      ? now
      : sleep.start.add(const Duration(minutes: 1));
  _report(repo.setEnd(sleep.id, end), messenger, 'Could not end the sleep');
  final slept = SleepFormat.length(end.difference(sleep.start));
  messenger.showSnackBar(
    actionSnackBar(
      content: Text('Awake — slept $slept'),
      actionLabel: 'Undo',
      onAction: () =>
          _report(repo.setEnd(sleep.id, null), messenger, 'Could not undo'),
      duration: const Duration(seconds: 4),
    ),
  );
}

/// Not awaited (#21): offline, the write finishes when the device is next
/// online, and the change is in every stream already.
void _report(
  Future<void> write,
  ScaffoldMessengerState messenger,
  String failure,
) {
  unawaited(
    write.catchError((Object e) {
      messenger.showSnackBar(SnackBar(content: Text('$failure: $e')));
    }),
  );
}

/// Opens the sleep sheet: for a sleep that was not timed, or to change one.
/// Pass [existing] to edit.
Future<void> showSleepSheet(BuildContext context, {SleepEvent? existing}) {
  return showAppSheet<void>(
    context,
    builder: (_) => SleepSheet(existing: existing),
  );
}

/// The form behind [showSleepSheet]. Public for tests.
class SleepSheet extends ConsumerStatefulWidget {
  const SleepSheet({super.key, this.existing, this.now});

  final SleepEvent? existing;

  /// A fixed clock, for tests.
  final DateTime? now;

  @override
  ConsumerState<SleepSheet> createState() => _SleepSheetState();
}

class _SleepSheetState extends ConsumerState<SleepSheet> {
  final _notes = TextEditingController();
  late DateTime _start;
  late DateTime _end;
  late bool _stillAsleep;

  /// Guards against a second tap while the sheet is closing.
  bool _saving = false;

  DateTime get _now => widget.now ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    final now = _now;
    if (e == null) {
      // A sleep that was not timed has already ended, or this would be the
      // one-tap start on Home. An hour is a guess, but a nap-shaped one, and
      // both ends are a tap away.
      _start = now.subtract(const Duration(hours: 1));
      _end = now;
      _stillAsleep = false;
    } else {
      _start = e.start;
      _end = e.end ?? now;
      _stillAsleep = e.isActive;
      _notes.text = e.notes ?? '';
    }
  }

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  /// What stops the save, in words, or null when nothing does.
  String? get _problem {
    if (isFutureLogTime(_start, now: _now)) return null; // The row says so.
    if (!_stillAsleep && !_end.isAfter(_start)) {
      return 'Woke up has to be after fell asleep.';
    }
    return null;
  }

  bool get _canSave =>
      _problem == null &&
      !isFutureLogTime(_start, now: _now) &&
      (_stillAsleep || !isFutureLogTime(_end, now: _now));

  SleepEvent get _event => SleepEvent(
    id: widget.existing?.id ?? '',
    start: _start,
    end: _stillAsleep ? null : _end,
    notes: _notes.text.trim().isEmpty ? null : _notes.text.trim(),
  );

  void _save() {
    if (_saving || !_canSave) return;
    final repo = ref.read(sleepRepositoryProvider);
    if (repo == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('No baby selected.')));
      return;
    }
    final event = _event;
    _saving = true;
    saveAndClose(
      context,
      () => widget.existing == null ? repo.add(event) : repo.update(event),
      failure: 'Could not save the sleep',
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isEdit = widget.existing != null;
    final now = _now;
    final event = _event;
    final problem = _problem;
    final duration = event.duration(now);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          isEdit ? 'Edit sleep' : 'Log sleep',
          style: theme.textTheme.titleLarge,
        ),
        const SizedBox(height: 16),
        EventTimeRow(
          key: const ValueKey('sleep-start'),
          label: 'Fell asleep',
          time: _start,
          onChanged: (t) => setState(() => _start = t),
        ),
        SwitchListTile(
          key: const ValueKey('sleep-still-asleep'),
          contentPadding: EdgeInsets.zero,
          secondary: const Icon(SleepFormat.icon),
          title: const Text('Still asleep'),
          subtitle: Text(
            _stillAsleep
                ? 'The timer keeps running until they wake'
                : 'Turn on if they have not woken yet',
          ),
          value: _stillAsleep,
          onChanged: (v) => setState(() {
            _stillAsleep = v;
            // Waking now is the likeliest answer for a sleep that was
            // running, and never before it began.
            if (!v && !_end.isAfter(_start)) _end = now;
          }),
        ),
        if (!_stillAsleep)
          EventTimeRow(
            key: const ValueKey('sleep-end'),
            label: 'Woke up',
            time: _end,
            onChanged: (t) => setState(() => _end = t),
          ),
        const SizedBox(height: 12),
        // How long, as it will be saved: the check that the two times
        // say what was meant, before they are.
        Text(
          problem ??
              (_stillAsleep
                  ? 'Asleep for ${SleepFormat.length(duration)} so far'
                  : '${SleepFormat.kind(event, now)} · '
                        '${SleepFormat.length(duration)}'),
          key: const ValueKey('sleep-summary'),
          style: problem == null
              ? theme.textTheme.bodyLarge
              : theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.error,
                ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _notes,
          decoration: const InputDecoration(
            labelText: 'Notes (optional)',
            hintText: 'Where, how they settled',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 16),
        FilledButton(
          key: const ValueKey('sleep-save'),
          onPressed: _canSave ? _save : null,
          child: Text(isEdit ? 'Save changes' : 'Save'),
        ),
        if (isEdit)
          DeleteEntryButton(
            label: 'Delete sleep',
            confirmTitle: 'Delete sleep?',
            deletedMessage: 'Sleep deleted',
            onDelete: switch (ref.watch(sleepRepositoryProvider)) {
              final repo? => () => repo.delete(widget.existing!.id),
              null => null,
            },
          ),
      ],
    );
  }
}
