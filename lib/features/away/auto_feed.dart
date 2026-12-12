import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/auth_providers.dart';
import '../../core/format/unit_system.dart';
import '../../core/local_mode.dart';
import '../../data/local/local_repositories.dart';
import '../../data/models/care_stay.dart';
import '../../data/models/feeding_event.dart';
import '../../data/repositories/repository_providers.dart';
import '../home/home_status_card.dart' show dueLine;
import '../reminders/feed_prediction.dart'
    show DueState, countdownLabel, drivesFeedClock;

/// The most automatic feeds one pass will log: two days of hourly feeds. A
/// stay left open for a week fills in a day or two at a time rather than
/// writing hundreds in one go.
const int autoFeedCap = 48;

/// When [stay]'s automatic feeds fall, up to [until].
///
/// Each is a feed interval after the one before, starting from the last feed
/// that drives the feed clock — [lastFeed], which may be an automatic one or
/// one logged by hand while away (a text from Grandma saying she fed at
/// 10:30 moves the next one to 1:30).
///
/// Never before drop-off: a baby already overdue when dropped off has the
/// first one at drop-off itself. Never at or before [CareStay.autoUntil]: a
/// feed the app logged and someone then deleted is not put back.
List<DateTime> autoFeedTimes({
  required CareStay stay,
  required DateTime? lastFeed,
  required DateTime until,
  int cap = autoFeedCap,
}) {
  if (!stay.autoFeed || stay.intervalMinutes <= 0) return const [];
  final end = stay.pickedUpAt != null && stay.pickedUpAt!.isBefore(until)
      ? stay.pickedUpAt!
      : until;
  var t = (lastFeed ?? stay.droppedAt).add(stay.interval);
  if (t.isBefore(stay.droppedAt)) t = stay.droppedAt;
  final done = stay.autoUntil;
  if (done != null) {
    while (!t.isAfter(done)) {
      t = t.add(stay.interval);
    }
  }
  final times = <DateTime>[];
  while (!t.isAfter(end) && times.length < cap) {
    times.add(t);
    t = t.add(stay.interval);
  }
  return times;
}

/// When [stay]'s first automatic feed will be, given the last feed at
/// [lastFeed]: for the drop-off sheet to say before anything is logged.
DateTime firstAutoFeed(CareStay stay, DateTime? lastFeed) {
  final t = (lastFeed ?? stay.droppedAt).add(stay.interval);
  return t.isBefore(stay.droppedAt) ? stay.droppedAt : t;
}

/// The feed logged automatically at [at] during [stay].
FeedingEvent autoFeedAt(CareStay stay, DateTime at) => FeedingEvent(
  id: autoFeedId(stay, at),
  type: FeedingType.bottle,
  startTime: at,
  amountMl: stay.amountMl,
  milk: stay.milk,
  notes: stay.carer.trim().isEmpty
      ? 'Auto-logged while away'
      : 'Auto-logged · with ${stay.carer.trim()}',
);

/// The document id of the feed logged automatically at [at] during [stay].
///
/// Named rather than generated, so two devices filling in the same feed at
/// once write one document between them, not two.
String autoFeedId(CareStay stay, DateTime at) =>
    '${stay.autoFeedPrefix}${at.millisecondsSinceEpoch}';

/// Whether [feed] was logged by the app while the baby was away.
bool isAutoFeed(FeedingEvent feed) => feed.id.startsWith('auto-');

/// Logs [stay]'s automatic feeds due up to [until], and returns how many it
/// wrote.
///
/// In a transaction: the stay is read fresh, so a pick-up or another
/// device's pass since is seen, and each feed is written only if it is not
/// there already. [CareStay.autoUntil] moves on with them.
///
/// Online only. Offline the transaction throws, and the next pass — on this
/// device or any other — fills them in at the right times all the same.
Future<int> logAutoFeeds({
  required FirebaseFirestore firestore,
  required String babyId,
  required String uid,
  required String stayId,
  required DateTime? lastFeed,
  required DateTime until,
}) {
  final baby = firestore.collection('babies').doc(babyId);
  final stayRef = baby.collection('stays').doc(stayId);
  return firestore.runTransaction<int>((txn) async {
    final snap = await txn.get(stayRef);
    if (!snap.exists) return 0;
    final stay = CareStay.fromDoc(snap);
    final times = autoFeedTimes(stay: stay, lastFeed: lastFeed, until: until);
    if (times.isEmpty) return 0;

    final refs = [
      for (final t in times)
        baby.collection('feedings').doc(autoFeedId(stay, t)),
    ];
    final existing = [for (final ref in refs) await txn.get(ref)];

    var written = 0;
    for (var i = 0; i < times.length; i++) {
      if (existing[i].exists) continue;
      txn.set(refs[i], {
        ...autoFeedAt(stay, times[i]).toMap(),
        'createdBy': uid,
        'createdAt': FieldValue.serverTimestamp(),
      });
      written++;
    }
    txn.update(stayRef, {
      'autoUntil': Timestamp.fromDate(times.last),
      'updatedBy': uid,
      'updatedAt': FieldValue.serverTimestamp(),
    });
    return written;
  });
}

