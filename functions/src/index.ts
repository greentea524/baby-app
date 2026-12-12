// DORMANT — this function has never been deployed.
//
// It is complete and kept deliberately: enabling it is a billing decision (the
// Blaze plan) rather than a development one. Until `npm run deploy` is run
// against a Blaze project, the app sends no background notifications, and the
// reminder switches in Settings stay hidden — see `backgroundRemindersAvailable`
// in lib/features/notifications/push_service.dart and the README.
//
// Nothing here has ever run against real Firestore, so the first deploy is
// where per-caregiver intervals and `lastNotifiedByUid` get their first real
// exercise. Watch for duplicate or missing pushes.

import { ScheduleOptions, onSchedule } from "firebase-functions/v2/scheduler";
import { logger } from "firebase-functions/v2";
import { initializeApp } from "firebase-admin/app";
import {
  DocumentData,
  Timestamp,
  getFirestore,
} from "firebase-admin/firestore";
import { getMessaging } from "firebase-admin/messaging";

initializeApp();
const db = getFirestore();

/**
 * How many recent feeds to scan when looking for the last one that resets the
 * clock. Only the most recent full milk feed matters, but a run of snacks or
 * solids can sit on top of it.
 */
const FETCH = 20;


/** Firestore `in` queries cap out at 10 values. */
const IN_QUERY_LIMIT = 10;

/**
 * Households checked at once (#86). Each check is a few round trips in a row;
 * ten at a time keeps a run short without a burst big enough to trouble
 * Firestore or FCM.
 */
const HOUSEHOLD_CONCURRENCY = 10;

/**
 * How long a run may take (#86). Kept under the 15-minute schedule, so a slow
 * run is cut off before the next one starts rather than overlapping it: two
 * runs that both read `lastNotifiedByUid` before either writes it would push
 * the same reminder twice.
 */
const RUN_TIMEOUT_SECONDS = 300;

const MS_PER_MINUTE = 60_000;
const MINUTES_PER_DAY = 24 * 60;

/**
 * A caregiver's notification preferences (KAN-167), stored at
 * `notificationPrefs/{uid}`. Mirrors `lib/data/models/notification_prefs.dart`
 * — keep the two in step.
 */
interface NotificationPrefs {
  enabled: boolean;
  quietHoursEnabled: boolean;
  quietStartMinutes: number;
  quietEndMinutes: number;
  timezoneOffsetMinutes: number;
  overdueThresholdMinutes: number;
  reminderIntervalMinutes: number;
  remindersOff: boolean;
}

const DEFAULT_PREFS: NotificationPrefs = {
  enabled: true,
  quietHoursEnabled: false,
  quietStartMinutes: 22 * 60,
  quietEndMinutes: 7 * 60,
  timezoneOffsetMinutes: 0,
  overdueThresholdMinutes: 0,
  reminderIntervalMinutes: 180,
  remindersOff: false,
};

function readPrefs(data: DocumentData | undefined): NotificationPrefs {
  if (!data) return DEFAULT_PREFS;
  return {
    enabled: data.enabled ?? DEFAULT_PREFS.enabled,
    quietHoursEnabled:
      data.quietHoursEnabled ?? DEFAULT_PREFS.quietHoursEnabled,
    quietStartMinutes:
      data.quietStartMinutes ?? DEFAULT_PREFS.quietStartMinutes,
    quietEndMinutes: data.quietEndMinutes ?? DEFAULT_PREFS.quietEndMinutes,
    timezoneOffsetMinutes:
      data.timezoneOffsetMinutes ?? DEFAULT_PREFS.timezoneOffsetMinutes,
    overdueThresholdMinutes:
      data.overdueThresholdMinutes ?? DEFAULT_PREFS.overdueThresholdMinutes,
    reminderIntervalMinutes:
      data.reminderIntervalMinutes ?? DEFAULT_PREFS.reminderIntervalMinutes,
    remindersOff: data.remindersOff ?? DEFAULT_PREFS.remindersOff,
  };
}

/**
 * Minutes past local midnight for a UTC instant, given the caregiver's stored
 * UTC offset. The function runs in UTC, so without the offset "10 PM" would
 * mean 10 PM UTC for everyone.
 */
export function localMinutesAt(nowMs: number, offsetMinutes: number): number {
  const shifted = nowMs + offsetMinutes * MS_PER_MINUTE;
  const minutes = Math.floor(shifted / MS_PER_MINUTE);
  return ((minutes % MINUTES_PER_DAY) + MINUTES_PER_DAY) % MINUTES_PER_DAY;
}

/** Whether the caregiver's local time falls inside their quiet window. */
export function isQuietAt(
  prefs: NotificationPrefs,
  localMinutes: number,
): boolean {
  if (!prefs.quietHoursEnabled) return false;
  if (prefs.quietStartMinutes === prefs.quietEndMinutes) return false;
  if (prefs.quietStartMinutes < prefs.quietEndMinutes) {
    return (
      localMinutes >= prefs.quietStartMinutes &&
      localMinutes < prefs.quietEndMinutes
    );
  }
  // Wraps midnight (the usual case): quiet from the evening until morning.
  return (
    localMinutes >= prefs.quietStartMinutes ||
    localMinutes < prefs.quietEndMinutes
  );
}

