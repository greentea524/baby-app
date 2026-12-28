import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/accessibility/page_title.dart';
import '../../core/app_info.dart';
import '../../core/build/build_info.dart';
import '../../core/auth/auth_providers.dart';
import '../../core/format/unit_system.dart';
import '../fridge/fridge_order.dart';
import '../common/app_update_prompt.dart';
import '../common/fitted_segments.dart';
import '../common/number_input.dart';
import '../common/undo_banner.dart';
import '../../core/format/volume_format.dart';
import '../../core/local_mode.dart';
import '../../core/theme/app_accent.dart';
import '../../core/theme/theme_mode_provider.dart';
import '../../core/web/browser_env.dart';
import '../../data/models/notification_prefs.dart';
import '../../data/repositories/repository_providers.dart';
import '../caregivers/caregivers_screen.dart';
import '../away/drop_off.dart';
import '../checklist/checklist_settings_screen.dart';
import '../export/export_screen.dart';
import 'delete_account_screen.dart';
import 'home_row_order_screen.dart';
import 'delete_baby_screen.dart';
import '../../data/models/feeding_event.dart';
import '../feeding/feeding_format.dart';
import '../home/home_prefs.dart';
import '../install/install_guide.dart';
import '../legal/privacy_link.dart';
import '../local/local_migration_banner.dart';
import '../notifications/push_service.dart';
import '../pumping/pump_schedule.dart';
import '../pumping/pumping_format.dart';
import '../sleep/sleep_format.dart';
import '../sleep/wake_window_info.dart';
import '../reminders/feed_prediction.dart';
import '../reminders/reminder_providers.dart';
import '../timeline/timeline_format.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(themeModeProvider);
    final user = ref.watch(authStateProvider).value;
    final isLocalMode = ref.watch(isLocalModeProvider);
    final displayName = user?.displayName?.trim() ?? '';
    final email = user?.email?.trim() ?? '';
    return Scaffold(
      appBar: AppBar(title: const PageTitle('Settings')),
      body: ListView(
        children: [
          // Grouped under headers (#47): sixteen-odd rows in one run made
          // every one of them a read-through to find.
          const _SectionHeader('Appearance'),
          ListTile(
            leading: const Icon(Icons.brightness_6),
            title: const Text('Theme'),
            subtitle: Padding(
              padding: const EdgeInsets.only(top: 8),
              child: FittedSegments<ThemeMode>(
                segments: const [
                  ButtonSegment(
                    value: ThemeMode.system,
                    label: Text('System'),
                    icon: Icon(Icons.brightness_auto),
                  ),
                  ButtonSegment(
                    value: ThemeMode.light,
                    label: Text('Light'),
                    icon: Icon(Icons.light_mode),
                  ),
                  ButtonSegment(
                    value: ThemeMode.dark,
                    label: Text('Dark'),
                    icon: Icon(Icons.dark_mode),
                  ),
                ],
                selected: {mode},
                onSelectionChanged: (selection) {
                  ref.read(themeModeProvider.notifier).setMode(selection.first);
                },
              ),
            ),
          ),
          const _AccentPicker(),
          const _HomeStylePicker(),
          const _SectionHeader('Home & logging'),
          const _UnitsPicker(),
          const _BottleShortcutToggle(),
          const _PumpingActionToggle(),
          const _PumpIntervalTile(),
          const _SleepToggle(),
          const _WakeWindowToggle(),
          const _WakeWindowInfoTile(),
          const _FridgeToggle(),
          const _BottleSizesTile(),
          const _DropOffToggle(),
          ListTile(
            key: const ValueKey('home-row-order'),
            leading: const Icon(Icons.swap_vert),
            title: const Text('Home rows'),
            subtitle: Consumer(
              builder: (context, ref, _) => Text(
                ref.watch(homeRowOrderProvider).map((r) => r.label).join(' · '),
              ),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const HomeRowOrderScreen(),
              ),
            ),
          ),
          const ChecklistSettingsTile(),
          const _KeepUndoToggle(),
          const _SectionHeader('Reminders'),
          const _ReminderSection(),
          const _SectionHeader('Household & data'),
          ListTile(
            leading: const Icon(Icons.group_outlined),
            title: const Text('Caregivers'),
            subtitle: const Text('Add and manage who can log'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const CaregiversScreen()),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.ios_share),
            title: const Text('Export data'),
            subtitle: const Text('CSV log or PDF summary report'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const ExportScreen()),
            ),
          ),
          const _InstallTile(),
          if (privacyPolicyAvailable) ...[
            const ListTile(
              leading: Icon(Icons.privacy_tip_outlined),
              title: Text('Privacy policy'),
              subtitle: Text('What is stored, who can see it, and deleting it'),
              trailing: Icon(Icons.open_in_new),
              onTap: openPrivacyPolicy,
            ),
            const ListTile(
              leading: Icon(Icons.description_outlined),
              title: Text('Terms of use'),
              subtitle: Text(
                'Personal tracking scope, caregiver sharing, and service terms',
              ),
              trailing: Icon(Icons.open_in_new),
              onTap: openTermsOfUse,
            ),
          ],
          ListTile(
            key: const ValueKey('settings-support'),
            leading: const Icon(Icons.feedback_outlined),
            title: const Text('Send feedback / Support'),
            subtitle: Text(
              supportUrl.startsWith('mailto:')
                  ? supportEmail
                  : 'Report a bug or ask a question',
            ),
            trailing: IconButton(
              key: const ValueKey('settings-support-copy'),
              icon: const Icon(Icons.copy_outlined),
              tooltip: supportUrl.startsWith('mailto:')
                  ? 'Copy email'
                  : 'Copy support link',
              onPressed: () {
                Clipboard.setData(ClipboardData(text: supportContactCopyText));
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      supportUrl.startsWith('mailto:')
                          ? 'Support email copied'
                          : 'Support link copied',
                    ),
                  ),
                );
              },
            ),
            onTap: () {
              if (kIsWeb) {
                if (supportUrl.startsWith('mailto:')) {
                  launchUrl(Uri.parse(supportUrl));
                } else {
                  openInNewTab(supportUrl);
                }
                return;
              }
              Clipboard.setData(ClipboardData(text: supportContactCopyText));
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    supportUrl.startsWith('mailto:')
                        ? 'Support email copied'
                        : 'Support link copied',
                  ),
                ),
              );
            },
          ),
          const ListTile(
            key: ValueKey('settings-medical-notice'),
            leading: Icon(Icons.info_outline),
            title: Text('About tracking'),
            subtitle: Text(medicalDisclaimerText),
          ),
          const Divider(),
          if (isLocalMode) ...[
            const ListTile(
              key: ValueKey('settings-local-mode'),
              leading: Icon(Icons.phone_android_outlined),
              title: Text('On this device only'),
              subtitle: Text(
                'Data stays in this browser — export CSV/PDF for backups, or '
                'turn on cloud sync below.',
              ),
            ),
            ListTile(
              key: const ValueKey('settings-enable-cloud-sync'),
              leading: const Icon(Icons.cloud_upload_outlined),
              title: const Text('Turn on cloud sync'),
              subtitle: const Text(
                'Sign in with Google to back up and share with caregivers',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => startCloudSyncUpgrade(context, ref),
            ),
            ListTile(
              key: const ValueKey('settings-exit-local-mode'),
              leading: const Icon(Icons.login),
              title: const Text('Back to sign-in'),
              subtitle: const Text('Your local data stays on this device'),
              onTap: () => ref.read(localModeProvider.notifier).disable(),
            ),
          ] else ...[
            const LocalMigrationBanner(),
            if (user != null)
              ListTile(
                key: const ValueKey('settings-account'),
                leading: const Icon(Icons.account_circle_outlined),
                title: Text(
                  displayName.isNotEmpty
                      ? displayName
                      : email.isNotEmpty
                      ? email
                      : 'Signed in',
                ),
                subtitle: Text(
                  displayName.isNotEmpty &&
                          email.isNotEmpty &&
                          email != displayName
                      ? email
                      : 'Signed in',
                ),
              ),
            ListTile(
              leading: const Icon(Icons.logout),
              title: const Text('Sign out'),
              onTap: () => ref.read(authRepositoryProvider).signOut(),
            ),
          ],
          const Divider(),
          const _DangerZone(),
          const AppUpdateButton(),
          // Last, small, and out of the way: it is only for comparing two
          // devices, or for telling someone which build a problem is on.
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            child: Text(
              appVersionLine,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A group's name, small and in the accent colour, lined up with the
/// rows' text.
class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
      child: Semantics(
        header: true,
        child: Text(
          title,
          style: theme.textTheme.titleSmall?.copyWith(
            color: theme.colorScheme.primary,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

/// A sub-setting's leading slot: empty, but as wide as an icon, so the
/// row's text lines up with the rows around it rather than sitting flush
/// left under them (#47).
const _indent = SizedBox(width: 24);

/// Opens the multi-device PWA install guide so caregivers can install the app
/// on this device — or read steps to help another caregiver install it on
/// their phone, tablet, or computer.
class _InstallTile extends ConsumerWidget {
  const _InstallTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasIosHint = ref.watch(iosInstallHintProvider) != null;
    final standalone = ref.watch(isStandaloneAppProvider);
    final title = hasIosHint
        ? 'Add to Home Screen'
        : standalone
        ? 'Install on another device'
        : 'Install app';
    final subtitle = hasIosHint
        ? 'Full screen, offline, and feed reminders'
        : 'Steps for iPhone, iPad, Android, and desktop';
    return ListTile(
      key: const ValueKey('settings-install-guide'),
      leading: const Icon(Icons.add_to_home_screen),
      title: Text(title),
      subtitle: Text(subtitle),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => openInstallGuide(context),
    );
  }
}

/// Theme colour (KAN-180). Swatches rather than names alone — the point of
/// the setting is the colour, so showing it beats describing it.
class _AccentPicker extends ConsumerWidget {
  const _AccentPicker();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(accentProvider);
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      leading: const Icon(Icons.palette_outlined),
      title: const Text('Color'),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Wrap(
          // The 48 targets already leave 12 between the circles.
          spacing: 0,
          children: [
            for (final accent in AppAccent.values)
              Semantics(
                label: accent.label,
                button: true,
                selected: accent == selected,
                // 48 to tap, 36 to see (#47): the circle sits in the middle
                // of a target the size the rest of the screen's buttons are.
                child: InkWell(
                  onTap: () =>
                      ref.read(accentProvider.notifier).setAccent(accent),
                  customBorder: const CircleBorder(),
                  child: SizedBox(
                    width: 48,
                    height: 48,
                    child: Center(
                      child: Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: accent.seed,
                          border: accent == selected
                              ? Border.all(color: scheme.onSurface, width: 2)
                              : null,
                        ),
                        child: accent == selected
                            ? Icon(
                                Icons.check,
                                size: 18,
                                color: scheme.onPrimary,
                              )
                            : null,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Units for weights, lengths, and volumes (KAN-182). Storage stays metric;
/// this only changes what is displayed and what the entry fields expect.
/// List or tiles on Home — see [HomeStyle].
class _HomeStylePicker extends ConsumerWidget {
  const _HomeStylePicker();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(homeStyleProvider);
    return ListTile(
      key: const ValueKey('home-style'),
      leading: const Icon(Icons.dashboard_outlined),
      title: const Text('Home layout'),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(selected.description),
          const SizedBox(height: 8),
          SegmentedButton<HomeStyle>(
            segments: [
              for (final s in HomeStyle.values)
                ButtonSegment(value: s, label: Text(s.label)),
            ],
            selected: {selected},
            onSelectionChanged: (s) =>
                ref.read(homeStyleProvider.notifier).set(s.first),
          ),
        ],
      ),
    );
  }
}

class _UnitsPicker extends ConsumerWidget {
  const _UnitsPicker();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(unitSystemProvider);
    return ListTile(
      leading: const Icon(Icons.straighten),
      title: const Text('Units'),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(selected.description),
          const SizedBox(height: 8),
          SegmentedButton<UnitSystem>(
            segments: [
              for (final u in UnitSystem.values)
                ButtonSegment(value: u, label: Text(u.label)),
            ],
            selected: {selected},
            onSelectionChanged: (s) =>
                ref.read(unitSystemProvider.notifier).setUnits(s.first),
          ),
        ],
      ),
    );
  }
}

/// For anyone the Undo banner is too quick for: see [keepUndoBannerProvider].
class _KeepUndoToggle extends ConsumerWidget {
  const _KeepUndoToggle();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final keep = ref.watch(keepUndoBannerProvider);
    return SwitchListTile(
      key: const ValueKey('keep-undo-banner'),
      secondary: const Icon(Icons.undo),
      title: const Text('Keep Undo on screen'),
      subtitle: Text(
        keep
            ? 'On — the Undo banner stays until you close it'
            : 'Off — the Undo banner goes after '
                  '${undoBannerDuration.inSeconds} seconds',
      ),
      value: keep,
      onChanged: ref.read(keepUndoBannerProvider.notifier).set,
    );
  }
}

/// Whether Home's feed button skips the "which kind" question.
///
/// On by default: a household that mostly gives bottles was answering the
/// same question every feed.
///
/// This switch is the only way back to the other kinds, so the subtitle
/// names them. Logging solids or breastfeeding means turning it off — a
/// deliberate trade of reach for a tap, and one nobody should have to
/// discover by hunting for a button that is not there.
class _BottleShortcutToggle extends ConsumerWidget {
  const _BottleShortcutToggle();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabled = ref.watch(bottleShortcutProvider);
    return SwitchListTile(
      secondary: Icon(FeedingFormat.typeIcon(FeedingType.bottle)),
      title: const Text('Skip feed type chooser'),
      subtitle: Text(
        enabled
            ? 'Home logs a bottle directly. Turn off to log solids or '
                  'breastfeeding.'
            : 'Home asks which kind of feed first',
      ),
      value: enabled,
      onChanged: (v) => ref.read(bottleShortcutProvider.notifier).set(v),
    );
  }
}

/// Whether Home has a pump row, whose icon logs a session
/// (KAN-181). On by default, since it is the only way to start a pump entry;
/// the subtitle spells out what turning it off costs.
class _PumpingActionToggle extends ConsumerWidget {
  const _PumpingActionToggle();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabled = ref.watch(showPumpingActionProvider);
    return SwitchListTile(
      secondary: const Icon(PumpingFormat.icon),
      title: const Text('Pumping'),
      subtitle: Text(
        enabled
            ? 'A pump row on Home — tap its icon to log one'
            : 'Hidden — turn on to log pump sessions',
      ),
      value: enabled,
      onChanged: (v) => ref.read(showPumpingActionProvider.notifier).set(v),
    );
  }
}

/// Whether Home has a sleep row. On by default; the subtitle says what the
/// row is for, and that turning it off keeps what was logged.
class _SleepToggle extends ConsumerWidget {
  const _SleepToggle();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabled = ref.watch(showSleepProvider);
    return SwitchListTile(
      key: const ValueKey('show-sleep'),
      secondary: const Icon(SleepFormat.icon),
      title: const Text('Sleep'),
      subtitle: Text(
        enabled
            ? 'A sleep row on Home — start and stop a sleep in one tap'
            : 'Hidden — sleeps already logged are kept',
      ),
      value: enabled,
      onChanged: (v) => ref.read(showSleepProvider.notifier).set(v),
    );
  }
}

