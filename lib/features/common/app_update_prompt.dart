import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/theme_mode_provider.dart';
import '../../core/web/app_update.dart' as platform;

/// The browser's side of an update, and the time. Injectable for tests.
class AppUpdatePlatform {
  const AppUpdatePlatform({
    this.onReady = platform.onAppUpdateReady,
    this.apply = platform.applyAppUpdate,
    this.now = DateTime.now,
  });

  /// Registers a callback for when a new version is waiting.
  final void Function(void Function() ready) onReady;

  /// Switches to the newest version, reloading the page into it.
  final void Function() apply;

  final DateTime Function() now;
}

final appUpdatePlatformProvider = Provider<AppUpdatePlatform>(
  (ref) => const AppUpdatePlatform(),
);

/// Whether a newer version of the web app is downloaded and waiting.
final appUpdateProvider = NotifierProvider<AppUpdate, bool>(AppUpdate.new);

class AppUpdate extends Notifier<bool> {
  static const _reloadedAtKey = 'app_update_reloaded_at';

  /// How long after a reload the next version keeps quiet.
  ///
  /// Several changes often go out in one afternoon, and each is a new
  /// version: asked about every one, people reloaded over and over. This
  /// makes it one reload for the lot. The later ones still download, and take
  /// over the next time the app is opened from closed; Settings has them
  /// sooner, for whoever wants to see one now.
  static const quiet = Duration(hours: 12);

  @override
  bool build() {
    var waiting = false;
    var built = false;
    ref.read(appUpdatePlatformProvider).onReady(() {
      waiting = true;
      // Called at once, while this is still being built, if one is waiting
      // already.
      if (built && ref.mounted) state = true;
    });
    built = true;
    return waiting;
  }

  /// How much of [quiet] is left. Zero when it is fine to ask.
  Duration get quietLeft {
    final at = ref.read(sharedPreferencesProvider).getInt(_reloadedAtKey);
    if (at == null) return Duration.zero;
    final since = ref
        .read(appUpdatePlatformProvider)
        .now()
        .difference(DateTime.fromMillisecondsSinceEpoch(at));
    // Negative when the clock has been put back since: ask, rather than
    // keep quiet for who knows how long.
    if (since.isNegative || since >= quiet) return Duration.zero;
    return quiet - since;
  }

  /// Switches to the newest version, and says so: finding and downloading it
  /// can take a few seconds, and a button that seemed to do nothing would be
  /// pressed again.
  Future<void> reload(ScaffoldMessengerState messenger) async {
    final platform = ref.read(appUpdatePlatformProvider);
    // A snack bar's own button closes the one on screen after calling this.
    // Shown before that, this message could be the one it closed.
    await Future<void>.value();
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('Getting the newest version…'),
          duration: Duration(seconds: 20),
        ),
      );
    // Before the page goes, which is what reads it back.
    await ref
        .read(sharedPreferencesProvider)
        .setInt(_reloadedAtKey, platform.now().millisecondsSinceEpoch);
    platform.apply();
  }
}

/// Says when a new version of the web app is ready, and switches to it.
///
/// The app opens from its own saved copy so it works with no signal (#34),
/// so a deploy reaches an open app as a download in the background rather
/// than on the next load. Without this the app would go on running the old
/// version until some reload nobody knew to do.
///
/// Asked rather than done: switching reloads the page, and a reload in the
/// middle of typing a note would lose it. And asked once for several versions
/// in a row, not for each: see [AppUpdate.quiet].
class AppUpdatePrompt extends ConsumerStatefulWidget {
  const AppUpdatePrompt({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<AppUpdatePrompt> createState() => _AppUpdatePromptState();
}

class _AppUpdatePromptState extends ConsumerState<AppUpdatePrompt>
    with WidgetsBindingObserver {
  bool _shown = false;
  Timer? _later;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ref.listenManual(appUpdateProvider, (_, waiting) {
      if (waiting) _announce();
    }, fireImmediately: true);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // A phone stops the clock of an app in the background, so a timer set
    // hours ago has not run down. Coming back is when to look again.
    if (state != AppLifecycleState.resumed) return;
    if (ref.read(appUpdateProvider)) _announce();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _later?.cancel();
    super.dispose();
  }

  void _announce() {
    if (_shown || !mounted) return;
    _later?.cancel();
    final wait = ref.read(appUpdateProvider.notifier).quietLeft;
    if (wait > Duration.zero) {
      _later = Timer(wait, _announce);
      return;
    }
    _shown = true;
    // After the frame: this can be called while the tree is being built,
    // and a snack bar cannot be shown from inside a build. And a frame asked
    // for, since the call usually comes from the browser while the app sits
    // idle drawing nothing — and an idle app has no next frame to wait for.
    WidgetsBinding.instance.scheduleFrame();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      messenger.showSnackBar(
        SnackBar(
          content: const Text('A new version of the app is ready'),
          // Until it is acted on or closed: it is the only time it is said.
          duration: const Duration(days: 1),
          showCloseIcon: true,
          action: SnackBarAction(
            label: 'Reload',
            onPressed: () =>
                ref.read(appUpdateProvider.notifier).reload(messenger),
          ),
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// "Newer version ready · Reload", for Settings: nothing while there is none.
///
/// The way to a version the prompt is keeping quiet about.
class AppUpdateButton extends ConsumerWidget {
  const AppUpdateButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(appUpdateProvider)) return const SizedBox.shrink();
    return Center(
      child: TextButton.icon(
        key: const ValueKey('app-update-now'),
        onPressed: () => ref
            .read(appUpdateProvider.notifier)
            .reload(ScaffoldMessenger.of(context)),
        icon: const Icon(Icons.refresh),
        label: const Text('Newer version ready · Reload'),
      ),
    );
  }
}