/**
 * Whether the baby is dropped off somewhere right now: their latest stay has
 * no pick-up yet.
 */
async function isAway(
  baby: FirebaseFirestore.DocumentReference,
): Promise<boolean> {
  const latest = await baby
    .collection("stays")
    .orderBy("droppedAt", "desc")
    .limit(1)
    .get();
  return !latest.empty && latest.docs[0].get("pickedUpAt") == null;
}

/** Splits [items] into chunks of at most [size] (for `array-contains-any`). */
export function chunkIds<T>(items: readonly T[], size: number): T[][] {
  if (size <= 0) return [];
  const chunks: T[][] = [];
  for (let i = 0; i < items.length; i += size) {
    chunks.push(items.slice(i, i + size));
  }
  return chunks;
}

/**
 * Runs [worker] on every item, at most [limit] at a time, and resolves once
 * all have finished (#86). [worker] is expected to handle its own errors: if
 * one rejects, this rejects with it, without waiting for the rest.
 */
export async function forEachWithConcurrency<T>(
  items: readonly T[],
  limit: number,
  worker: (item: T) => Promise<void>,
): Promise<void> {
  const width = Number.isFinite(limit) && limit >= 1 ? Math.floor(limit) : 1;
  let next = 0;
  // Each lane takes the next unclaimed item as soon as its last one is done,
  // so a slow household holds up only its own lane.
  const lane = async (): Promise<void> => {
    while (next < items.length) {
      await worker(items[next++]);
    }
  };
  await Promise.all(
    Array.from({ length: Math.min(width, items.length) }, lane),
  );
}

/**
 * Keeps only caregivers who have reminders enabled (`enabled && !remindersOff`)
 * and whose local time is outside quiet hours right now (#84).
 */
export function filterActiveReminderUids(
  uids: readonly string[],
  prefsByUid: ReadonlyMap<string, NotificationPrefs>,
  nowMs: number,
): string[] {
  return uids.filter((uid) => {
    const prefs = prefsByUid.get(uid) ?? DEFAULT_PREFS;
    if (!prefs.enabled || prefs.remindersOff) return false;
    return !isQuietAt(prefs, localMinutesAt(nowMs, prefs.timezoneOffsetMinutes));
  });
}

/** Everything a household's check needs from the run that found it. */
interface ReminderRun {
  now: number;
  activeSet: ReadonlySet<string>;
  prefsByUid: ReadonlyMap<string, NotificationPrefs>;
  tokensByUid: ReadonlyMap<string, readonly string[]>;
}

/**
 * Checks one household and pushes to each caregiver a reminder is due for.
 * Returns whether any push went out. Throws on a Firestore or FCM failure;
 * the caller logs it and carries on with the other households.
 */
async function remindHousehold(
  babyDoc: FirebaseFirestore.QueryDocumentSnapshot<DocumentData>,
  run: ReminderRun,
): Promise<boolean> {
  const baby = babyDoc.data();
  const memberUids: string[] = baby.memberUids ?? [];
  const activeMembers = memberUids.filter((uid) => run.activeSet.has(uid));
  if (activeMembers.length === 0) return false;

  // Not while the baby is dropped off: nobody at home can feed them, and the
  // app logs those feeds by itself (lib/features/away/). Checked before the
  // feedings are read, so an away household costs one read, not two.
  if (await isAway(babyDoc.ref)) return false;

  const feedsSnap = await babyDoc.ref
    .collection("feedings")
    .orderBy("startTime", "desc")
    .limit(FETCH)
    .get();
  if (feedsSnap.empty) return false;

  // Snacks and solids don't reset the clock — a top-up isn't a feed's worth of
  // fuel, and solids supplement milk rather than replace it. Mirrors
  // `drivesFeedClock` in lib/features/reminders/feed_prediction.dart,
  // including the fallback to the newest event when those are all that has
  // been logged, so a reminder still fires rather than going silent.
  // A missing `isSnack` means an event logged before the field existed.
  const milkFeeds = feedsSnap.docs.filter(
    (d) => d.get("isSnack") !== true && d.get("type") !== "solids",
  );
  const anchorDoc = milkFeeds[0] ?? feedsSnap.docs[0];
  const lastFedAt = (anchorDoc.get("startTime") as Timestamp).toMillis();

  // Per-caregiver, because the interval is a per-caregiver setting: two
  // caregivers on the same baby can be due at different times.
  const notifiedByUid: Record<string, string> = baby.lastNotifiedByUid ?? {};
  // Pre-dates per-caregiver tracking; treat it as everyone's last, so a
  // deploy doesn't re-notify for a feed already covered.
  const legacyNotified: string | undefined = baby.lastNotifiedFeedId;

  const wanted = activeMembers.filter((uid) => {
    if ((notifiedByUid[uid] ?? legacyNotified) === anchorDoc.id) {
      return false;
    }
    const prefs = run.prefsByUid.get(uid) ?? DEFAULT_PREFS;
    const due = lastFedAt + prefs.reminderIntervalMinutes * MS_PER_MINUTE;
    return run.now >= due + prefs.overdueThresholdMinutes * MS_PER_MINUTE;
  });
  if (wanted.length === 0) return false;

  const targets: Array<{ token: string; uid: string }> = [];
  for (const uid of wanted) {
    for (const token of run.tokensByUid.get(uid) ?? []) {
      targets.push({ token, uid });
    }
  }
  if (targets.length === 0) return false;

  const res = await getMessaging().sendEachForMulticast({
    tokens: targets.map((t) => t.token),
    notification: {
      title: `${baby.name ?? "Baby"} may be due for a feed`,
      body: "It's been a while since the last full feed.",
    },
  });
  // Prune tokens FCM reports as no longer valid.
  const stale: Promise<unknown>[] = [];
  const reached = new Set<string>();
  res.responses.forEach((r, i) => {
    const target = targets[i];
    if (r.success) {
      reached.add(target.uid);
    } else if (
      r.error?.code === "messaging/registration-token-not-registered"
    ) {
      stale.push(db.collection("fcmTokens").doc(target.token).delete());
    }
  });
  await Promise.all(stale);

  // Only mark the feed as notified once something actually went out —
  // otherwise a caregiver who did not receive a push would never be told
  // about this feed on a later run. Marked per caregiver, so one whose longer
  // interval isn't up yet still gets told later.
  if (reached.size === 0) return false;
  const marks: Record<string, string> = {};
  for (const uid of reached) {
    marks[`lastNotifiedByUid.${uid}`] = anchorDoc.id;
  }
  await babyDoc.ref.update(marks);
  return true;
}

