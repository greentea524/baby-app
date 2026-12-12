import assert from "node:assert/strict";
import test from "node:test";
import { chunkIds, filterActiveReminderUids } from "../lib/index.js";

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
