import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format/unit_system.dart';
import '../../data/models/baby.dart';
import '../../data/repositories/repository_providers.dart';
import '../common/save_and_close.dart';
import '../timeline/timeline_format.dart';
import 'home_prefs.dart';

/// Create a baby (and auto-select it), or edit an existing one when
/// [existing] is passed (KAN-135).
Future<void> showBabyDialog(
  BuildContext context, {
  Baby? existing,
  bool firstRunSetup = false,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => _BabyDialog(
      existing: existing,
      firstRunSetup: firstRunSetup && existing == null,
    ),
  );
}

/// First-run entry point used by Home's "no baby yet" prompt (#52).
Future<void> showAddBabyDialog(BuildContext context) =>
    showBabyDialog(context, firstRunSetup: true);

class _BabyDialog extends ConsumerStatefulWidget {
  const _BabyDialog({this.existing, this.firstRunSetup = false});

  final Baby? existing;
  final bool firstRunSetup;

  @override
  ConsumerState<_BabyDialog> createState() => _BabyDialogState();
}

class _BabyDialogState extends ConsumerState<_BabyDialog> {
  late final _nameController = TextEditingController(
    text: widget.existing?.name ?? '',
  );
  late DateTime _birthDate = widget.existing?.birthDate ?? DateTime.now();
  late BabySex? _sex = widget.existing?.sex;
  late BabyAvatar _avatar = widget.existing?.avatar ?? BabyAvatar.baby;
  String? _nameError;
  int _step = 0;

  late UnitSystem _units = ref.read(unitSystemProvider);
  late bool _bottleShortcut = ref.read(bottleShortcutProvider);
  late bool _showPumping = ref.read(showPumpingActionProvider);

  /// Guards against a second tap landing while the dialog is closing. There
  /// is no spinner any more — it goes immediately (#21) — so this is all that
  /// stands between an impatient double-tap and two babies.
  bool _saving = false;

