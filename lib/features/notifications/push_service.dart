import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/auth_providers.dart';
import '../../core/theme/theme_mode_provider.dart';
import '../../data/repositories/repository_providers.dart';

/// Web Push (VAPID) public key, from Firebase console → Project settings →
/// Cloud Messaging → "Web Push certificates". Required to mint web push
/// tokens. Supply at build time: `--dart-define=VAPID_KEY=...`.
const kWebPushVapidKey = String.fromEnvironment('VAPID_KEY');

/// Whether this build can actually deliver a background reminder.
///
/// Two things have to be true, and neither is the app's to arrange: the build
/// carries a VAPID key, and the scheduled Cloud Function in `functions/` has
/// been deployed. Without them a caregiver can switch "Background reminders"
/// on, grant notification permission, register a token — and never receive
/// anything, with no error to explain why.
///
/// The key stands in for both because it is the one the app can see, and
/// building with it is part of the same setup as the deploy (see the README).
/// Settings hides the reminder switches while this is false rather than
/// offering controls that quietly do nothing.
bool get backgroundRemindersAvailable => kWebPushVapidKey.isNotEmpty;

/// How long since the reminder function last ran before it no longer counts
/// as running. It runs every 15 minutes, so an hour is three missed runs.
const remindersStaleAfter = Duration(hours: 1);

/// Whether the reminder function counts as running, given when it last
/// stamped `status/reminders`.
bool remindersRunning(DateTime? lastRunAt, DateTime now) =>
    lastRunAt != null && now.difference(lastRunAt) < remindersStaleAfter;

/// When the reminder function last ran, or null if it never has — as on a
/// project not yet on the Blaze plan, where it cannot be deployed.
final remindersLastRunProvider = StreamProvider<DateTime?>((ref) {
  if (ref.watch(authStateProvider).value == null) return Stream.value(null);
  return ref
      .watch(firestoreProvider)
      .collection('status')
      .doc('reminders')
      .snapshots()
      .map((s) => (s.data()?['lastRunAt'] as Timestamp?)?.toDate());
});

/// Whether a reminder switched on here would actually arrive: this build
/// can mint a push token, and the function is running to send it.
///
/// Settings offers the reminder switches only while this is true. Until
/// then, rather than a switch that quietly does nothing, it says they are
/// on their way — and they turn up by themselves once the function is
/// deployed, with no new build of the app.
final remindersLiveProvider = Provider<bool>(
  (ref) =>
      backgroundRemindersAvailable &&
      remindersRunning(
        ref.watch(remindersLastRunProvider).value,
        DateTime.now(),
      ),
);

/// Registers this device for push and records its FCM token so the reminder
/// Cloud Function (KAN-156) can target the caregiver. Tokens live at
/// `fcmTokens/{token}` keyed by uid.
class PushService {
  PushService(this._messaging, this._firestore);

  final FirebaseMessaging _messaging;
  final FirebaseFirestore _firestore;

  String? get _vapid => kWebPushVapidKey.isEmpty ? null : kWebPushVapidKey;

  /// Requests permission and stores the token. Returns false if the user
  /// declined or no token could be obtained (e.g. VAPID key missing).
  Future<bool> enable(String uid) async {
    final settings = await _messaging.requestPermission();
    if (settings.authorizationStatus == AuthorizationStatus.denied) {
      return false;
    }
    final token = await _messaging.getToken(vapidKey: _vapid);
    if (token == null) return false;
    await _firestore.collection('fcmTokens').doc(token).set({
      'uid': uid,
      'platform': kIsWeb ? 'web' : defaultTargetPlatform.name,
      'updatedAt': FieldValue.serverTimestamp(),
    });
    return true;
  }

  Future<void> disable() async {
    final token = await _messaging.getToken(vapidKey: _vapid);
    if (token != null) {
      await _firestore.collection('fcmTokens').doc(token).delete();
    }
    await _messaging.deleteToken();
  }
}

final pushServiceProvider = Provider<PushService>((ref) {
  return PushService(FirebaseMessaging.instance, ref.watch(firestoreProvider));
});

const _pushEnabledKey = 'push_enabled';

/// Whether the user opted into background push. Persisted; toggling it
/// registers/unregisters the device token.
final pushEnabledProvider = NotifierProvider<PushEnabledNotifier, bool>(
  PushEnabledNotifier.new,
);

class PushEnabledNotifier extends Notifier<bool> {
  @override
  bool build() =>
      ref.read(sharedPreferencesProvider).getBool(_pushEnabledKey) ?? false;

  /// Enables or disables push. Returns false if enabling was refused (e.g.
  /// permission denied) so the UI can reflect the real state.
  Future<bool> set(bool value, String? uid) async {
    final push = ref.read(pushServiceProvider);
    var effective = value;
    if (value) {
      effective = uid != null && await push.enable(uid);
    } else {
      await push.disable();
    }
    state = effective;
    await ref
        .read(sharedPreferencesProvider)
        .setBool(_pushEnabledKey, effective);
    return effective;
  }
}
