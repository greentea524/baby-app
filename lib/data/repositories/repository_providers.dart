import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/app_env.dart';
import '../../core/auth/auth_providers.dart';
import '../../core/local_mode.dart';
// sharedPreferencesProvider lives with the theme provider (both are prefs-backed).
import '../../core/theme/theme_mode_provider.dart';
import '../../features/common/sync_notice.dart';
import '../../features/fridge/fridge_order.dart';
import '../local/local_repositories.dart';
import '../models/baby.dart';
import '../models/baby_event.dart';
import '../models/care_stay.dart';
import '../models/caregiver_invite.dart';
import '../models/daily_check.dart';
import '../models/diaper_event.dart';
import '../models/feeding_event.dart';
import '../models/fridge_bottle.dart';
import '../models/fridge_log_entry.dart';
import '../models/appointment.dart';
import '../models/growth_measurement.dart';
import '../models/notification_prefs.dart';
import '../models/medication_event.dart';
import '../models/pumping_event.dart';
import '../models/sleep_event.dart';
import 'appointments_repository.dart';
import 'account_data.dart';
import 'baby_data.dart';
import 'babies_repository.dart';
import 'checks_repository.dart';
import 'stays_repository.dart';
import 'diaper_repository.dart';
import 'event_repository.dart';
import 'feeding_repository.dart';
import 'fridge_repository.dart';
import 'growth_repository.dart';
import 'notification_prefs_repository.dart';
import 'medication_repository.dart';
import 'pumping_repository.dart';
import 'sleep_repository.dart';

final firestoreProvider = Provider<FirebaseFirestore>((ref) {
  return FirebaseFirestore.instance;
});

/// Null until a user is signed in (or local-only mode is active). Downstream
/// providers guard on this so no Firestore query ever runs without an
/// authenticated, scoped uid.
final babiesRepositoryProvider = Provider<BabiesRepository?>((ref) {
  final user = ref.watch(authStateProvider).value;
  if (user != null) {
    return BabiesRepository(ref.watch(firestoreProvider), user.uid);
  }
  if (ref.watch(isLocalModeProvider)) {
    return LocalBabiesRepository(
      ref.watch(localDocumentStoreProvider),
      localCaregiverUid,
    );
  }
  return null;
});

final babiesStreamProvider = StreamProvider<List<Baby>>((ref) {
  final repo = ref.watch(babiesRepositoryProvider);
  if (repo == null) return Stream.value(const []);
  return repo.watchBabies();
});

const _selectedBabyKey = 'selected_baby_id';

/// The user's chosen baby, persisted across sessions (KAN-135). Null means
/// "no explicit choice yet" — [currentBabyProvider] then falls back to the
/// first baby.
final selectedBabyIdProvider = NotifierProvider<SelectedBabyNotifier, String?>(
  SelectedBabyNotifier.new,
);

class SelectedBabyNotifier extends Notifier<String?> {
  @override
  String? build() =>
      ref.read(sharedPreferencesProvider).getString(_selectedBabyKey);

  Future<void> select(String id) async {
    state = id;
    await ref.read(sharedPreferencesProvider).setString(_selectedBabyKey, id);
  }
}

/// The baby currently being logged against: the selected one if it still
/// exists, otherwise the first baby (or null when there are none). Every
/// per-baby repository scopes to this, so switching re-points all data.
final currentBabyProvider = Provider<Baby?>((ref) {
  final babies = ref.watch(babiesStreamProvider).value ?? const [];
  if (babies.isEmpty) return null;
  final selectedId = ref.watch(selectedBabyIdProvider);
  return babies.firstWhere(
    (b) => b.id == selectedId,
    orElse: () => babies.first,
  );
});

/// Feeding repository scoped to the current uid + current baby. Null when
/// signed out or no baby exists yet, so UI can guard cleanly.
final feedingRepositoryProvider = Provider<FeedingRepository?>((ref) {
  final baby = ref.watch(currentBabyProvider);
  if (baby == null) return null;
  final user = ref.watch(authStateProvider).value;
  if (user != null) {
    return FeedingRepository(ref.watch(firestoreProvider), baby.id, user.uid);
  }
  if (ref.watch(isLocalModeProvider)) {
    return LocalFeedingRepository(
      ref.watch(localDocumentStoreProvider),
      baby.id,
      localCaregiverUid,
    );
  }
  return null;
});

