import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/diaper_event.dart';
import '../../data/repositories/repository_providers.dart';
import '../common/delete_entry_button.dart';
import '../common/app_sheet.dart';
import '../common/event_time_row.dart';
import '../common/fitted_segments.dart';
import '../common/note_chips.dart';
import '../common/save_and_close.dart';
import 'diaper_format.dart';

/// Opens the diaper quick-log sheet. Pass [existing] to edit (KAN-150);
/// omit it to log a new change (KAN-148).
Future<void> showDiaperQuickLog(BuildContext context, {DiaperEvent? existing}) {
  return showAppSheet<void>(
    context,
    builder: (_) => _DiaperSheet(existing: existing),
  );
}

class _DiaperSheet extends ConsumerStatefulWidget {
  const _DiaperSheet({this.existing});

  final DiaperEvent? existing;

  @override
  ConsumerState<_DiaperSheet> createState() => _DiaperSheetState();
}

class _DiaperSheetState extends ConsumerState<_DiaperSheet> {
  late bool _wet;

  /// Null only for an existing entry that has poop but says no size, from
  /// when the size could be left out. Saved as it was unless one is picked.
  _Poop? _poop;
  late DateTime _time;
  final _notesController = TextEditingController();

  /// Guards against a second tap landing while the sheet is closing. There
  /// is no spinner any more — the sheet goes immediately (#21) — so this is
  /// all that stands between an impatient double-tap and two records.
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    // A new one starts as the commonest: wet, and nothing else.
    _wet = e == null || e.type != DiaperType.dirty;
    _poop = e != null && e.hasPoop ? _Poop.of(e.poopSize) : _Poop.none;
    _time = e?.time ?? DateTime.now();
    if (e?.notes != null) _notesController.text = e!.notes!;
  }

  @override
  void dispose() {
    _notesController.dispose();
    super.dispose();
  }

  /// The two answers as the one type an entry has always been stored with, so
  /// that nothing logged before needed changing. Null when there was neither.
  DiaperType? get _type => switch ((_wet, _poop)) {
    (true, _Poop.none) => DiaperType.wet,
    (false, _Poop.none) => null,
    (true, _) => DiaperType.both,
    (false, _) => DiaperType.dirty,
  };

  void _save() {
    final type = _type;
    if (_saving || type == null) return;
    final repo = ref.read(diaperRepositoryProvider);
    if (repo == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('No baby selected.')));
      return;
    }
    final event = DiaperEvent(
      id: widget.existing?.id ?? '',
      type: type,
      time: _time,
      notes: _notesController.text.trim().isEmpty
          ? null
          : _notesController.text.trim(),
      poopSize: _poop?.size,
    );
    _saving = true;
    if (widget.existing != null) {
      saveAndClose(
        context,
        () => repo.update(event),
        failure: 'Could not save the diaper change',
      );
      return;
    }
    addAndClose(
      context,
      write: () => repo.addNow(event),
      undo: repo.delete,
      saved: '${DiaperFormat.typeLabel(event.type)} diaper logged',
      failure: 'Could not save the diaper change',
      undoFailure: 'Could not take the diaper change back',
    );
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.existing != null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          isEdit ? 'Edit diaper change' : 'Log a diaper change',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 16),
        const _Question(icon: Icons.water_drop, label: 'Pee'),
        FittedSegments<bool>(
          key: const ValueKey('diaper-pee'),
          filled: true,
          segments: const [
            ButtonSegment(
              value: false,
              label: Text('None', semanticsLabel: 'No pee'),
            ),
            ButtonSegment(value: true, label: Text('Wet')),
          ],
          selected: {_wet},
          onSelectionChanged: (s) => setState(() => _wet = s.first),
        ),
        const SizedBox(height: 16),
        const _Question(icon: Icons.eco, label: 'Poop'),
        FittedSegments<_Poop>(
          key: const ValueKey('diaper-poop'),
          filled: true,
          segments: [
            for (final p in _Poop.values)
              ButtonSegment(
                value: p,
                label: Text(p.label, semanticsLabel: p.inFull),
              ),
          ],
          // Nothing chosen for an entry logged without a size: neither
          // "None", which would take the poop out of it, nor a size nobody
          // gave. Once one is picked there is always one.
          emptySelectionAllowed: _poop == null,
          selected: {?_poop},
          onSelectionChanged: (s) => setState(() => _poop = s.first),
        ),
        if (_poop == null)
          const _Hint('Logged without a size. Pick one to add it.')
        else if (_type == null)
          const _Hint('Choose Wet or a poop size to save.'),
        const SizedBox(height: 16),
        EventTimeRow(time: _time, onChanged: (t) => setState(() => _time = t)),
        const SizedBox(height: 12),
        TextField(
          controller: _notesController,
          decoration: const InputDecoration(
            labelText: 'Notes (color / consistency, optional)',
            border: OutlineInputBorder(),
          ),
        ),
        NoteChips(controller: _notesController, notes: diaperNoteSuggestions),
        const SizedBox(height: 16),
        FilledButton(
          // Only reachable by editing a record that was already stamped
          // ahead; the row above says why the button is dead.
          onPressed: isFutureLogTime(_time) || _type == null ? null : _save,
          child: Text(isEdit ? 'Save changes' : 'Save'),
        ),
        if (isEdit)
          DeleteEntryButton(
            label: 'Delete diaper change',
            confirmTitle: 'Delete diaper change?',
            deletedMessage: 'Diaper change deleted',
            onDelete: switch (ref.watch(diaperRepositoryProvider)) {
              final repo? => () => repo.delete(widget.existing!.id),
              null => null,
            },
          ),
      ],
    );
  }
}

/// How much poop there was, "none" among the answers: one question for what
/// used to be two, whether there was any and then how much.
enum _Poop {
  none(null),
  small(PoopSize.small),
  medium(PoopSize.medium),
  large(PoopSize.large);

  const _Poop(this.size);

  final PoopSize? size;

  String get label => size?.label ?? 'None';

  /// "None" and "Small" are plain enough under their heading, but a screen
  /// reader comes to them without it, and there is another "None" above.
  String get inFull => size == null ? 'No poop' : '${size!.label} poop';

  static _Poop? of(PoopSize? size) =>
      size == null ? null : values.firstWhere((p) => p.size == size);
}

/// What a row of answers is about.
class _Question extends StatelessWidget {
  const _Question({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        spacing: 6,
        children: [
          Icon(icon, size: 18, color: theme.colorScheme.primary),
          Text(label, style: theme.textTheme.titleSmall),
        ],
      ),
    );
  }
}

/// A line under the answers, read out when it turns up.
class _Hint extends StatelessWidget {
  const _Hint(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Semantics(
        liveRegion: true,
        child: Text(
          text,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}
