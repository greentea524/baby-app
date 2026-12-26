import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/accessibility/page_title.dart';
import '../../core/app_info.dart';
import '../../core/theme/theme_mode_provider.dart';
import '../../core/web/browser_env.dart';
import '../../core/web/install_hint.dart';

/// Browser facts read once for this session. Overridden in tests.
final browserEnvProvider = Provider<BrowserEnv?>((ref) => readBrowserEnv());

/// The Add to Home Screen hint for this device, or null when there is
/// none to give — anywhere but an iPhone or iPad browser tab.
///
/// Read once: whether the page was opened from the Home Screen does not
/// change while it is open. Overridden in tests.
final iosInstallHintProvider = Provider<IosInstallHint?>((ref) {
  final env = ref.watch(browserEnvProvider);
  if (env == null) return null;
  return iosInstallHint(
    userAgent: env.userAgent,
    maxTouchPoints: env.maxTouchPoints,
    standalone: env.standalone,
  );
});

/// Device family detected for the current browser, used to pick the initial
/// tab in [InstallGuideScreen] and tailor the login-screen install button.
final installPlatformProvider = Provider<InstallPlatform>((ref) {
  final env = ref.watch(browserEnvProvider);
  if (env == null) return InstallPlatform.ios;
  return detectInstallPlatform(
    userAgent: env.userAgent,
    maxTouchPoints: env.maxTouchPoints,
  );
});

/// Whether the web app is already running in standalone (installed) mode.
final isStandaloneAppProvider = Provider<bool>(
  (ref) => ref.watch(browserEnvProvider)?.standalone ?? false,
);

const _dismissedKey = 'install_hint_dismissed';

/// Whether Home's banner has been put away on this device.
///
/// Per device, in local storage, because "add it to *this* phone's Home
/// Screen" is about this phone. Settings keeps a way back to the guide.
final installBannerDismissedProvider =
    NotifierProvider<InstallBannerDismissed, bool>(InstallBannerDismissed.new);

class InstallBannerDismissed extends Notifier<bool> {
  @override
  bool build() =>
      ref.read(sharedPreferencesProvider).getBool(_dismissedKey) ?? false;

  Future<void> dismiss() async {
    state = true;
    await ref.read(sharedPreferencesProvider).setBool(_dismissedKey, true);
  }
}

void openInstallGuide(BuildContext context) => Navigator.of(
  context,
).push(MaterialPageRoute<void>(builder: (_) => const InstallGuideScreen()));

/// The prompt to add the app to the Home Screen, for an iPhone or iPad
/// browser tab. Nothing anywhere else.
///
/// On the login screen it cannot be dismissed, and says to do it *before*
/// signing in: an app added to the Home Screen keeps its own storage, apart
/// from Safari's, so signing in here first only means signing in twice.
/// On Home it can be put away, for whoever prefers the tab.
class InstallBanner extends ConsumerWidget {
  const InstallBanner({super.key, this.beforeSignIn = false});

  final bool beforeSignIn;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hint = ref.watch(iosInstallHintProvider);
    if (hint == null) return const SizedBox.shrink();
    if (!beforeSignIn && ref.watch(installBannerDismissedProvider)) {
      return const SizedBox.shrink();
    }

    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final why = hint.notificationsSupported
        ? 'It opens full screen, works offline, and can send feed reminders '
              '— which it cannot do from a browser tab.'
        : 'It opens full screen and works offline.';

