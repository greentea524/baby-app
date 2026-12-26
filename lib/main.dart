import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/accessibility/focus_ring.dart';
import 'core/accessibility/page_title.dart';
import 'core/app_check.dart';
import 'core/auth/auth_domain.dart';
import 'core/launch_action.dart';
import 'core/layout/content_width.dart';
import 'core/local_mode.dart';
import 'core/router/app_router.dart';
import 'core/theme/app_accent.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/theme_mode_provider.dart';
import 'core/web/loading_screen.dart';
import 'data/local/local_document_store.dart';
import 'data/local/local_persistence.dart';
import 'data/repositories/repository_providers.dart';
import 'features/away/auto_feed.dart';
import 'features/common/app_update_prompt.dart';
import 'firebase_options.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp(
    options: sameOriginAuth(DefaultFirebaseOptions.currentPlatform),
  );

  // Attaches App Check attestation tokens to Firestore/Auth requests when a
  // site key is supplied at build time (#78); clean no-op otherwise.
  await activateAppCheck();

  // Offline persistence: caches Firestore data locally (IndexedDB on web)
  // so the PWA works offline and syncs on reconnect.
  //
  // Writes queue rather than fail, but their futures stay pending until the
  // server acknowledges them — which is why nothing in the UI awaits a write
  // before closing. See `features/common/save_and_close.dart` (#21).
  FirebaseFirestore.instance.settings = const Settings(
    persistenceEnabled: true,
    cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED,
  );

  final prefs = await SharedPreferences.getInstance();
  final localStore = LocalDocumentStore(createLocalPersistence(prefs));
  await localStore.ensureLoaded();

  // A PWA shortcut launches at e.g. /?action=feed (KAN-166).
  final launchAction = Uri.base.queryParameters['action'];

  runApp(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        localDocumentStoreProvider.overrideWithValue(localStore),
        initialLaunchActionProvider.overrideWithValue(launchAction),
      ],
      child: const BabyApp(),
    ),
  );

  // On the web Flutter describes the app to a screen reader only once someone
  // has found and pressed a hidden "Enable accessibility" button. Until then
  // there is nothing on the page to read, so it is on from the start. Phones'
  // own apps ask for it by themselves when a screen reader is running.
  if (kIsWeb) SemanticsBinding.instance.ensureSemantics();

  // Everything above this line happens behind the HTML loading screen: the
  // engine boot, then Firebase and the stored preferences awaited here. Take
  // it down only once there is a real frame behind it.
  WidgetsBinding.instance.addPostFrameCallback((_) => dismissLoadingScreen());
}

class BabyApp extends ConsumerWidget {
  const BabyApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Kept alive without rebuilding the app when it finishes.
    ref.listen(retiredDataCleanupProvider, (_, _) {});
    // So the other caregivers see this one's name.
    ref.listen(memberNameSyncProvider, (_, _) {});
    // Logs feeds while the baby is away, on whichever device is open.
    ref.watch(autoFeederProvider);
    final router = ref.watch(routerProvider);
    final themeMode = ref.watch(themeModeProvider);
    final seed = ref.watch(accentProvider).seed;

    return PageTitles(
      child: MaterialApp.router(
        onGenerateTitle: PageTitles.of,
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(seed),
        darkTheme: AppTheme.dark(seed),
        themeMode: themeMode,
        routerConfig: router,
        // Every route, and every sheet and dialog opened inside one.
        builder: (context, child) => FocusRing(
          child: AppUpdatePrompt(
            child: ContentWidth(child: child ?? const SizedBox()),
          ),
        ),
      ),
    );
  }
}