final recentFeedingsProvider = StreamProvider<List<FeedingEvent>>((ref) {
  final repo = ref.watch(feedingRepositoryProvider);
  if (repo == null) return Stream.value(const []);
  return repo.watchRecent();
});

/// The most recent feeding of any kind, or null.
final lastFeedingProvider = Provider<FeedingEvent?>((ref) {
  final feeds = ref.watch(recentFeedingsProvider).value ?? const [];
  return feeds.isEmpty ? null : feeds.first;
});

/// The most recent milk feed — breast or bottle — or null.
///
/// Powers the home feed row, which sits next to the next-feed
/// countdown. Solids are excluded so the two halves of that row answer the
/// same question: a purée at 5pm shouldn't headline a row whose countdown is
/// measured from the 3pm bottle.
final lastMilkFeedProvider = Provider<FeedingEvent?>((ref) {
  final feeds = ref.watch(recentFeedingsProvider).value ?? const [];
  for (final f in feeds) {
    if (f.type != FeedingType.solids) return f;
  }
  return null;
});

/// The most recent feed that resets the milk clock, or null.
///
/// Narrower than [lastMilkFeedProvider], which counts snacks. Anything keying
/// off "a feed just happened" wants this one: a top-up does not move the
/// next-feed time, so treating it as a new feed makes whatever is watching
/// react to a clock that never moved.
final lastClockFeedProvider = Provider<FeedingEvent?>((ref) {
  final feeds = ref.watch(recentFeedingsProvider).value ?? const [];
  for (final f in feeds) {
    if (f.drivesFeedClock) return f;
  }
  return null;
});

/// The most recent solids, or null when none have been logged. Powers the
/// home solids row, which has no prediction attached.
final lastSolidsProvider = Provider<FeedingEvent?>((ref) {
  final feeds = ref.watch(recentFeedingsProvider).value ?? const [];
  for (final f in feeds) {
    if (f.type == FeedingType.solids) return f;
  }
  return null;
});

/// Diaper repository scoped to the current uid + current baby.
final diaperRepositoryProvider = Provider<DiaperRepository?>((ref) {
  final baby = ref.watch(currentBabyProvider);
  if (baby == null) return null;
  final user = ref.watch(authStateProvider).value;
  if (user != null) {
    return DiaperRepository(ref.watch(firestoreProvider), baby.id, user.uid);
  }
  if (ref.watch(isLocalModeProvider)) {
    return LocalDiaperRepository(
      ref.watch(localDocumentStoreProvider),
      baby.id,
      localCaregiverUid,
    );
  }
  return null;
});

final recentDiapersProvider = StreamProvider<List<DiaperEvent>>((ref) {
  final repo = ref.watch(diaperRepositoryProvider);
  if (repo == null) return Stream.value(const []);
  return repo.watchRecent();
});

/// The most recent diaper change, or null. Powers the "last changed" card.
final lastDiaperProvider = Provider<DiaperEvent?>((ref) {
  final diapers = ref.watch(recentDiapersProvider).value ?? const [];
  return diapers.isEmpty ? null : diapers.first;
});

// --- Timeline (KAN-132): per-day queries -----------------------------------

/// The calendar day the timeline is viewing, normalised to local midnight.
/// Defaults to today.
final selectedDayProvider = NotifierProvider<SelectedDayNotifier, DateTime>(
  SelectedDayNotifier.new,
);

