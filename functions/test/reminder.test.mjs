import assert from "node:assert/strict";
import test from "node:test";
import {
  chunkIds,
  filterActiveReminderUids,
  forEachWithConcurrency,
} from "../lib/index.js";

const tick = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

test("forEachWithConcurrency runs every item once, never more than limit at a time", async () => {
  const items = Array.from({ length: 25 }, (_, i) => i);
  const seen = [];
  let inFlight = 0;
  let peak = 0;

  await forEachWithConcurrency(items, 4, async (item) => {
    inFlight++;
    peak = Math.max(peak, inFlight);
    // Uneven durations, so lanes finish out of step and pick up new work.
    await tick(1 + (item % 3));
    seen.push(item);
    inFlight--;
  });

  assert.deepEqual([...seen].sort((a, b) => a - b), items);
  assert.equal(peak, 4);
});

test("forEachWithConcurrency copes with few items, none, and a bad limit", async () => {
  const twoSeen = [];
  await forEachWithConcurrency(["a", "b"], 10, async (item) => {
    twoSeen.push(item);
  });
  assert.deepEqual(twoSeen.sort(), ["a", "b"]);

  let calls = 0;
  await forEachWithConcurrency([], 10, async () => {
    calls++;
  });
  assert.equal(calls, 0);

  // A limit below 1 (or not a number) still gets through everything, one at
  // a time, rather than silently doing nothing.
  for (const limit of [0, -3, Number.NaN]) {
    const seen = [];
    let inFlight = 0;
    let peak = 0;
    await forEachWithConcurrency([1, 2, 3], limit, async (item) => {
      inFlight++;
      peak = Math.max(peak, inFlight);
      await tick(1);
      seen.push(item);
      inFlight--;
    });
    assert.deepEqual(seen, [1, 2, 3]);
    assert.equal(peak, 1);
  }
});

test("chunkIds splits arrays into chunks for array-contains-any queries", () => {
  const ids = Array.from({ length: 23 }, (_, i) => `u${i}`);
  const chunks = chunkIds(ids, 10);
  assert.equal(chunks.length, 3);
  assert.equal(chunks[0].length, 10);
  assert.equal(chunks[1].length, 10);
  assert.deepEqual(chunks[2], ["u20", "u21", "u22"]);
  assert.deepEqual(chunkIds([], 10), []);
});

test("filterActiveReminderUids skips disabled, remindersOff, and quiet-hour caregivers", () => {
  // 2026-06-10T10:00:00Z = 10:00 UTC
  const nowMs = Date.UTC(2026, 5, 10, 10, 0, 0);

  const prefsByUid = new Map([
    [
      "active",
      {
        enabled: true,
        quietHoursEnabled: true,
        quietStartMinutes: 22 * 60,
        quietEndMinutes: 7 * 60,
        timezoneOffsetMinutes: 0,
        overdueThresholdMinutes: 0,
        reminderIntervalMinutes: 180,
        remindersOff: false,
      },
    ],
    [
      "quietNow",
      {
        enabled: true,
        quietHoursEnabled: true,
        quietStartMinutes: 22 * 60,
        quietEndMinutes: 7 * 60,
        // UTC-7 -> 03:00 local, inside 22:00..07:00 quiet window.
        timezoneOffsetMinutes: -7 * 60,
        overdueThresholdMinutes: 0,
        reminderIntervalMinutes: 180,
        remindersOff: false,
      },
    ],
    [
      "paused",
      {
        enabled: true,
        quietHoursEnabled: false,
        quietStartMinutes: 22 * 60,
        quietEndMinutes: 7 * 60,
        timezoneOffsetMinutes: 0,
        overdueThresholdMinutes: 0,
        reminderIntervalMinutes: 180,
        remindersOff: true,
      },
    ],
    [
      "disabled",
      {
        enabled: false,
        quietHoursEnabled: false,
        quietStartMinutes: 22 * 60,
        quietEndMinutes: 7 * 60,
        timezoneOffsetMinutes: 0,
        overdueThresholdMinutes: 0,
        reminderIntervalMinutes: 180,
        remindersOff: false,
      },
    ],
  ]);

  const result = filterActiveReminderUids(
    ["active", "quietNow", "paused", "disabled", "defaultPrefs"],
    prefsByUid,
    nowMs,
  );
  assert.deepEqual(result, ["active", "defaultPrefs"]);
});