/// The ids of [stay]'s automatic feeds that come too soon after the feed
/// before them: less than a feed interval after it.
///
/// The automatic feeds go by the last feed the app knew of, and that can
/// change under them. If the morning feed was logged only after the
/// drop-off — or Grandma texts that she fed at 10:30 — the ones planned
/// from the older feed are wrong: the 7:00 feed logged late means no feed
/// at the 7:30 drop-off, but one at 10:00. And a device that had not yet
/// caught up can plan from a feed that has since gone, leaving two
/// automatic feeds 47 minutes apart. Each such feed goes, and the next is
/// planned from the one before it.
///
/// Walked oldest first, so a feed that goes is not then counted against
/// the one after it. Feeds logged by hand are never removed, and a top-up
/// counts for nothing either way.
List<String> supersededAutoFeeds(List<FeedingEvent> feeds, CareStay stay) {
  // A minute's slack: an automatic feed exactly an interval after the one
  // before is on time, whatever rounding a stored time picked up.
  final tooSoon = stay.interval - const Duration(minutes: 1);
  final clock = [
    for (final f in feeds)
      if (drivesFeedClock(f)) f,
  ]..sort((a, b) => a.startTime.compareTo(b.startTime));
  final stale = <String>[];
  DateTime? previous;
  for (final f in clock) {
    final ours = f.id.startsWith(stay.autoFeedPrefix);
    if (ours &&
        previous != null &&
        f.startTime.difference(previous) < tooSoon) {
      stale.add(f.id);
      continue;
    }
    previous = f.startTime;
  }
  return stale;
}

/// The last feed that drives the feed clock, from the newest-first [feeds].
DateTime? lastClockFeed(List<FeedingEvent> feeds) {
  for (final f in feeds) {
    if (drivesFeedClock(f)) return f.startTime;
  }
  return null;
}

/// Fills in the current stay's automatic feeds while the app is open: when
/// it starts, whenever the stay or the feeds change, and once a minute.
///
/// Watched from the app's root. Any device with the app open does it; with
/// none open the next one to open catches up, at the right times.
final autoFeederProvider = Provider<AutoFeeder>((ref) {
  final feeder = AutoFeeder(ref);
  ref.onDispose(feeder.dispose);
  return feeder;
});

class AutoFeeder {
  AutoFeeder(this._ref) {
    _timer = Timer.periodic(const Duration(minutes: 1), (_) => run());
    _ref.listen(activeStayProvider, (_, _) => run());
    _ref.listen(recentFeedingsProvider, (_, _) => run());
    Future.microtask(run);
  }

  final Ref _ref;
  Timer? _timer;
  bool _running = false;

  /// One pass, up to [until] — now, unless a pick-up is closing the stay.
  Future<int> run({DateTime? until, CareStay? stay}) async {
    if (_running) return 0;
    final current = stay ?? _ref.read(activeStayProvider);
    final isLocal = _ref.read(isLocalModeProvider);
    final user = _ref.read(authStateProvider).value;
    final uid = user?.uid ?? (isLocal ? localCaregiverUid : null);
    final baby = _ref.read(currentBabyProvider);
    if (current == null || !current.autoFeed || uid == null || baby == null) {
      return 0;
    }
    final all = _ref.read(recentFeedingsProvider).value;
    if (all == null) return 0;
    // Feeds planned from an older feed than one since logged by hand go,
    // and are left out of the planning below.
    final stale = supersededAutoFeeds(all, current).toSet();
    if (stale.isNotEmpty) {
      final repo = _ref.read(feedingRepositoryProvider);
      for (final id in stale) {
        unawaited(repo?.delete(id).catchError((_) {}));
      }
    }
    final feeds = [
      for (final f in all)
        if (!stale.contains(f.id)) f,
    ];
    final end = until ?? DateTime.now();
    if (autoFeedTimes(
      stay: current,
      lastFeed: lastClockFeed(feeds),
      until: end,
    ).isEmpty) {
      return 0;
    }
    _running = true;
    try {
      if (isLocal) {
        return await localLogAutoFeeds(
          store: _ref.read(localDocumentStoreProvider),
          babyId: baby.id,
          uid: uid,
          stayId: current.id,
          lastFeed: lastClockFeed(feeds),
          until: end,
        );
      }
      return await logAutoFeeds(
        firestore: _ref.read(firestoreProvider),
        babyId: baby.id,
        uid: uid,
        stayId: current.id,
        lastFeed: lastClockFeed(feeds),
        until: end,
      );
    } catch (_) {
      // Offline, or refused. The next pass tries again.
      return 0;
    } finally {
      _running = false;
    }
  }

  void dispose() => _timer?.cancel();
}

/// The feed clock's state while [stay] has feeds logged automatically: never
/// past due. The app logs the feed at the due time itself, so for the minute
/// before it does, red would be a false alarm.
DueState feedStateWhileAway(DueState state, CareStay? stay) =>
    stay != null && stay.autoFeed && state.isPast ? DueState.soon : state;

/// The diaper clock's state while [stay] lasts: nothing. Nobody at home can
/// change the baby, so a row turning red then purple asks for what cannot
/// be done.
DueState? diaperStateWhileAway(DueState? state, CareStay? stay) =>
    stay != null ? null : state;

/// The feed countdown's words while feeds are logged automatically: when the
/// next one will be logged, or, past its time, that it is being logged — not
/// "overdue", which asks someone at home to do something.
String autoFeedLine(DateTime due, DateTime now, String at) => due.isAfter(now)
    ? dueLine('Next auto feed', countdownLabel(due, now: now), at)
    : dueLine('Auto feed', 'logging now', at);

/// [feed] with [ml] in place of its amount, and nothing else changed: the
/// same id and time, so an automatic feed stays one.
FeedingEvent withAmount(FeedingEvent feed, double ml) => FeedingEvent(
  id: feed.id,
  type: feed.type,
  startTime: feed.startTime,
  durationMinutes: feed.durationMinutes,
  amountMl: ml,
  side: feed.side,
  notes: feed.notes,
  isSnack: feed.isSnack,
  milk: feed.milk,
);

/// How far one tap of − or + moves an automatic feed's amount: 10 ml, or
/// half an ounce in US units.
double autoFeedStepMl(UnitSystem units) => units.isMetric ? 10 : 14.78676478125;