    return Card(
      margin: beforeSignIn
          ? EdgeInsets.zero
          : const EdgeInsets.fromLTRB(16, 8, 16, 0),
      color: scheme.tertiaryContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.add_to_home_screen,
                  color: scheme.onTertiaryContainer,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    beforeSignIn
                        ? 'Add $appName to your Home Screen first, then sign '
                              'in from there. $why'
                        : 'Add $appName to your Home Screen. $why',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onTertiaryContainer,
                    ),
                  ),
                ),
              ],
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (!beforeSignIn)
                  TextButton(
                    onPressed: () => ref
                        .read(installBannerDismissedProvider.notifier)
                        .dismiss(),
                    child: const Text('Not now'),
                  ),
                TextButton(
                  onPressed: () => openInstallGuide(context),
                  child: const Text('Show me how'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Step-by-step browser install guide for iPhone & iPad, Android, and desktop.
///
/// Opens on whichever device the person is currently using, and lets them
/// switch tabs to see instructions for another caregiver's phone or tablet.
class InstallGuideScreen extends ConsumerStatefulWidget {
  const InstallGuideScreen({super.key, this.initialPlatform});

  final InstallPlatform? initialPlatform;

  @override
  ConsumerState<InstallGuideScreen> createState() => _InstallGuideScreenState();
}

class _InstallGuideScreenState extends ConsumerState<InstallGuideScreen> {
  late InstallPlatform _platform;

  @override
  void initState() {
    super.initState();
    _platform =
        widget.initialPlatform ??
        (ref.read(iosInstallHintProvider) != null
            ? InstallPlatform.ios
            : ref.read(installPlatformProvider));
  }

  List<_Step> _iosSteps(IosInstallHint hint) => switch (hint.browser) {
    IosBrowser.inApp => const [
      _Step(
        icon: Icons.open_in_new,
        text:
            'This page is open inside another app, which cannot add it to '
            'your Home Screen. Tap that app\'s menu (often ••• or the '
            'compass) and choose Open in Safari.',
      ),
      _Step(
        icon: Icons.ios_share,
        text: 'In Safari, tap the Share button in the toolbar.',
      ),
      _addStep,
      _confirmStep,
      _openStep,
    ],
    IosBrowser.otherBrowser => const [
      _Step(
        icon: Icons.ios_share,
        text:
            'Tap the Share button — in Chrome and Edge it is at the top '
            'right, next to the address. In Firefox, open the menu first.',
      ),
      _addStep,
      _confirmStep,
      _openStep,
    ],
    IosBrowser.safari => const [
      _Step(
        icon: Icons.ios_share,
        text:
            'Tap the Share button: the square with an arrow pointing up. '
            'On iPhone it is in the bar at the bottom (tap ••• first if '
            'you only see the address); on iPad, at the top.',
      ),
      _addStep,
      _confirmStep,
      _openStep,
    ],
  };

  List<_Step> _androidSteps(AndroidBrowser browser) => switch (browser) {
    AndroidBrowser.inApp => const [
      _Step(
        icon: Icons.open_in_new,
        text:
            'This page is open inside another app. Tap the menu (⋮) in the '
            'corner and choose Open in Chrome first.',
      ),
      _androidMenuStep,
      _androidInstallStep,
      _androidOpenStep,
    ],
    AndroidBrowser.samsung => const [
      _Step(
        icon: Icons.menu,
        text:
            'In Samsung Internet, tap the Install icon in the address bar, '
            'or open the menu (≡) at the bottom right.',
      ),
      _Step(
        icon: Icons.add_to_home_screen,
        text: 'Tap Add page to, then choose Home screen and confirm Add.',
      ),
      _androidOpenStep,
    ],
    AndroidBrowser.firefox => const [
      _Step(
        icon: Icons.more_vert,
        text: 'In Firefox, tap the menu button (⋮) next to the address bar.',
      ),
      _Step(
        icon: Icons.install_mobile,
        text: 'Tap Install (or Add to Home screen) and confirm Add.',
      ),
      _androidOpenStep,
    ],
    AndroidBrowser.chromeOrEdge => const [
      _Step(
        icon: Icons.language,
        text: 'Open $appName in Chrome, Edge, or Samsung Internet.',
      ),
      _androidMenuStep,
      _androidInstallStep,
      _androidOpenStep,
    ],
  };

  List<_Step> _desktopSteps({required bool safariFirst}) {
    const chromeEdge = _Step(
      icon: Icons.install_desktop,
      text:
          'In Chrome or Edge (Mac, Windows, or Chromebook), click the '
          'Install icon on the right side of the address bar — or open the '
          'browser menu (⋮ / ⋯) and choose Install $appName.',
    );
    const macSafari = _Step(
      icon: Icons.dock,
      text:
          'In Safari on Mac, open File → Add to Dock… in the top menu bar, '
          'then click Add.',
    );
    const launch = _Step(
      icon: Icons.child_care,
      text:
          'Confirm Install, then open $appName from your Dock, Start menu, '
          'or desktop shortcut in its own window.',
    );
    return safariFirst
        ? const [macSafari, chromeEdge, launch]
        : const [chromeEdge, macSafari, launch];
  }

  @override
  Widget build(BuildContext context) {
    final env = ref.watch(browserEnvProvider);
    final iosHint =
        ref.watch(iosInstallHintProvider) ??
        // Reached from somewhere that is not an iOS tab — Settings on an
        // app already added, or someone checking steps for a partner's iPhone.
        const IosInstallHint(
          browser: IosBrowser.safari,
          notificationsSupported: true,
        );
    final androidBrowser = env != null && env.userAgent.contains('Android')
        ? detectAndroidBrowser(env.userAgent)
        : AndroidBrowser.chromeOrEdge;
    final safariDesktop =
        env != null &&
        isDesktopSafari(env.userAgent, maxTouchPoints: env.maxTouchPoints);
    final theme = Theme.of(context);

    final steps = switch (_platform) {
      InstallPlatform.ios => _iosSteps(iosHint),
      InstallPlatform.android => _androidSteps(androidBrowser),
      InstallPlatform.desktop => _desktopSteps(safariFirst: safariDesktop),
    };

    final notes = switch (_platform) {
      InstallPlatform.ios => [
        iosHint.notificationsSupported
            ? 'Feed reminders only work in the app opened from the Home '
                  'Screen. Turn them on there, in Settings.'
            : 'This iPhone is on a version of iOS before 16.4, which '
                  'cannot send notifications from a web app. Update iOS '
                  'to get feed reminders.',
        'The Home Screen app is kept separate from Safari, so you sign '
            'in once more there. Everything you have logged is already '
            'saved to your account and will be waiting.',
        if (iosHint.browser == IosBrowser.safari)
          'Using Chrome or Edge on iPhone? Tap the Share icon at the top '
              'right next to the address bar instead.',
        'If you don\'t see Add to Home Screen, scroll down the Share '
            'menu, or tap Edit Actions to add it.',
      ],
      InstallPlatform.android => const [
        'Opens full screen with its own icon and keeps working offline '
            'after the first load.',
        'Long-press the $appName icon on your Home Screen anytime for a '
            'one-tap Log feed shortcut.',
        'Using Samsung Internet or Firefox? Open the browser menu (≡ or ⋮) '
            'and choose Add page to → Home screen, or Install.',
      ],
      InstallPlatform.desktop => const [
        'Runs in its own standalone window without browser tabs — handy '
            'for keeping Nursery Mode up on a laptop or shared screen.',
        'Works offline and stays synced with phones and tablets signed '
            'into the same household.',
      ],
    };

    return Scaffold(
      appBar: AppBar(
        title: PageTitle(
          _platform == InstallPlatform.desktop
              ? 'Install $appName'
              : 'Add to Home Screen',
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            '$appName installs straight from your browser — there is nothing '
            'to download from the App Store or Google Play.',
            style: theme.textTheme.bodyLarge,
          ),
          const SizedBox(height: 16),
          SegmentedButton<InstallPlatform>(
            key: const ValueKey('install-platform-selector'),
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(
                value: InstallPlatform.ios,
                label: Text('iPhone & iPad'),
              ),
              ButtonSegment(
                value: InstallPlatform.android,
                label: Text('Android'),
              ),
              ButtonSegment(
                value: InstallPlatform.desktop,
                label: Text('Desktop'),
              ),
            ],
            selected: {_platform},
            onSelectionChanged: (selection) =>
                setState(() => _platform = selection.first),
          ),
          const SizedBox(height: 20),
          for (final (i, step) in steps.indexed) step.build(context, i + 1),
          const SizedBox(height: 8),
          const Divider(),
          const SizedBox(height: 8),
          Text('Good to know', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          for (final note in notes) _Note(note),
        ],
      ),
    );
  }
}

const _addStep = _Step(
  icon: Icons.add_box_outlined,
  text: 'Scroll down the list and tap Add to Home Screen.',
);

const _confirmStep = _Step(
  icon: Icons.check,
  text:
      'Make sure Open as Web App is on, if you see it, then tap Add in '
      'the top corner.',
);

const _openStep = _Step(
  icon: Icons.child_care,
  text:
      'Close the browser and open $appName from its new icon on your Home '
      'Screen.',
);

const _androidMenuStep = _Step(
  icon: Icons.more_vert,
  text:
      'Tap the Install prompt if the browser offers it, or tap the menu '
      'button (⋮) in the top right.',
);

const _androidInstallStep = _Step(
  icon: Icons.add_to_home_screen,
  text: 'Tap Install app (or Add to Home screen), then confirm Install.',
);

const _androidOpenStep = _Step(
  icon: Icons.child_care,
  text: 'Open $appName from its new icon on your Home Screen or app drawer.',
);

class _Step {
  const _Step({required this.icon, required this.text});

  final IconData icon;
  final String text;

  Widget build(BuildContext context, int number) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 14,
            backgroundColor: scheme.primary,
            foregroundColor: scheme.onPrimary,
            child: Text('$number', style: const TextStyle(fontSize: 14)),
          ),
          const SizedBox(width: 12),
          Expanded(child: Text(text, style: theme.textTheme.bodyLarge)),
          const SizedBox(width: 12),
          // The icon they will be hunting for on screen, beside the words.
          Icon(icon, color: scheme.primary),
        ],
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.info_outline,
            size: 18,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: theme.textTheme.bodyMedium)),
        ],
      ),
    );
  }
}