/// Under the sleep switch, and only while it is on: with no sleep row there
/// is nowhere for the window to show.
class _WakeWindowToggle extends ConsumerWidget {
  const _WakeWindowToggle();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(showSleepProvider)) return const SizedBox.shrink();
    final enabled = ref.watch(showWakeWindowProvider);
    return SwitchListTile(
      key: const ValueKey('show-wake-window'),
      secondary: _indent,
      title: const Text('Wake windows'),
      subtitle: Text(
        enabled
            ? 'After a sleep, when the next one is usually due at their age'
            : 'Off — the sleep row only says when they woke',
      ),
      value: enabled,
      onChanged: (v) => ref.read(showWakeWindowProvider.notifier).set(v),
    );
  }
}

/// How wake windows are worked out, and the current baby's. Only while they
/// are switched on, as the switch's own line says what they are.
class _WakeWindowInfoTile extends ConsumerWidget {
  const _WakeWindowInfoTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(showSleepProvider) || !ref.watch(showWakeWindowProvider)) {
      return const SizedBox.shrink();
    }
    final baby = ref.watch(currentBabyProvider);
    final now = DateTime.now();
    return ListTile(
      key: const ValueKey('wake-window-info'),
      leading: _indent,
      title: const Text('How wake windows work'),
      subtitle: Text(wakeWindowSummary(baby, now)),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => showWakeWindowInfo(context, baby: baby, now: now),
    );
  }
}