const REMINDER_SCHEDULE: ScheduleOptions = {
  schedule: "every 15 minutes",
  timeoutSeconds: RUN_TIMEOUT_SECONDS,
};

/**
 * Scheduled feed reminder (KAN-156, preferences in KAN-167). Every 15 minutes,
 * checks caregivers holding registered FCM tokens, skips anyone who turned
 * reminders off or is in quiet hours *before* reading any `babies` documents,
 * and queries only households belonging to those active caregivers (#84).
 *
 * Households are checked [HOUSEHOLD_CONCURRENCY] at a time rather than one
 * after another, so a run stays well inside [RUN_TIMEOUT_SECONDS] as the
 * number of families grows (#86).
 *
 * Deploy: requires the Blaze plan. `cd functions && npm i && npm run deploy`.
 */
export const feedReminder = onSchedule(REMINDER_SCHEDULE, async () => {
  const startedAt = Date.now();
  const tokensSnap = await db.collection("fcmTokens").get();
  if (tokensSnap.empty) return;

  const tokensByUid = new Map<string, string[]>();
  for (const doc of tokensSnap.docs) {
    const uid = doc.get("uid");
    if (typeof uid !== "string" || uid.length === 0) continue;
    const list = tokensByUid.get(uid);
    if (list) {
      list.push(doc.id);
    } else {
      tokensByUid.set(uid, [doc.id]);
    }
  }
  const tokenUids = [...tokensByUid.keys()];
  if (tokenUids.length === 0) return;

  const now = Date.now();
  const prefsSnaps = await db.getAll(
    ...tokenUids.map((uid) => db.collection("notificationPrefs").doc(uid)),
  );
  const prefsByUid = new Map<string, NotificationPrefs>();
  tokenUids.forEach((uid, i) => {
    prefsByUid.set(uid, readPrefs(prefsSnaps[i]?.data()));
  });

  const activeUids = filterActiveReminderUids(tokenUids, prefsByUid, now);
  if (activeUids.length === 0) return;

  // All chunks at once: they are independent queries.
  const chunkSnaps = await Promise.all(
    chunkIds(activeUids, IN_QUERY_LIMIT).map((chunk) =>
      db
        .collection("babies")
        .where("memberUids", "array-contains-any", chunk)
        .get(),
    ),
  );
  // A household with caregivers in two chunks comes back twice: keep one.
  const babiesById = new Map<
    string,
    FirebaseFirestore.QueryDocumentSnapshot<DocumentData>
  >();
  for (const snap of chunkSnaps) {
    for (const babyDoc of snap.docs) {
      babiesById.set(babyDoc.id, babyDoc);
    }
  }

  const run: ReminderRun = {
    now,
    activeSet: new Set(activeUids),
    prefsByUid,
    tokensByUid,
  };
  let notified = 0;
  let failed = 0;
  await forEachWithConcurrency(
    [...babiesById.values()],
    HOUSEHOLD_CONCURRENCY,
    async (babyDoc) => {
      try {
        if (await remindHousehold(babyDoc, run)) notified++;
      } catch (err) {
        failed++;
        logger.error(`feedReminder failed for baby ${babyDoc.id}`, err);
      }
    },
  );

  // Compare durationMs with RUN_TIMEOUT_SECONDS: when it gets within reach,
  // raise HOUSEHOLD_CONCURRENCY before a run is cut off partway.
  logger.info("feedReminder run finished", {
    households: babiesById.size,
    notified,
    failed,
    durationMs: Date.now() - startedAt,
  });
});