  bool get _isEdit => widget.existing != null;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _birthDate,
      firstDate: DateTime(2015),
      lastDate: DateTime.now(),
    );
    if (picked != null) setState(() => _birthDate = picked);
  }

  void _next() {
    if (_nameController.text.trim().isEmpty) {
      setState(() => _nameError = 'Enter a name');
      return;
    }
    setState(() => _step = 1);
  }

  void _save() {
    if (_saving) return;
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _nameError = 'Enter a name');
      return;
    }
    final repo = ref.read(babiesRepositoryProvider);
    if (repo == null) return;
    _saving = true;

    if (widget.firstRunSetup) {
      unawaited(ref.read(unitSystemProvider.notifier).setUnits(_units));
      unawaited(ref.read(bottleShortcutProvider.notifier).set(_bottleShortcut));
      unawaited(ref.read(showPumpingActionProvider.notifier).set(_showPumping));
    }

    if (_isEdit) {
      final edited = widget.existing!.copyWith(
        name: name,
        birthDate: _birthDate,
        sex: _sex,
        avatar: _avatar,
      );
      saveAndClose(
        context,
        () => repo.updateBaby(edited),
        failure: 'Could not save the baby',
      );
      return;
    }

    final created = repo.addBaby(
      name: name,
      birthDate: _birthDate,
      sex: _sex,
      avatar: _avatar,
    );
    // The id exists before the write does, so the new baby can be selected
    // straight away — which is what makes the rest of the app show it while
    // the write is still queued.
    unawaited(ref.read(selectedBabyIdProvider.notifier).select(created.id));
    saveAndClose(
      context,
      () => created.written,
      failure: 'Could not save the baby',
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isPrefsStep = widget.firstRunSetup && _step == 1;
    return AlertDialog(
      title: widget.firstRunSetup
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Step ${_step + 1} of 2',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 2),
                Text(isPrefsStep ? 'Set up your preferences' : 'Add your baby'),
              ],
            )
          : Text(_isEdit ? 'Edit baby' : 'Add your baby'),
      // Fixed width so the avatar grid wraps instead of stretching the
      // dialog, and scrollable so it survives a short/landscape window.
      content: SizedBox(
        width: 300,
        child: SingleChildScrollView(
          child: isPrefsStep
              ? _buildPreferencesStep(theme)
              : _buildProfileStep(theme),
        ),
      ),
      actions: [
        if (widget.firstRunSetup && _step == 0) ...[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(onPressed: _next, child: const Text('Next')),
        ] else if (isPrefsStep) ...[
          TextButton(
            onPressed: () => setState(() => _step = 0),
            child: const Text('Back'),
          ),
          FilledButton(onPressed: _save, child: const Text('Save')),
        ] else ...[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(onPressed: _save, child: const Text('Save')),
        ],
      ],
    );
  }

  Widget _buildProfileStep(ThemeData theme) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: _nameController,
          autofocus: !_isEdit,
          textCapitalization: TextCapitalization.words,
          decoration: InputDecoration(labelText: 'Name', errorText: _nameError),
          onChanged: (_) {
            if (_nameError != null) setState(() => _nameError = null);
          },
        ),
        const SizedBox(height: 16),
        Align(
          alignment: Alignment.centerLeft,
          child: Text('Avatar', style: theme.textTheme.labelMedium),
        ),
        const SizedBox(height: 8),
        _AvatarPicker(
          selected: _avatar,
          onSelected: (a) => setState(() => _avatar = a),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            const Icon(Icons.cake_outlined, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text('Born ${TimelineFormat.fullDate(_birthDate)}'),
            ),
            TextButton(onPressed: _pickDate, child: const Text('Change')),
          ],
        ),
        const SizedBox(height: 16),
        Align(
          alignment: Alignment.centerLeft,
          child: Text(
            'Sex (for growth percentiles)',
            style: theme.textTheme.labelMedium,
          ),
        ),
        const SizedBox(height: 4),
        SegmentedButton<BabySex?>(
          emptySelectionAllowed: true,
          segments: const [
            ButtonSegment(value: BabySex.male, label: Text('Male')),
            ButtonSegment(value: BabySex.female, label: Text('Female')),
          ],
          selected: {_sex},
          onSelectionChanged: (s) =>
              setState(() => _sex = s.isEmpty ? null : s.first),
        ),
      ],
    );
  }

  Widget _buildPreferencesStep(ThemeData theme) {
    final hintStyle = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Units', style: theme.textTheme.labelMedium),
        const SizedBox(height: 6),
        SegmentedButton<UnitSystem>(
          segments: [
            for (final u in UnitSystem.values)
              ButtonSegment(value: u, label: Text(u.label)),
          ],
          selected: {_units},
          onSelectionChanged: (s) => setState(() => _units = s.first),
        ),
        const SizedBox(height: 4),
        Text(_units.description, style: hintStyle),
        const SizedBox(height: 16),
        Text('Primary feeding', style: theme.textTheme.labelMedium),
        const SizedBox(height: 6),
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: true, label: Text('Bottle')),
            ButtonSegment(value: false, label: Text('Breast & solids')),
          ],
          selected: {_bottleShortcut},
          onSelectionChanged: (s) => setState(() => _bottleShortcut = s.first),
        ),
        const SizedBox(height: 4),
        Text(
          _bottleShortcut
              ? 'Home opens the bottle form in one tap'
              : 'Home asks which kind of feed each time',
          style: hintStyle,
        ),
        const SizedBox(height: 12),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Track pumping'),
          subtitle: const Text('Show a pump row on Home'),
          value: _showPumping,
          onChanged: (v) => setState(() => _showPumping = v),
        ),
        const SizedBox(height: 8),
        Text(
          'You can change any of these later in Settings.',
          style: hintStyle,
        ),
      ],
    );
  }
}

/// The avatar choices as tappable circles, the selected one ringed in the
/// primary colour. Each carries a [Semantics] label because an emoji on its
/// own reads poorly to a screen reader.
class _AvatarPicker extends StatelessWidget {
  const _AvatarPicker({required this.selected, required this.onSelected});

  final BabyAvatar selected;
  final ValueChanged<BabyAvatar> onSelected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final avatar in BabyAvatar.values)
          Semantics(
            label: avatar.label,
            button: true,
            selected: avatar == selected,
            child: InkWell(
              onTap: () => onSelected(avatar),
              customBorder: const CircleBorder(),
              child: Container(
                width: 44,
                height: 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: avatar == selected
                      ? scheme.primaryContainer
                      : scheme.surfaceContainerHighest,
                  border: avatar == selected
                      ? Border.all(color: scheme.primary, width: 2)
                      : null,
                ),
                // A picture, not words: it stays the size of its circle.
                child: Text(
                  avatar.emoji,
                  style: const TextStyle(fontSize: 22),
                  textScaler: TextScaler.noScaling,
                ),
              ),
            ),
          ),
      ],
    );
  }
}