class _FridgeToggle extends ConsumerWidget {
  const _FridgeToggle();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabled = ref.watch(showFridgeProvider);
    return SwitchListTile(
      secondary: const Icon(Icons.kitchen_outlined),
      title: const Text('Fridge bottle tracker'),
      subtitle: Text(
        enabled
            ? 'Track bottles stored in the fridge'
            : 'Hidden — bottles already saved are kept if you turn it back on',
      ),
      value: enabled,
      onChanged: (v) => ref.read(showFridgeProvider.notifier).set(v),
    );
  }
}

/// The household's two bottle sizes (see [BottleSizes]), under the fridge
/// switch and gone with it.
class _BottleSizesTile extends ConsumerWidget {
  const _BottleSizesTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(showFridgeProvider)) return const SizedBox.shrink();
    final sizes = ref.watch(bottleSizesProvider);
    final units = ref.watch(unitSystemProvider);
    return ListTile(
      key: const ValueKey('bottle-sizes'),
      leading: _indent,
      title: const Text('Bottle sizes'),
      subtitle: Text(
        'Small ${formatVolume(sizes.smallMl, units)} · '
        'large ${formatVolume(sizes.largeMl, units)}. A bottle with more '
        'than the small size holds is drawn as a large one.',
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => showDialog<void>(
        context: context,
        builder: (_) => _BottleSizesDialog(initial: sizes),
      ),
    );
  }
}