class SelectedDayNotifier extends Notifier<DateTime> {
  @override
  DateTime build() {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  void setDay(DateTime day) => state = DateTime(day.year, day.month, day.day);

  void shift(int days) => state = state.add(Duration(days: days));
}

final feedingsForDayProvider = StreamProvider<List<FeedingEvent>>((ref) {
  final repo = ref.watch(feedingRepositoryProvider);
  if (repo == null) return Stream.value(const []);
  return repo.watchForDay(ref.watch(selectedDayProvider));
});

final diapersForDayProvider = StreamProvider<List<DiaperEvent>>((ref) {
  final repo = ref.watch(diaperRepositoryProvider);
  if (repo == null) return Stream.value(const []);
  return repo.watchForDay(ref.watch(selectedDayProvider));
});

// --- Pumping (KAN-145) -----------------------------------------------------

final pumpingRepositoryProvider = Provider<PumpingRepository?>((ref) {
  final baby = ref.watch(currentBabyProvider);
  if (baby == null) return null;
  final user = ref.watch(authStateProvider).value;
  if (user != null) {
    return PumpingRepository(ref.watch(firestoreProvider), baby.id, user.uid);
  }
  if (ref.watch(isLocalModeProvider)) {
    return LocalPumpingRepository(
      ref.watch(localDocumentStoreProvider),
      baby.id,
      localCaregiverUid,
    );
  }
  return null;
});

final recentPumpingProvider = StreamProvider<List<PumpingEvent>>((ref) {
  final repo = ref.watch(pumpingRepositoryProvider);
  if (repo == null) return Stream.value(const []);
  return repo.watchRecent();
});

/// The most recent pump session, or null when none have been logged.
///
/// Powers the home pump row. Like solids that row has no countdown
/// attached: pumping is a supply rhythm the caregiver sets, not one the app
/// can read off the baby, so there is nothing here to predict.
final lastPumpingProvider = Provider<PumpingEvent?>((ref) {
  final pumps = ref.watch(recentPumpingProvider).value ?? const [];
  return pumps.isEmpty ? null : pumps.first;
});

final pumpingForDayProvider = StreamProvider<List<PumpingEvent>>((ref) {
  final repo = ref.watch(pumpingRepositoryProvider);
  if (repo == null) return Stream.value(const []);
  return repo.watchForDay(ref.watch(selectedDayProvider));
});

// --- Medication (#37) -------------------------------------------------------

final medicationRepositoryProvider = Provider<MedicationRepository?>((ref) {
  final baby = ref.watch(currentBabyProvider);
  if (baby == null) return null;
  final user = ref.watch(authStateProvider).value;
  if (user != null) {
    return MedicationRepository(
      ref.watch(firestoreProvider),
      baby.id,
      user.uid,
    );
  }
  if (ref.watch(isLocalModeProvider)) {
    return LocalMedicationRepository(
      ref.watch(localDocumentStoreProvider),
      baby.id,
      localCaregiverUid,
    );
  }
  return null;
});

final recentMedsProvider = StreamProvider<List<MedicationEvent>>((ref) {
  final repo = ref.watch(medicationRepositoryProvider);
  if (repo == null) return Stream.value(const []);
  return repo.watchRecent();
});

/// The most recent dose, of anything, or null when none have been logged.
final lastMedProvider = Provider<MedicationEvent?>((ref) {
  final meds = ref.watch(recentMedsProvider).value ?? const [];
  return meds.isEmpty ? null : meds.first;
});

final medsForDayProvider = StreamProvider<List<MedicationEvent>>((ref) {
  final repo = ref.watch(medicationRepositoryProvider);
  if (repo == null) return Stream.value(const []);
  return repo.watchForDay(ref.watch(selectedDayProvider));
});

// --- Sleep -----------------------------------------------------------------

final sleepRepositoryProvider = Provider<SleepRepository?>((ref) {
  final baby = ref.watch(currentBabyProvider);
  if (baby == null) return null;
  final user = ref.watch(authStateProvider).value;
  if (user != null) {
    return SleepRepository(ref.watch(firestoreProvider), baby.id, user.uid);
  }
  if (ref.watch(isLocalModeProvider)) {
    return LocalSleepRepository(
      ref.watch(localDocumentStoreProvider),
      baby.id,
      localCaregiverUid,
    );
  }
  return null;
});

/// The latest sleeps, by when they began, most recent first.
final recentSleepsProvider = StreamProvider<List<SleepEvent>>((ref) {
  final repo = ref.watch(sleepRepositoryProvider);
  if (repo == null) return Stream.value(const []);
  return repo.watchRecent();
});

/// The sleep going on now — fallen asleep and not yet woken — or null.
///
/// Any open one, not only the latest: a finished sleep logged by hand with a
/// later start would otherwise hide the one still running.
final activeSleepProvider = Provider<SleepEvent?>((ref) {
  final sleeps = ref.watch(recentSleepsProvider).value ?? const [];
  for (final s in sleeps) {
    if (s.isActive) return s;
  }
  return null;
});

/// The most recent sleep that has ended, or null. What "awake for" counts
/// from.
final lastFinishedSleepProvider = Provider<SleepEvent?>((ref) {
  final sleeps = ref.watch(recentSleepsProvider).value ?? const [];
  SleepEvent? latest;
  for (final s in sleeps) {
    if (s.end case final end?) {
      if (latest == null || end.isAfter(latest.end!)) latest = s;
    }
  }
  return latest;
});

/// Every sleep that could touch the timeline's day: those that began on it,
/// and those that began the day before, since last night's sleep runs into
/// this morning. The list shows only the first; the day's total counts the
/// part of each that falls inside it.
final sleepsAroundDayProvider = StreamProvider<List<SleepEvent>>((ref) {
  final repo = ref.watch(sleepRepositoryProvider);
  if (repo == null) return Stream.value(const []);
  final day = ref.watch(selectedDayProvider);
  return repo.watchBetween(
    DateTime(day.year, day.month, day.day - 1),
    DateTime(day.year, day.month, day.day + 1),
  );
});

// --- The daily checklist ---------------------------------------------------

final checksRepositoryProvider = Provider<ChecksRepository?>((ref) {
  final baby = ref.watch(currentBabyProvider);
  if (baby == null) return null;
  final user = ref.watch(authStateProvider).value;
  if (user != null) {
    return ChecksRepository(ref.watch(firestoreProvider), baby.id, user.uid);
  }
  if (ref.watch(isLocalModeProvider)) {
    return LocalChecksRepository(
      ref.watch(localDocumentStoreProvider),
      baby.id,
      localCaregiverUid,
    );
  }
  return null;
});

/// Every tick from the midnight [start] on, earliest first.
///
/// Home asks from today's midnight, so it reads only today's handful; the
/// streaks sheet asks from a year back, and lets go when it closes.
final checksSinceProvider = StreamProvider.autoDispose
    .family<List<DailyCheck>, DateTime>((ref, start) {
      final repo = ref.watch(checksRepositoryProvider);
      if (repo == null) return Stream.value(const []);
      return repo.watchSince(start);
    });

/// The latest ticks, most recent first, for Home's activity list.
final recentChecksProvider = StreamProvider<List<DailyCheck>>((ref) {
  final repo = ref.watch(checksRepositoryProvider);
  if (repo == null) return Stream.value(const []);
  return repo.watchRecent();
});

/// The timeline's day of ticks.
final checksForDayProvider = StreamProvider<List<DailyCheck>>((ref) {
  final repo = ref.watch(checksRepositoryProvider);
  if (repo == null) return Stream.value(const []);
  return repo.watchForDay(ref.watch(selectedDayProvider));
});

// --- Time in someone else's care -------------------------------------------

final staysRepositoryProvider = Provider<StaysRepository?>((ref) {
  final baby = ref.watch(currentBabyProvider);
  if (baby == null) return null;
  final user = ref.watch(authStateProvider).value;
  if (user != null) {
    return StaysRepository(ref.watch(firestoreProvider), baby.id, user.uid);
  }
  if (ref.watch(isLocalModeProvider)) {
    return LocalStaysRepository(
      ref.watch(localDocumentStoreProvider),
      baby.id,
      localCaregiverUid,
    );
  }
  return null;
});

/// The latest drop-offs, newest first.
final recentStaysProvider = StreamProvider<List<CareStay>>((ref) {
  final repo = ref.watch(staysRepositoryProvider);
  if (repo == null) return Stream.value(const []);
  return repo.watchRecent(limit: 20);
});

/// The stay going on now — dropped off and not yet picked up — or null.
final activeStayProvider = Provider<CareStay?>((ref) {
  final stays = ref.watch(recentStaysProvider).value ?? const [];
  for (final stay in stays) {
    if (stay.isActive) return stay;
  }
  return null;
});

// --- The fridge -------------------------------------------------------------

final fridgeRepositoryProvider = Provider<FridgeRepository?>((ref) {
  final baby = ref.watch(currentBabyProvider);
  if (baby == null) return null;
  final user = ref.watch(authStateProvider).value;
  if (user != null) {
    return FridgeRepository(ref.watch(firestoreProvider), baby.id, user.uid);
  }
  if (ref.watch(isLocalModeProvider)) {
    return LocalFridgeRepository(
      ref.watch(localDocumentStoreProvider),
      baby.id,
      localCaregiverUid,
    );
  }
  return null;
});

/// The fridge's history, newest first. Only while the history is open.
final fridgeLogProvider = StreamProvider.autoDispose<List<FridgeLogEntry>>((
  ref,
) {
  final repo = ref.watch(fridgeRepositoryProvider);
  if (repo == null) return Stream.value(const []);
  return repo.watchLog();
});

/// Everything in the fridge, in the order Firestore hands it back.
///
/// Raw. Anything drawing the shelf wants [fridgeShelfProvider], which puts
/// them in shelf order; this exists so that sort runs once per change rather
/// than once per widget that asks.
final fridgeBottlesProvider = StreamProvider<List<FridgeBottle>>((ref) {
  final repo = ref.watch(fridgeRepositoryProvider);
  if (repo == null) return Stream.value(const []);
  return repo.watchAll();
});

/// Whether this device's fridge is in step with everyone else's; null
/// before it is known, or with nobody signed in.
final fridgeSyncProvider = StreamProvider<FridgeSync?>((ref) {
  final repo = ref.watch(fridgeRepositoryProvider);
  if (repo == null) return Stream.value(null);
  return repo.watchSync();
});

/// Every bottle in the order it is reached for: oldest first. See
/// [shelfOrder].
final fridgeShelfProvider = Provider<List<FridgeBottle>>(
  (ref) => shelfOrder(ref.watch(fridgeBottlesProvider).value ?? const []),
);

// --- Growth (KAN-136) ------------------------------------------------------

final growthRepositoryProvider = Provider<GrowthRepository?>((ref) {
  final baby = ref.watch(currentBabyProvider);
  if (baby == null) return null;
  final user = ref.watch(authStateProvider).value;
  if (user != null) {
    return GrowthRepository(ref.watch(firestoreProvider), baby.id, user.uid);
  }
  if (ref.watch(isLocalModeProvider)) {
    return LocalGrowthRepository(
      ref.watch(localDocumentStoreProvider),
      baby.id,
      localCaregiverUid,
    );
  }
  return null;
});

final growthMeasurementsProvider = StreamProvider<List<GrowthMeasurement>>((
  ref,
) {
  final repo = ref.watch(growthRepositoryProvider);
  if (repo == null) return Stream.value(const []);
  return repo.watchAll();
});

// --- Appointments (KAN-176) ------------------------------------------------

final appointmentsRepositoryProvider = Provider<AppointmentsRepository?>((ref) {
  final baby = ref.watch(currentBabyProvider);
  if (baby == null) return null;
  final user = ref.watch(authStateProvider).value;
  if (user != null) {
    return AppointmentsRepository(
      ref.watch(firestoreProvider),
      baby.id,
      user.uid,
    );
  }
  if (ref.watch(isLocalModeProvider)) {
    return LocalAppointmentsRepository(
      ref.watch(localDocumentStoreProvider),
      baby.id,
      localCaregiverUid,
    );
  }
  return null;
});

/// Every appointment in date order. The screen splits it around "now" so the
/// boundary stays live while the app is open.
final appointmentsProvider = StreamProvider<List<Appointment>>((ref) {
  final repo = ref.watch(appointmentsRepositoryProvider);
  if (repo == null) return Stream.value(const []);
  return repo.watchAll();
});

// --- Notification preferences (KAN-167) ------------------------------------

/// Scoped to the signed-in user; preferences follow the caregiver, not the
/// baby.
final notificationPrefsRepositoryProvider =
    Provider<NotificationPrefsRepository?>((ref) {
      final user = ref.watch(authStateProvider).value;
      if (user != null) {
        return NotificationPrefsRepository(
          ref.watch(firestoreProvider),
          user.uid,
        );
      }
      if (ref.watch(isLocalModeProvider)) {
        return LocalNotificationPrefsRepository(
          ref.watch(localDocumentStoreProvider),
          localCaregiverUid,
        );
      }
      return null;
    });

/// Falls back to defaults while loading or when signed out, so the settings
/// UI always has something sensible to render.
final notificationPrefsProvider = StreamProvider<NotificationPrefs>((ref) {
  final repo = ref.watch(notificationPrefsRepositoryProvider);
  if (repo == null) return Stream.value(const NotificationPrefs());
  return repo.watch();
});

/// Counting and deleting everything under a baby (#28).
///
/// Not tied to a baby the way the event repositories are: the screen that
/// uses it is given the baby to delete, which may not be the current one.
final babyDataProvider = Provider<BabyData>((ref) {
  if (ref.watch(isLocalModeProvider)) {
    return LocalBabyData(ref.watch(localDocumentStoreProvider));
  }
  return BabyData(ref.watch(firestoreProvider));
});

/// Empties collections the app no longer uses — see [BabyData.retired] —
/// for every baby the signed-in caregiver can reach. Run once a session from
/// the app's root.
///
/// Best effort: offline, or for a baby whose rules refuse, it gives up
/// quietly and tries again next time the app opens. Nothing on screen
/// depends on it.
final retiredDataCleanupProvider = FutureProvider<void>((ref) async {
  final user = ref.watch(authStateProvider).value;
  if (user == null) return;
  final babies = await ref.watch(babiesStreamProvider.future);
  final data = ref.read(babyDataProvider);
  for (final baby in babies) {
    try {
      await data.clearRetired(baby.id);
    } catch (_) {
      // Next session.
    }
  }
});

/// The name this caregiver goes by on the Caregivers screen: their
/// account's display name, or their email. Null with neither.
String? caregiverNameOf(String? displayName, String? email) {
  final name = displayName?.trim() ?? '';
  if (name.isNotEmpty) return name.length > 100 ? name.substring(0, 100) : name;
  final mail = email?.trim() ?? '';
  return mail.isEmpty ? null : mail;
}

/// Keeps this caregiver's name on every baby they share, so the others see a
/// name rather than an account id. Run from the app's root; writes only when
/// the stored name is missing or out of date.
final memberNameSyncProvider = FutureProvider<void>((ref) async {
  final user = ref.watch(authStateProvider).value;
  if (user == null) return;
  final name = caregiverNameOf(user.displayName, user.email);
  if (name == null) return;
  final babies = await ref.watch(babiesStreamProvider.future);
  final repo = ref.read(babiesRepositoryProvider);
  if (repo == null) return;
  for (final baby in babies) {
    if (baby.memberNames[user.uid] == name) continue;
    try {
      await repo.setMyName(baby.id, name);
    } catch (_) {
      // Next time the app opens.
    }
  }
});

/// Deleting the account itself, and everything under it (#28, scope B).
final accountDataProvider = Provider<AccountData>(
  (ref) =>
      AccountData(ref.watch(firestoreProvider), ref.watch(babyDataProvider)),
);

/// Whether [notificationPrefsProvider] is carrying the account's stored values
/// rather than the signed-out defaults.
///
/// The two are indistinguishable from the outside — a caregiver who has never
/// saved anything and a caregiver who is signed out both produce a default
/// [NotificationPrefs] — so anything that treats the stream as the account
/// speaking has to ask this first. Without it, signing out would look like the
/// account asking for a 3-hour interval (#27).
final hasAccountPrefsProvider = Provider<bool>(
  (ref) => ref.watch(notificationPrefsRepositoryProvider) != null,
);

// --- Multi-caregiver (KAN-134) ---------------------------------------------

/// Caregivers already on the current baby (from its members map).
final currentBabyMembersProvider = Provider<Map<String, CaregiverRole>>((ref) {
  return ref.watch(currentBabyProvider)?.members ?? const {};
});

/// Pending invites on the current baby (owner/editor management view).
final currentBabyInvitesProvider = StreamProvider<List<CaregiverInvite>>((ref) {
  final repo = ref.watch(babiesRepositoryProvider);
  final baby = ref.watch(currentBabyProvider);
  if (repo == null || baby == null) return Stream.value(const []);
  return repo.watchInvitesForBaby(baby.id);
});

/// Whether the signed-in address may start a household of its own.
///
/// The app is private. Anyone can sign in with Google — rules cannot prevent
/// that — but without an entry in `allowedUsers` they can neither read a baby
/// they are not a member of nor create one, so signing in gets them a locked
/// door rather than a free tracker on someone else's bill.
///
/// Lowercased to match the rules, which compare against
/// `request.auth.token.email.lower()`. If the two normalised differently, the
/// app would offer a household that the rules then refused to create.
///
/// Loading while it is still being fetched, so the UI can wait rather than
/// accusing someone of not being invited during a round trip.
final mayStartHouseholdProvider = FutureProvider<bool>((ref) async {
  if (ref.watch(isLocalModeProvider)) return true;
  if (!ref.watch(inviteOnlyProvider)) return true;
  final email = ref.watch(authStateProvider).value?.email;
  if (email == null) return false;
  final doc = await ref
      .watch(firestoreProvider)
      .collection('allowedUsers')
      .doc(email.trim().toLowerCase())
      .get();
  return doc.exists;
});

/// Invitations addressed to the signed-in user, across all babies. Powers
/// the "you've been invited" acceptance prompt.
final incomingInvitesProvider = StreamProvider<List<CaregiverInvite>>((ref) {
  if (ref.watch(isLocalModeProvider)) return Stream.value(const []);
  final repo = ref.watch(babiesRepositoryProvider);
  final email = ref.watch(authStateProvider).value?.email;
  if (repo == null || email == null) return Stream.value(const []);
  return repo.watchIncomingInvites(email);
});

StreamProvider<SyncStatus?> _timelineSyncProvider(
  Provider<TimelineRepository<BabyEvent>?> repoProvider,
) => StreamProvider<SyncStatus?>((ref) {
  final repo = ref.watch(repoProvider);
  if (repo == null) return Stream.value(null);
  return repo.watchSync();
});

final _feedingSyncProvider = _timelineSyncProvider(feedingRepositoryProvider);
final _diaperSyncProvider = _timelineSyncProvider(diaperRepositoryProvider);
final _pumpingSyncProvider = _timelineSyncProvider(pumpingRepositoryProvider);
final _medsSyncProvider = _timelineSyncProvider(medicationRepositoryProvider);
final _sleepSyncProvider = _timelineSyncProvider(sleepRepositoryProvider);
final _checksSyncProvider = _timelineSyncProvider(checksRepositoryProvider);

/// Whether Home's active Firestore streams are serving from local cache or
/// holding unsent writes (#58). Null before any signed-in stream reports.
final homeSyncProvider = Provider<SyncStatus?>((ref) {
  if (ref.watch(isLocalModeProvider)) return null;
  return combineSyncStatuses([
    ref.watch(_feedingSyncProvider).value,
    ref.watch(_diaperSyncProvider).value,
    ref.watch(_pumpingSyncProvider).value,
    ref.watch(_medsSyncProvider).value,
    ref.watch(_sleepSyncProvider).value,
    ref.watch(_checksSyncProvider).value,
    ref.watch(fridgeSyncProvider).value,
  ]);
});
