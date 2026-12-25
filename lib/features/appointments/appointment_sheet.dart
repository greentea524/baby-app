import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/appointment.dart';
import '../../data/repositories/repository_providers.dart';
import '../common/delete_entry_button.dart';
import '../common/app_sheet.dart';
import '../common/save_and_close.dart';
import 'appointment_format.dart';
import '../timeline/timeline_format.dart';

/// Opens the appointment sheet. Pass [existing] to edit.
Future<void> showAppointmentSheet(
  BuildContext context, {
  Appointment? existing,
}) {
  return showAppSheet<void>(
    context,
    builder: (_) => _AppointmentSheet(existing: existing),
  );
}

class _AppointmentSheet extends ConsumerStatefulWidget {
  const _AppointmentSheet({this.existing});

  final Appointment? existing;

  @override
  ConsumerState<_AppointmentSheet> createState() => _AppointmentSheetState();
}

class _AppointmentSheetState extends ConsumerState<_AppointmentSheet> {
  late final _title = TextEditingController(text: widget.existing?.title ?? '');
  late final _provider = TextEditingController(
    text: widget.existing?.provider ?? '',
  );
  late final _location = TextEditingController(
    text: widget.existing?.location ?? '',
  );
  late final _notes = TextEditingController(text: widget.existing?.notes ?? '');

  late DateTime _at = widget.existing?.at ?? _defaultWhen();
  late AppointmentKind _kind = widget.existing?.kind ?? AppointmentKind.checkup;
  String? _error;

  /// Guards against a second tap landing while the sheet is closing. There
  /// is no spinner any more — the sheet goes immediately (#21) — so this is
  /// all that stands between an impatient double-tap and two records.
  bool _saving = false;

  bool get _isEdit => widget.existing != null;

  /// New appointments default to 10:00 AM a week out — appointments are
  /// scheduled ahead, so "now" is almost never the answer.
  static DateTime _defaultWhen() {
    final week = DateTime.now().add(const Duration(days: 7));
    return DateTime(week.year, week.month, week.day, 10);
  }

  @override
  void dispose() {
    _title.dispose();
    _provider.dispose();
    _location.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _at,
      // Past dates stay reachable so a visit can be logged after the fact.
      firstDate: DateTime(2015),
      lastDate: DateTime(DateTime.now().year + 5),
    );
    if (picked == null) return;
    setState(() {
      _at = DateTime(
        picked.year,
        picked.month,
        picked.day,
        _at.hour,
        _at.minute,
      );
    });
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_at),
    );
    if (picked == null) return;
    setState(() {
      _at = DateTime(_at.year, _at.month, _at.day, picked.hour, picked.minute);
    });
  }

  String? _trimmed(TextEditingController c) {
    final t = c.text.trim();
    return t.isEmpty ? null : t;
  }

  void _save() {
    if (_saving) return;
    final repo = ref.read(appointmentsRepositoryProvider);
    if (repo == null) {
      setState(() => _error = 'No baby selected.');
      return;
    }
    final appointment = Appointment(
      id: widget.existing?.id ?? '',
      at: _at,
      kind: _kind,
      title: _trimmed(_title),
      provider: _trimmed(_provider),
      location: _trimmed(_location),
      notes: _trimmed(_notes),
      completedAt: widget.existing?.completedAt,
    );
    _saving = true;
    saveAndClose(
      context,
      () => _isEdit ? repo.update(appointment) : repo.add(appointment),
      failure: 'Could not save the visit',
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          _isEdit ? 'Edit visit' : 'New visit',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 16),
        DropdownButtonFormField<AppointmentKind>(
          initialValue: _kind,
          decoration: const InputDecoration(
            labelText: 'Type',
            border: OutlineInputBorder(),
          ),
          items: [
            for (final k in AppointmentKind.values)
              DropdownMenuItem(
                value: k,
                child: Row(
                  children: [
                    Icon(AppointmentFormat.kindIcon(k), size: 18),
                    const SizedBox(width: 8),
                    Text(AppointmentFormat.kindLabel(k)),
                  ],
                ),
              ),
          ],
          onChanged: (k) {
            if (k != null) setState(() => _kind = k);
          },
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _pickDate,
                icon: const Icon(Icons.event, size: 18),
                label: Text(TimelineFormat.fullDate(_at)),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _pickTime,
                icon: const Icon(Icons.schedule, size: 18),
                label: Text(TimeOfDay.fromDateTime(_at).format(context)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        _field(_title, 'Title', hint: 'e.g. 6-month well visit'),
        const SizedBox(height: 12),
        _field(_provider, 'Doctor or clinic'),
        const SizedBox(height: 12),
        _field(_location, 'Location'),
        const SizedBox(height: 12),
        _field(_notes, 'Notes', maxLines: 2),
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ],
        const SizedBox(height: 16),
        FilledButton(
          onPressed: _save,
          child: Text(_isEdit ? 'Save changes' : 'Save'),
        ),
        if (_isEdit)
          DeleteEntryButton(
            label: 'Delete visit',
            confirmTitle: 'Delete visit?',
            deletedMessage: 'Visit deleted',
            onDelete: switch (ref.watch(appointmentsRepositoryProvider)) {
              final repo? => () => repo.delete(widget.existing!.id),
              null => null,
            },
          ),
      ],
    );
  }

  Widget _field(
    TextEditingController c,
    String label, {
    String? hint,
    int maxLines = 1,
  }) {
    return TextField(
      controller: c,
      maxLines: maxLines,
      textCapitalization: TextCapitalization.sentences,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        border: const OutlineInputBorder(),
      ),
      onChanged: (_) {
        if (_error != null) setState(() => _error = null);
      },
    );
  }
}