/// Common sizes to pick from, in millilitres: the small and large bottles
/// of the usual makes (Dr. Brown's 120/250, Avent 125/260, Tommee Tippee
/// 150/260, Comotomo and Medela 150/250). Any other size can be typed.
const _smallBottleChoices = [60.0, 120.0, 125.0, 150.0];
const _largeBottleChoices = [240.0, 250.0, 260.0, 300.0, 330.0];

class _BottleSizesDialog extends ConsumerStatefulWidget {
  const _BottleSizesDialog({required this.initial});

  final BottleSizes initial;

  @override
  ConsumerState<_BottleSizesDialog> createState() => _BottleSizesDialogState();
}

class _BottleSizesDialogState extends ConsumerState<_BottleSizesDialog> {
  late final _small = TextEditingController(
    text: formatMl(widget.initial.smallMl),
  );
  late final _large = TextEditingController(
    text: formatMl(widget.initial.largeMl),
  );

  @override
  void dispose() {
    _small.dispose();
    _large.dispose();
    super.dispose();
  }

  double? get _smallMl => double.tryParse(_small.text.trim());
  double? get _largeMl => double.tryParse(_large.text.trim());

  /// Why the pair cannot be saved, or null when it can.
  String? get _problem {
    final small = _smallMl;
    final large = _largeMl;
    if (small == null || small <= 0) return 'Enter the small size in ml';
    if (large == null || large <= 0) return 'Enter the large size in ml';
    if (large <= small) return 'The large size must be bigger than the small';
    return null;
  }

  Widget _size(
    String label,
    TextEditingController controller,
    List<double> choices,
  ) {
    final units = ref.watch(unitSystemProvider);
    final typed = double.tryParse(controller.text.trim());
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          key: ValueKey('bottle-size-${label.toLowerCase()}'),
          controller: controller,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: positiveDecimalInput,
          decoration: InputDecoration(
            labelText: label,
            suffixText: 'ml',
            helperText: units.isMetric || typed == null
                ? null
                : '${formatFlOz(typed)} fl oz',
            border: const OutlineInputBorder(),
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final ml in choices)
              ChoiceChip(
                label: Text(formatVolume(ml, units)),
                selected: typed == ml,
                onSelected: (_) =>
                    setState(() => controller.text = formatMl(ml)),
              ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final problem = _problem;
    return AlertDialog(
      title: const Text('Bottle sizes'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'What your two bottles hold, to the top mark. A bottle with '
              'more in it than the small one takes is drawn as a large one.',
            ),
            const SizedBox(height: 16),
            _size('Small', _small, _smallBottleChoices),
            const SizedBox(height: 16),
            _size('Large', _large, _largeBottleChoices),
            if (problem != null) ...[
              const SizedBox(height: 12),
              Text(
                problem,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey('bottle-sizes-save'),
          onPressed: problem != null
              ? null
              : () async {
                  await ref
                      .read(bottleSizesProvider.notifier)
                      .set(small: _smallMl!, large: _largeMl!);
                  if (context.mounted) Navigator.of(context).pop();
                },
          child: const Text('Save'),
        ),
      ],
    );
  }
}

/// Whether Home shows the drop-off button in the app bar (#53).
class _DropOffToggle extends ConsumerWidget {
  const _DropOffToggle();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabled = ref.watch(showDropOffProvider);
    return SwitchListTile(
      key: const ValueKey('show-drop-off'),
      secondary: const Icon(awayIcon),
      title: const Text('Drop-off'),
      subtitle: Text(
        enabled
            ? "A drop-off button in Home's bar for sitter or daycare time"
            : 'Hidden from Home — existing drop-offs are kept',
      ),
      value: enabled,
      onChanged: (v) => ref.read(showDropOffProvider.notifier).set(v),
    );
  }
}

/// How often the caregiver means to pump, which is what the Home row counts
/// down to.
///
/// Sits under the pumping toggle rather than in the reminder section below,
/// and disappears with it: that section is about the feed reminder, and this
/// setting has nothing to change while pumping is hidden.
///
/// Off unless asked for — see [pumpIntervalProvider] for why the feed
/// reminder's default does not carry over. The subtitle says what the choice
/// does to Home rather than restating the number in the dropdown beside it,
/// since "3 hr" next to "3 hr" tells nobody anything.
///
/// A countdown only, to be clear about what it is not: no notification is
/// sent. The choice follows the caregiver's account so their other devices
/// count to the same time, but unlike the feed interval below it nothing
/// server-side reads it, and nothing will push when a pump falls due.
class _PumpIntervalTile extends ConsumerWidget {
  const _PumpIntervalTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(showPumpingActionProvider)) return const SizedBox.shrink();
    final minutes = ref.watch(pumpIntervalProvider);

    return ListTile(
      leading: _indent,
      title: const Text('Pump interval'),
      subtitle: Text(
        minutes == 0
            ? 'Home shows when you last pumped, with no countdown'
            : 'Home counts down from the last session, and colors the row '
                  'as the next one comes due',
      ),
      trailing: DropdownButton<int>(
        // A stored value outside the list would leave the dropdown with no
        // matching item, which is an assertion rather than a shrug.
        value: pumpIntervalOptions.contains(minutes) ? minutes : 0,
        items: [
          for (final m in pumpIntervalOptions)
            DropdownMenuItem(
              value: m,
              child: Text(m == 0 ? 'Off' : _minutesLabel(m)),
            ),
        ],
        onChanged: (m) {
          if (m != null) ref.read(pumpIntervalProvider.notifier).setMinutes(m);
        },
      ),
    );
  }
}

//// Feed reminder configuration (KAN-133): predicted from recent intervals,
/// a fixed gap, or off.
class _ReminderSection extends ConsumerWidget {
  const _ReminderSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(reminderSettingsProvider);
    final notifier = ref.read(reminderSettingsProvider.notifier);
    final enabled = settings.mode != ReminderMode.off;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwitchListTile(
          secondary: const Icon(Icons.notifications_outlined),
          title: const Text('Feed reminder'),
          subtitle: Text(
            enabled
                ? 'Shows when the next feed is due on Home'
                : 'Off — Home only shows when they last fed',
          ),
          value: enabled,
          onChanged: (v) => notifier.setMode(
            v ? ReminderMode.fixedInterval : ReminderMode.off,
          ),
        ),
        if (enabled)
          ListTile(
            leading: _indent,
            title: const Text('Interval'),
            subtitle: const Text('Time after the last full feed'),
            trailing: DropdownButton<int>(
              value: settings.intervalMinutes,
              items: feedIntervalOptions
                  .map(
                    (m) => DropdownMenuItem(
                      value: m,
                      child: Text(_minutesLabel(m)),
                    ),
                  )
                  .toList(),
              onChanged: (m) {
                if (m != null) notifier.setIntervalMinutes(m);
              },
            ),
          ),
        if (enabled) const _RhythmInsight(),
        // Only offered while there is a reminder to give notice of: with the
        // mode off there is no due time and no chip, so this would be a
        // setting with nothing to change.
        if (enabled)
          ListTile(
            leading: _indent,
            title: const Text('Due-soon highlight'),
            subtitle: Text(
              settings.headsUpMinutes == 0
                  ? 'Home stays gray until a feed is due, then turns red'
                  : 'Home turns amber '
                        '${_minutesLabel(settings.headsUpMinutes)} before due',
            ),
            trailing: DropdownButton<int>(
              // A stored value outside the list would leave the dropdown with
              // no matching item, which is an assertion rather than a shrug.
              value: headsUpOptions.contains(settings.headsUpMinutes)
                  ? settings.headsUpMinutes
                  : defaultHeadsUpMinutes,
              items: [
                for (final m in headsUpOptions)
                  DropdownMenuItem(
                    value: m,
                    child: Text(m == 0 ? 'Off' : _minutesLabel(m)),
                  ),
              ],
              onChanged: (m) {
                if (m != null) notifier.setHeadsUpMinutes(m);
              },
            ),
          ),
        // Only with sleep switched on: without a sleep row nothing can be
        // running for a feed to wait on.
        if (enabled && ref.watch(showSleepProvider))
          SwitchListTile(
            key: const ValueKey('hold-feed-asleep'),
            secondary: _indent,
            title: const Text('Wait while asleep'),
            subtitle: Text(
              ref.watch(holdFeedWhileAsleepProvider)
                  ? 'A feed due during a sleep stays amber, '
                        '"when they wake", rather than turning red'
                  : 'A feed due during a sleep turns red as usual',
            ),
            value: ref.watch(holdFeedWhileAsleepProvider),
            onChanged: (v) =>
                ref.read(holdFeedWhileAsleepProvider.notifier).set(v),
          ),
        // Both of these only govern pushes sent by the reminder Cloud
        // Function. Until that is deployed and the build carries a VAPID key,
        // they are switches with nothing behind them — quiet hours especially,
        // which would promise "no reminders 10 PM – 7 AM" when no reminder can
        // arrive at any hour.
        if (backgroundRemindersAvailable) ...[
          const _PushToggle(),
          const _QuietHoursSection(),
        ],
      ],
    );
  }
}

/// The feed intervals the reminder offers.
const feedIntervalOptions = [90, 120, 150, 180, 210, 240, 300, 360];

/// The offered interval nearest [minutes]: what "set it to how they have
/// actually been feeding" can set, since the menu holds only these.
int nearestFeedInterval(int minutes) => feedIntervalOptions.reduce(
  (a, b) => (b - minutes).abs() < (a - minutes).abs() ? b : a,
);

/// A gap in minutes, spelled for a menu: "90 min", "3 hr", "3 hr 30 min".
///
/// Shared by the feed reminder and the pump interval. It was a static on the
/// reminder section until the pump tile wanted the same wording, and two
/// hours-and-minutes formatters would not have stayed the same wording for
/// long.
String _minutesLabel(int minutes) {
  final h = minutes ~/ 60;
  final m = minutes % 60;
  if (h == 0) return '$m min';
  return m == 0 ? '$h hr' : '$h hr $m min';
}

/// Quiet hours and the server-side reminder switch (KAN-167). Unlike the
/// device push toggle above, these are stored in Firestore because the
/// scheduled Cloud Function needs to read them when deciding whether to send.
class _QuietHoursSection extends ConsumerWidget {
  const _QuietHoursSection();

  /// Saves, stamping the caregiver's current UTC offset — the server has no
  /// other way to resolve what their local "10 PM" means.
  Future<void> _save(WidgetRef ref, NotificationPrefs prefs) async {
    await ref
        .read(notificationPrefsRepositoryProvider)
        ?.save(
          prefs.copyWith(
            timezoneOffsetMinutes: DateTime.now().timeZoneOffset.inMinutes,
          ),
        );
  }

  Future<void> _pickTime(
    BuildContext context,
    WidgetRef ref,
    NotificationPrefs prefs, {
    required bool isStart,
  }) async {
    final current = isStart ? prefs.quietStartMinutes : prefs.quietEndMinutes;
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: current ~/ 60, minute: current % 60),
    );
    if (picked == null) return;
    final minutes = picked.hour * 60 + picked.minute;
    await _save(
      ref,
      isStart
          ? prefs.copyWith(quietStartMinutes: minutes)
          : prefs.copyWith(quietEndMinutes: minutes),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs =
        ref.watch(notificationPrefsProvider).value ?? const NotificationPrefs();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwitchListTile(
          secondary: const Icon(Icons.bedtime_outlined),
          title: const Text('Quiet hours'),
          subtitle: Text(
            prefs.quietHoursEnabled
                ? 'No reminders ${prefs.quietWindowLabel}'
                : 'Reminders can arrive at any hour',
          ),
          value: prefs.quietHoursEnabled,
          onChanged: (v) => _save(ref, prefs.copyWith(quietHoursEnabled: v)),
        ),
        if (prefs.quietHoursEnabled)
          Padding(
            padding: const EdgeInsets.fromLTRB(56, 0, 16, 8),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () =>
                        _pickTime(context, ref, prefs, isStart: true),
                    child: Text(
                      'From ${NotificationPrefs.formatMinutes(prefs.quietStartMinutes)}',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton(
                    onPressed: () =>
                        _pickTime(context, ref, prefs, isStart: false),
                    child: Text(
                      'Until ${NotificationPrefs.formatMinutes(prefs.quietEndMinutes)}',
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// What the baby's actual rhythm has been, next to the interval the caregiver
/// picked (KAN-186).
///
/// The interval is theirs to set, but a baby's rhythm stretches as they grow
/// and nobody remembers to revisit a setting — so the app's job is to show
/// when the two have drifted apart, not to quietly re-time the reminder
/// itself.
class _RhythmInsight extends ConsumerWidget {
  const _RhythmInsight();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final rhythm = ref.watch(feedRhythmProvider);
    final typical = rhythm.typicalGapMinutes;
    final chosen = ref.watch(reminderSettingsProvider).intervalMinutes;

    // Only worth mentioning once it is a real difference rather than the
    // rhythm wobbling by a few minutes.
    final drifted = typical != null && (typical - chosen).abs() >= 30;

    return Padding(
      padding: const EdgeInsets.fromLTRB(56, 0, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Top-ups and solids do not reset the timer.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          if (typical != null) ...[
            const SizedBox(height: 4),
            Text(
              'Lately they have fed about every '
              '${TimelineFormat.interval(typical)} '
              '(${rhythm.samples} ${rhythm.samples == 1 ? 'gap' : 'gaps'}).',
              style: theme.textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w600,
                color: theme.colorScheme.onSurface,
              ),
            ),
          ],
          if (drifted) ...[
            const SizedBox(height: 4),
            Text(
              'Worth adjusting from ${TimelineFormat.interval(chosen)}.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.tertiary,
                fontWeight: FontWeight.w600,
              ),
            ),
            // The adjustment in one tap (#47), to the nearest interval the
            // menu offers. Not done for them: the interval stays theirs.
            if (nearestFeedInterval(typical) case final suggested
                when suggested != chosen) ...[
              const SizedBox(height: 8),
              FilledButton.tonal(
                key: const ValueKey('apply-rhythm'),
                onPressed: () => ref
                    .read(reminderSettingsProvider.notifier)
                    .setIntervalMinutes(suggested),
                child: Text('Set to ${_minutesLabel(suggested)}'),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

/// Opt-in for background push notifications (KAN-156). Registers this
/// device's FCM token; the actual pushes are sent by a scheduled Cloud
/// Function (see functions/ + README).
class _PushToggle extends ConsumerWidget {
  const _PushToggle();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabled = ref.watch(pushEnabledProvider);
    final uid = ref.watch(authStateProvider).value?.uid;
    // In an iPhone or iPad browser tab, iOS gives web push no way in at all:
    // only an app opened from the Home Screen can ask. A switch here would
    // ask, fail, and say "permission or setup" — so say what is needed.
    if (ref.watch(iosInstallHintProvider) != null) {
      return ListTile(
        leading: const Icon(Icons.notifications_active_outlined),
        title: const Text('Background reminders'),
        subtitle: const Text(
          'On iPhone and iPad, add $appName to your Home Screen first, then '
          'turn this on there.',
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => openInstallGuide(context),
      );
    }
    return SwitchListTile(
      secondary: const Icon(Icons.notifications_active_outlined),
      title: const Text('Background reminders'),
      subtitle: const Text(
        'Get notified when a feed is due, even with the app closed.',
      ),
      value: enabled,
      onChanged: (v) async {
        final ok = await ref.read(pushEnabledProvider.notifier).set(v, uid);
        if (context.mounted && v && !ok) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Notifications were not enabled (permission or setup).',
              ),
            ),
          );
        }
      },
    );
  }
}

/// The two deletes, folded away until they are asked for.
///
/// Both were sitting open in the list, a scroll away from Export and a
/// mis-tap away from a screen headed "Delete". Neither can actually destroy
/// anything without the baby's name or the account's email typed in by hand,
/// so the risk was never a one-tap loss — it was how ordinary they looked
/// among the settings around them.
///
/// Collapsed rather than moved somewhere else: they belong here, next to
/// Export, because taking the data out and taking it away are the two halves
/// of owning it. What they do not need is to be readable at a glance while
/// someone is looking for the units setting.
///
/// Not a lock or a second confirmation — the screens behind it already ask
/// for more than a tap, and a guard in front of a guard teaches people to
/// tap through both.
class _DangerZone extends ConsumerWidget {
  const _DangerZone();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isLocalMode = ref.watch(isLocalModeProvider);
    final error = Theme.of(context).colorScheme.error;

    return ExpansionTile(
      leading: Icon(Icons.delete_outline, color: error),
      title: Text(
        isLocalMode ? 'Delete local data' : 'Delete data or account',
        style: TextStyle(color: error),
      ),
      subtitle: const Text('Nothing in here can be undone'),
      // Shut on every visit, including one straight after it was opened: a
      // section that remembers being expanded is one that is open the next
      // time somebody scrolls past looking for something else.
      initiallyExpanded: false,
      children: [
        const _DeleteDataTile(),
        if (isLocalMode)
          const _ClearAllLocalTile()
        else
          const _DeleteAccountTile(),
      ],
    );
  }
}

/// The way to delete a baby and everything logged under it (#28).
///
/// Beside Export deliberately. They are the two halves of owning the data —
/// take it out, or take it away — and a delete offered on its own is only
/// the half that cannot be undone.
class _DeleteDataTile extends ConsumerWidget {
  const _DeleteDataTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final baby = ref.watch(currentBabyProvider);
    final error = Theme.of(context).colorScheme.error;

    return ListTile(
      leading: Icon(Icons.delete_forever_outlined, color: error),
      title: Text('Delete data', style: TextStyle(color: error)),
      subtitle: Text(
        baby == null
            ? 'No baby selected'
            : 'Permanently remove ${baby.name} and every entry',
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: baby == null
          ? null
          : () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => DeleteBabyScreen(baby: baby),
              ),
            ),
    );
  }
}

/// Deleting the account itself (#28, scope B).
///
/// A second row rather than a choice inside the first: deleting one baby and
/// closing the account are different enough that being asked which one you
/// meant, after arriving, is worse than being asked before.
class _DeleteAccountTile extends StatelessWidget {
  const _DeleteAccountTile();

  @override
  Widget build(BuildContext context) {
    final error = Theme.of(context).colorScheme.error;

    return ListTile(
      leading: Icon(Icons.person_off_outlined, color: error),
      title: Text('Delete account', style: TextStyle(color: error)),
      subtitle: const Text(
        'Everything you own, your settings, and your sign-in',
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const DeleteAccountScreen()),
      ),
    );
  }
}

/// Wipes all local-only babies and logs stored in this browser (#85).
class _ClearAllLocalTile extends ConsumerWidget {
  const _ClearAllLocalTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final error = Theme.of(context).colorScheme.error;
    return ListTile(
      key: const ValueKey('settings-clear-local'),
      leading: Icon(Icons.delete_sweep_outlined, color: error),
      title: Text('Delete all local data', style: TextStyle(color: error)),
      subtitle: const Text('Remove every baby and entry stored on this device'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () async {
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Delete all local data?'),
            content: const Text(
              'Every baby profile and logged entry saved on this device will '
              'be permanently deleted. Export CSV/PDF first if you want a '
              'copy.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: error),
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: const Text('Delete all'),
              ),
            ],
          ),
        );
        if (confirmed != true) return;
        await ref.read(localDocumentStoreProvider).clearAll();
        await ref.read(localModeProvider.notifier).disable();
      },
    );
  }
}
