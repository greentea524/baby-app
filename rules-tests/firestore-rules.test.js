import { after, before, beforeEach, describe, it } from "node:test";
import { readFileSync } from "node:fs";
import assert from "node:assert/strict";

import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from "@firebase/rules-unit-testing";
import {
  Timestamp,
  deleteDoc,
  doc,
  getDoc,
  serverTimestamp,
  setDoc,
  updateDoc,
  writeBatch,
} from "firebase/firestore";

// Access control lives entirely in firestore.rules, so a regression here
// leaks one family's logs to another. These tests run the real rules against
// the Firestore emulator.
//
// Fixture: `alice` owns baby1; `bob` is invited but has not joined; `mallory`
// has no relationship to it.
const BABY = "baby1";
const BOB_EMAIL = "bob@example.com";
const ALICE_EMAIL = "alice@example.com";
// Signed in, never invited, not on the allowlist.
const MALLORY_EMAIL = "mallory@example.com";

let testEnv;

function babyDoc(db, babyId = BABY) {
  return doc(db, "babies", babyId);
}

// --- What the app actually writes ------------------------------------------
//
// These mirror each model's `toMap()` plus the stamps its repository adds,
// right down to the explicit nulls — `toMap` writes every optional field, so
// "absent" and "null" are different things to the rules and both have to
// pass. If a model gains a field, the builder here should gain it too, or
// these stop being evidence that the real client still works.
const AT = Timestamp.fromDate(new Date("2026-08-13T09:00:00Z"));

const stamped = (uid = "alice") => ({
  createdBy: uid,
  createdAt: serverTimestamp(),
});

const edited = (uid = "alice") => ({
  updatedBy: uid,
  updatedAt: serverTimestamp(),
});

const feeding = (over = {}) => ({
  type: "bottle",
  startTime: AT,
  durationMinutes: null,
  amountMl: 120,
  side: null,
  notes: null,
  isSnack: false,
  ...stamped(),
  ...over,
});

const diaper = (over = {}) => ({
  type: "dirty",
  time: AT,
  notes: null,
  poopSize: "small",
  ...stamped(),
  ...over,
});

const growth = (over = {}) => ({
  date: AT,
  weightKg: 7.5,
  heightCm: null,
  headCm: null,
  ...stamped(),
  ...over,
});

const pump = (over = {}) => ({
  time: AT,
  durationMinutes: 15,
  amountMl: 90,
  side: "both",
  notes: null,
  ...stamped(),
  ...over,
});

// A bottle standing in the fridge. `position` is null until the shelf is
// arranged by hand, which is how the app writes it most of the time.
const bottle = (over = {}) => ({
  filledAt: AT,
  amountMl: 90,
  kind: "expressed",
  position: null,
  notes: null,
  ...stamped(),
  ...over,
});

// A dose of medicine (#37), as the medicine sheet writes it.
const med = (over = {}) => ({
  time: AT,
  name: "Tylenol",
  dose: 2.5,
  unit: "ml",
  notes: null,
  byName: "Alice",
  ...stamped(),
  ...over,
});

const appointment = (over = {}) => ({
  at: AT,
  kind: "checkup",
  title: "6-month well visit",
  provider: null,
  location: null,
  notes: null,
  completedAt: null,
  ...stamped(),
  ...over,
});

// A finished nap: an hour and a half, from the shared AT.
const AT_PLUS_90 = Timestamp.fromDate(new Date("2026-08-13T10:30:00Z"));

const sleep = (over = {}) => ({
  start: AT,
  end: AT_PLUS_90,
  notes: null,
  ...stamped(),
  ...over,
});

const check = (over = {}) => ({
  itemId: "vitamin-d",
  time: AT,
  label: "Vitamin D",
  minutes: null,
  byName: "Alice",
  ...stamped(),
  ...over,
});

before(async () => {
  testEnv = await initializeTestEnvironment({
    projectId: "demo-baby-app",
    firestore: {
      rules: readFileSync(new URL("../firestore.rules", import.meta.url), "utf8"),
      host: "127.0.0.1",
      port: 8080,
    },
  });
});

after(async () => {
  await testEnv?.cleanup();
});

beforeEach(async () => {
  await testEnv.clearFirestore();
  // Seed with rules disabled so the fixture itself isn't under test.
  await testEnv.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(babyDoc(db), {
      name: "Ada",
      ownerUid: "alice",
      memberUids: ["alice"],
      members: { alice: "owner" },
    });
    await setDoc(doc(db, "babies", BABY, "invites", BOB_EMAIL), {
      email: BOB_EMAIL,
      role: "editor",
      invitedByUid: "alice",
    });
    await setDoc(doc(db, "babies", BABY, "feedings", "f1"), feeding());
    // The app is invite-only: starting a household needs an entry here.
    await setDoc(doc(db, "allowedUsers", ALICE_EMAIL), { note: "owner" });
  });
});

const asAlice = () =>
  testEnv.authenticatedContext("alice", { email: ALICE_EMAIL }).firestore();
const asMallory = () =>
  testEnv.authenticatedContext("mallory", { email: MALLORY_EMAIL }).firestore();
const asBob = () =>
  testEnv.authenticatedContext("bob", { email: BOB_EMAIL }).firestore();
const asAnon = () => testEnv.unauthenticatedContext().firestore();

describe("baby profile access", () => {
  it("lets a member read the baby", async () => {
    await assertSucceeds(getDoc(babyDoc(asAlice())));
  });

  it("blocks a non-member from reading the baby", async () => {
    await assertFails(getDoc(babyDoc(asMallory())));
  });

  it("blocks an unauthenticated read", async () => {
    await assertFails(getDoc(babyDoc(asAnon())));
  });

  it("lets a member update the baby", async () => {
    await assertSucceeds(updateDoc(babyDoc(asAlice()), { name: "Ada B" }));
  });

  it("blocks a non-member from updating the baby", async () => {
    await assertFails(updateDoc(babyDoc(asMallory()), { name: "pwned" }));
  });
});

describe("baby creation", () => {
  it("allows creating a baby you solely own", async () => {
    await assertSucceeds(
      setDoc(babyDoc(asAlice(), "new1"), {
        name: "New",
        ownerUid: "alice",
        memberUids: ["alice"],
        members: { alice: "owner" },
      }),
    );
  });

  it("blocks creating a baby owned by someone else", async () => {
    await assertFails(
      setDoc(babyDoc(asMallory(), "new2"), {
        name: "Sneaky",
        ownerUid: "alice",
        memberUids: ["alice"],
        members: { alice: "owner" },
      }),
    );
  });

  it("blocks smuggling extra members in at creation", async () => {
    await assertFails(
      setDoc(babyDoc(asMallory(), "new3"), {
        name: "Sneaky",
        ownerUid: "mallory",
        memberUids: ["mallory", "alice"],
        members: { mallory: "owner", alice: "editor" },
      }),
    );
  });
});

describe("the allowlist", () => {
  it("blocks a signed-in stranger from starting a household", async () => {
    // Everything about this document is correct — sole owner, own uid. The
    // only thing wrong with it is who is asking, which is the whole point:
    // without this, anyone with a Google account gets a free baby tracker on
    // someone else's Firebase bill.
    await assertFails(
      setDoc(babyDoc(asMallory(), "new4"), {
        name: "Uninvited",
        ownerUid: "mallory",
        memberUids: ["mallory"],
        members: { mallory: "owner" },
      }),
    );
  });

  it("lets an allowed caregiver start one", async () => {
    await assertSucceeds(
      setDoc(babyDoc(asAlice(), "new5"), {
        name: "Second",
        ownerUid: "alice",
        memberUids: ["alice"],
        members: { alice: "owner" },
      }),
    );
  });

  it("does not stand between an invitee and their invite", async () => {
    // Bob is invited but not allowlisted, and must stay able to accept. The
    // allowlist gates starting a household, not joining one — if it gated
    // both, it would lock out exactly the people it was meant to let in.
    await assertSucceeds(
      updateDoc(babyDoc(asBob()), {
        memberUids: ["alice", "bob"],
        members: { alice: "owner", bob: "editor" },
      }),
    );
  });

  it("lets you check your own entry", async () => {
    await assertSucceeds(getDoc(doc(asAlice(), "allowedUsers", ALICE_EMAIL)));
  });

  it("blocks reading somebody else's", async () => {
    // Otherwise any account could enumerate who has access.
    await assertFails(getDoc(doc(asMallory(), "allowedUsers", ALICE_EMAIL)));
  });

  it("blocks writing yourself in", async () => {
    await assertFails(
      setDoc(doc(asMallory(), "allowedUsers", MALLORY_EMAIL), { note: "hi" }),
    );
  });

  it("matches the address whatever case the token carries", async () => {
    // Providers are not obliged to normalise case, and a document id is
    // matched byte for byte. Without lowercasing, the same person would be
    // allowed or refused depending on how their token happened to spell them.
    const shouting = testEnv
      .authenticatedContext("alice", { email: "Alice@Example.COM" })
      .firestore();
    await assertSucceeds(getDoc(doc(shouting, "allowedUsers", ALICE_EMAIL)));
    await assertSucceeds(
      setDoc(babyDoc(shouting, "new6"), {
        name: "Third",
        ownerUid: "alice",
        memberUids: ["alice"],
        members: { alice: "owner" },
      }),
    );
  });
});

describe("baby deletion", () => {
  it("lets the owner delete the profile", async () => {
    await assertSucceeds(deleteDoc(babyDoc(asAlice())));
  });

  it("blocks a non-owner member from deleting the profile", async () => {
    // Promote bob to a full member first — membership alone must not grant
    // deletion.
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await updateDoc(babyDoc(ctx.firestore()), {
        memberUids: ["alice", "bob"],
        members: { alice: "owner", bob: "editor" },
      });
    });
    await assertFails(deleteDoc(babyDoc(asBob())));
  });
});

describe("event subcollections", () => {
  const at = (db, sub, id) => doc(db, "babies", BABY, sub, id);

  it("blocks a non-member from reading feedings", async () => {
    await assertFails(getDoc(at(asMallory(), "feedings", "f1")));
  });

  it("blocks a non-member from writing growth measurements", async () => {
    await assertFails(setDoc(at(asMallory(), "growth", "g1"), growth()));
  });

  it("blocks an invitee who has not joined yet", async () => {
    // Holding an invite is not membership until it is accepted.
    await assertFails(getDoc(at(asBob(), "feedings", "f1")));
  });

  it("blocks a subcollection the app does not have", async () => {
    // Was allowed by the old `match /{sub}/{docId}` wildcard: a member could
    // create any collection they liked under a baby, and nothing in the app
    // would ever read it. Storage nobody is watching is storage nobody
    // notices filling up.
    await assertFails(
      setDoc(at(asAlice(), "scratch", "x1"), { anything: true }),
    );
  });
});

// The half that matters most. Validation that rejects a real entry is worse
// than no validation at all: the write is already in the local cache and
// looks saved, and the rejection surfaces whenever the device next reaches
// the server. Every payload here mirrors what the repositories send.
describe("what the app writes today", () => {
  const cases = {
    feedings: feeding,
    diapers: diaper,
    growth: growth,
    pumps: pump,
    meds: med,
    bottles: bottle,
    appointments: appointment,
    checks: check,
    sleeps: sleep,
  };

  for (const [sub, build] of Object.entries(cases)) {
    it(`accepts a ${sub} entry as the app sends it`, async () => {
      await assertSucceeds(
        setDoc(doc(asAlice(), "babies", BABY, sub, "new1"), build()),
      );
    });

    it(`accepts an edit to a ${sub} entry`, async () => {
      await testEnv.withSecurityRulesDisabled(async (ctx) => {
        await setDoc(doc(ctx.firestore(), "babies", BABY, sub, "e1"), build());
      });
      await assertSucceeds(
        updateDoc(doc(asAlice(), "babies", BABY, sub, "e1"), {
          ...build(),
          ...edited(),
        }),
      );
    });
  }

  it("accepts the optional fields left empty, as a quick log does", async () => {
    // The fast path through every sheet: a type, a time, and nothing else.
    await assertSucceeds(
      setDoc(
        doc(asAlice(), "babies", BABY, "feedings", "quick"),
        feeding({
          amountMl: null,
          durationMinutes: null,
          side: null,
          notes: null,
        }),
      ),
    );
  });

  for (const milk of ["expressed", "formula", "wholeMilk"]) {
    it(`accepts a bottle feed of ${milk}`, async () => {
      await assertSucceeds(
        setDoc(
          doc(asAlice(), "babies", BABY, "feedings", `milk-${milk}`),
          feeding({ milk }),
        ),
      );
    });
  }

  it("accepts a bottle feed logged before milk was asked", async () => {
    await assertSucceeds(
      setDoc(
        doc(asAlice(), "babies", BABY, "feedings", "no-milk"),
        feeding({ milk: null }),
      ),
    );
  });

  it("accepts a breast feed with a duration and a side", async () => {
    await assertSucceeds(
      setDoc(
        doc(asAlice(), "babies", BABY, "feedings", "breast"),
        feeding({
          type: "breast",
          amountMl: null,
          durationMinutes: 12,
          side: "left",
          isSnack: true,
        }),
      ),
    );
  });

  it("accepts a bottle numbered onto the shelf", async () => {
    // What saveOrder writes: a position, on every bottle, in one batch.
    await assertSucceeds(
      setDoc(
        doc(asAlice(), "babies", BABY, "bottles", "placed"),
        bottle({ position: 3 }),
      ),
    );
  });

  it("rejects a bottle with nothing in it", async () => {
    // The one required amount in the whole file. A bottle of 0 ml is not a
    // bottle, and a split is stopped client-side from making one — this is
    // the same rule held from the other side.
    await assertFails(
      setDoc(
        doc(asAlice(), "babies", BABY, "bottles", "empty"),
        bottle({ amountMl: 0 }),
      ),
    );
    await assertFails(
      setDoc(
        doc(asAlice(), "babies", BABY, "bottles", "missing"),
        bottle({ amountMl: null }),
      ),
    );
  });

  it("accepts a formula bottle", async () => {
    await assertSucceeds(
      setDoc(
        doc(asAlice(), "babies", BABY, "bottles", "formula"),
        bottle({ kind: "formula" }),
      ),
    );
  });

  for (const slot of ["a", "b", "c", "other"]) {
    it(`accepts a bottle in slot ${slot}`, async () => {
      await assertSucceeds(
        setDoc(
          doc(asAlice(), "babies", BABY, "bottles", `slot-${slot}`),
          bottle({ slot }),
        ),
      );
    });
  }

  it("rejects a slot nobody defined", async () => {
    await assertFails(
      setDoc(
        doc(asAlice(), "babies", BABY, "bottles", "slot-z"),
        bottle({ slot: "z" }),
      ),
    );
  });

  it("accepts a whole milk bottle", async () => {
    await assertSucceeds(
      setDoc(
        doc(asAlice(), "babies", BABY, "bottles", "whole"),
        bottle({ kind: "wholeMilk" }),
      ),
    );
  });

  it("accepts a bottle written before formula was a kind", async () => {
    // `kind` is optional so the field could ship without a rules deploy
    // ahead of it; the client reads a missing one as expressed.
    await assertSucceeds(
      setDoc(
        doc(asAlice(), "babies", BABY, "bottles", "legacy"),
        bottle({ kind: null }),
      ),
    );
  });

  it("rejects a bottle of something else entirely", async () => {
    await assertFails(
      setDoc(
        doc(asAlice(), "babies", BABY, "bottles", "juice"),
        bottle({ kind: "apple juice" }),
      ),
    );
  });

  it("accepts a field the rules have never heard of", async () => {
    // Deliberate: being strict about unknown fields means every new field is
    // a rules deploy before the app can ship it, and rules deploys are a
    // manual step here. A schema that can move is worth more than that.
    await assertSucceeds(
      setDoc(
        doc(asAlice(), "babies", BABY, "feedings", "future"),
        feeding({ nursedInPublic: true }),
      ),
    );
  });
});

describe("attribution", () => {
  it("blocks logging an entry under someone else's name", async () => {
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await updateDoc(babyDoc(ctx.firestore()), {
        memberUids: ["alice", "bob"],
        members: { alice: "owner", bob: "editor" },
      });
    });
    await assertFails(
      setDoc(
        doc(asBob(), "babies", BABY, "feedings", "forged"),
        feeding({ createdBy: "alice" }),
      ),
    );
  });

  it("blocks rewriting who created an entry", async () => {
    await assertFails(
      updateDoc(doc(asAlice(), "babies", BABY, "feedings", "f1"), {
        createdBy: "mallory",
        ...edited(),
      }),
    );
  });

  it("blocks an edit that does not say who made it", async () => {
    await assertFails(
      updateDoc(doc(asAlice(), "babies", BABY, "feedings", "f1"), {
        amountMl: 200,
      }),
    );
  });

  it("blocks an edit signed as somebody else", async () => {
    await assertFails(
      updateDoc(doc(asAlice(), "babies", BABY, "feedings", "f1"), {
        amountMl: 200,
        ...edited("bob"),
      }),
    );
  });
});

describe("malformed entries", () => {
  const rejected = {
    "a time that is a string": feeding({ startTime: "2026-08-13T09:00:00Z" }),
    "a time that is a number": feeding({ startTime: 1786000000 }),
    "a negative amount": feeding({ amountMl: -120 }),
    "an amount that is an object": feeding({ amountMl: { ml: 120 } }),
    "a duration with a fraction": feeding({ durationMinutes: 12.5 }),
    "a negative duration": feeding({ durationMinutes: -5 }),
    "a feed type nobody defined": feeding({ type: "telepathy" }),
    "a side nobody defined": feeding({ side: "middle" }),
    "isSnack as a string": feeding({ isSnack: "yes" }),
    "a milk nobody defined": feeding({ milk: "apple juice" }),
    "notes longer than anything a person types": feeding({
      notes: "x".repeat(1001),
    }),
  };

  for (const [what, payload] of Object.entries(rejected)) {
    it(`rejects ${what}`, async () => {
      await assertFails(
        setDoc(doc(asAlice(), "babies", BABY, "feedings", "bad"), payload),
      );
    });
  }

  it("rejects a diaper size nobody defined", async () => {
    await assertFails(
      setDoc(
        doc(asAlice(), "babies", BABY, "diapers", "bad"),
        diaper({ poopSize: "enormous" }),
      ),
    );
  });

  it("accepts a dry diaper, and one from an app that knows of none", async () => {
    const path = ["babies", BABY, "diapers"];
    await assertSucceeds(
      setDoc(
        doc(asAlice(), ...path, "dry"),
        diaper({ type: "wet", poopSize: null, dry: true }),
      ),
    );
    await assertSucceeds(setDoc(doc(asAlice(), ...path, "older"), diaper()));
  });

  it("rejects a dry mark that is not yes or no", async () => {
    await assertFails(
      setDoc(
        doc(asAlice(), "babies", BABY, "diapers", "bad"),
        diaper({ type: "wet", poopSize: null, dry: "very" }),
      ),
    );
  });

  it("rejects a negative weight", async () => {
    await assertFails(
      setDoc(
        doc(asAlice(), "babies", BABY, "growth", "bad"),
        growth({ weightKg: -1 }),
      ),
    );
  });

  it("rejects an appointment kind nobody defined", async () => {
    await assertFails(
      setDoc(
        doc(asAlice(), "babies", BABY, "appointments", "bad"),
        appointment({ kind: "seance" }),
      ),
    );
  });

  it("rejects a malformed edit, not just a malformed create", async () => {
    await assertFails(
      updateDoc(doc(asAlice(), "babies", BABY, "feedings", "f1"), {
        amountMl: -1,
        ...edited(),
      }),
    );
  });

  it("still accepts notes right up to the cap", async () => {
    await assertSucceeds(
      setDoc(
        doc(asAlice(), "babies", BABY, "feedings", "long"),
        feeding({ notes: "x".repeat(1000) }),
      ),
    );
  });
});

describe("invite acceptance", () => {
  it("lets an invited user add exactly themselves", async () => {
    await assertSucceeds(
      updateDoc(babyDoc(asBob()), {
        memberUids: ["alice", "bob"],
        members: { alice: "owner", bob: "editor" },
      }),
    );
  });

  it("blocks a user with no matching invite", async () => {
    await assertFails(
      updateDoc(babyDoc(asMallory()), {
        memberUids: ["alice", "mallory"],
        members: { alice: "owner", mallory: "editor" },
      }),
    );
  });

  it("blocks an invitee from dropping the existing members", async () => {
    await assertFails(
      updateDoc(babyDoc(asBob()), {
        memberUids: ["bob"],
        members: { bob: "owner" },
      }),
    );
  });

  it("blocks an invitee from seizing ownership", async () => {
    await assertFails(
      updateDoc(babyDoc(asBob()), {
        ownerUid: "bob",
        memberUids: ["alice", "bob"],
        members: { alice: "owner", bob: "editor" },
      }),
    );
  });

  it("lets the invitee read their own invite", async () => {
    await assertSucceeds(
      getDoc(doc(asBob(), "babies", BABY, "invites", BOB_EMAIL)),
    );
  });

  it("blocks an unrelated user from reading someone else's invite", async () => {
    await assertFails(
      getDoc(doc(asMallory(), "babies", BABY, "invites", BOB_EMAIL)),
    );
  });
});

describe("who may issue and revoke invites", () => {
  const CAROL_EMAIL = "carol@example.com";

  /** Adds bob as an ordinary (non-owner) member, bypassing rules. */
  async function addBobAsMember() {
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await updateDoc(babyDoc(ctx.firestore()), {
        memberUids: ["alice", "bob"],
        members: { alice: "owner", bob: "editor" },
      });
    });
  }

  const inviteRef = (db, email) => doc(db, "babies", BABY, "invites", email);

  const newInvite = (email) => ({
    email,
    role: "editor",
    invitedByUid: "alice",
  });

  it("lets the owner invite someone", async () => {
    await assertSucceeds(
      setDoc(inviteRef(asAlice(), CAROL_EMAIL), newInvite(CAROL_EMAIL)),
    );
  });

  it("blocks a caregiver from inviting anyone", async () => {
    // Growing the roster is the same authority the update rules withhold from
    // a caregiver; letting them do it via an invite would route around that.
    await addBobAsMember();
    await assertFails(
      setDoc(inviteRef(asBob(), CAROL_EMAIL), newInvite(CAROL_EMAIL)),
    );
  });

  it("blocks a stranger from inviting anyone", async () => {
    await assertFails(
      setDoc(inviteRef(asMallory(), CAROL_EMAIL), newInvite(CAROL_EMAIL)),
    );
  });

  it("lets the owner revoke an invite", async () => {
    await assertSucceeds(deleteDoc(inviteRef(asAlice(), BOB_EMAIL)));
  });

  it("blocks a caregiver from revoking someone else's invite", async () => {
    await addBobAsMember();
    // Bob is a member here, but carol's invite is not his to revoke — so the
    // invitee escape hatch does not cover him either.
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(
        inviteRef(ctx.firestore(), CAROL_EMAIL),
        newInvite(CAROL_EMAIL),
      );
    });
    await assertFails(deleteDoc(inviteRef(asBob(), CAROL_EMAIL)));
  });

  it("still lets the invitee delete their own on accept or decline", async () => {
    // acceptInvite and declineInvite both delete the invite as the invitee,
    // so tightening the member path must not close this one.
    await assertSucceeds(deleteDoc(inviteRef(asBob(), BOB_EMAIL)));
  });

  it("still lets a caregiver see pending invites", async () => {
    // The Caregivers screen lists them for every member; only the actions are
    // owner-only.
    await addBobAsMember();
    await assertSucceeds(getDoc(inviteRef(asBob(), BOB_EMAIL)));
  });
});

describe("membership changes", () => {
  /** Promotes bob to a full member, bypassing rules. */
  async function makeBobAMember() {
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await updateDoc(babyDoc(ctx.firestore()), {
        memberUids: ["alice", "bob"],
        members: { alice: "owner", bob: "editor" },
      });
    });
  }

  it("lets a caregiver save their own name", async () => {
    await makeBobAMember();
    await assertSucceeds(
      updateDoc(babyDoc(asBob()), { "memberNames.bob": "Bob Smith" }),
    );
  });

  it("but not anyone else's", async () => {
    await makeBobAMember();
    await assertFails(
      updateDoc(babyDoc(asBob()), { "memberNames.alice": "Not Alice" }),
    );
  });

  it("refuses a name that is not a short string", async () => {
    await makeBobAMember();
    await assertFails(
      updateDoc(babyDoc(asBob()), { "memberNames.bob": "x".repeat(101) }),
    );
    await assertFails(updateDoc(babyDoc(asBob()), { "memberNames.bob": 42 }));
  });

  it("lets the owner remove a caregiver and their name with them", async () => {
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await updateDoc(babyDoc(ctx.firestore()), {
        memberUids: ["alice", "bob"],
        members: { alice: "owner", bob: "editor" },
        memberNames: { alice: "Alice", bob: "Bob" },
      });
    });
    await assertSucceeds(
      updateDoc(babyDoc(asAlice()), {
        memberUids: ["alice"],
        members: { alice: "owner" },
        memberNames: { alice: "Alice" },
      }),
    );
  });

  it("lets a caregiver leave and take their name with them", async () => {
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await updateDoc(babyDoc(ctx.firestore()), {
        memberUids: ["alice", "bob"],
        members: { alice: "owner", bob: "editor" },
        memberNames: { alice: "Alice", bob: "Bob" },
      });
    });
    await assertSucceeds(
      updateDoc(babyDoc(asBob()), {
        memberUids: ["alice"],
        members: { alice: "owner" },
        memberNames: { alice: "Alice" },
      }),
    );
  });

  it("lets any member edit the profile fields", async () => {
    await makeBobAMember();
    await assertSucceeds(updateDoc(babyDoc(asBob()), { name: "Ada B" }));
  });

  it("lets the owner remove a caregiver", async () => {
    await makeBobAMember();
    await assertSucceeds(
      updateDoc(babyDoc(asAlice()), {
        memberUids: ["alice"],
        members: { alice: "owner" },
      }),
    );
  });

  it("lets a caregiver remove themselves", async () => {
    await makeBobAMember();
    await assertSucceeds(
      updateDoc(babyDoc(asBob()), {
        memberUids: ["alice"],
        members: { alice: "owner" },
      }),
    );
  });

  it("blocks a caregiver from removing someone else", async () => {
    // carol and bob are both editors; neither may evict the other.
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await updateDoc(babyDoc(ctx.firestore()), {
        memberUids: ["alice", "bob", "carol"],
        members: { alice: "owner", bob: "editor", carol: "editor" },
      });
    });
    await assertFails(
      updateDoc(babyDoc(asBob()), {
        memberUids: ["alice", "bob"],
        members: { alice: "owner", bob: "editor" },
      }),
    );
  });

  it("blocks a caregiver from removing the owner", async () => {
    await makeBobAMember();
    await assertFails(
      updateDoc(babyDoc(asBob()), {
        memberUids: ["bob"],
        members: { bob: "editor" },
      }),
    );
  });

  it("blocks a caregiver from seizing ownership", async () => {
    // The worst case: an editor rewrites ownerUid to themselves, which would
    // also hand them the owner-only delete.
    await makeBobAMember();
    await assertFails(updateDoc(babyDoc(asBob()), { ownerUid: "bob" }));
  });

  it("blocks the owner from handing ownership to someone else", async () => {
    await makeBobAMember();
    await assertFails(updateDoc(babyDoc(asAlice()), { ownerUid: "bob" }));
  });
});

describe("fcm tokens", () => {
  it("lets a user register a token under their own uid", async () => {
    await assertSucceeds(
      setDoc(doc(asAlice(), "fcmTokens", "token-a"), { uid: "alice" }),
    );
  });

  it("blocks registering a token under someone else's uid", async () => {
    await assertFails(
      setDoc(doc(asMallory(), "fcmTokens", "token-b"), { uid: "alice" }),
    );
  });

  it("blocks reading another user's token", async () => {
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(doc(ctx.firestore(), "fcmTokens", "token-a"), {
        uid: "alice",
      });
    });
    await assertFails(getDoc(doc(asMallory(), "fcmTokens", "token-a")));
    await assertSucceeds(getDoc(doc(asAlice(), "fcmTokens", "token-a")));
  });
});

// --- Deleting a baby and everything under it (#28) -------------------------
//
// Firestore does not delete subcollections with their parent, and every
// subcollection rule here reads the baby document to check membership. So the
// order is not a preference: parent-first strands the data behind rules that
// can no longer resolve, for good.
describe("deleting a baby's data", () => {
  const seed = async () => {
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      const db = ctx.firestore();
      await setDoc(doc(db, "babies/del1"), {
        name: "Ada",
        ownerUid: "alice",
        memberUids: ["alice", "bob"],
        members: { alice: "owner", bob: "editor" },
      });
      await setDoc(doc(db, "babies/del1/feedings/f1"), {
        type: "bottle", startTime: new Date(), createdBy: "alice",
      });
      await setDoc(doc(db, "babies/del1/diapers/d1"), {
        type: "wet", time: new Date(), createdBy: "alice",
      });
      await setDoc(doc(db, "babies/del1/invites/x@y.com"), {
        email: "x@y.com", role: "editor", invitedByUid: "alice",
      });
    });
  };

  it("lets the owner clear the children while the baby still exists", async () => {
    await seed();
    const owner = asAlice();

    await assertSucceeds(deleteDoc(doc(owner, "babies/del1/feedings/f1")));
    await assertSucceeds(deleteDoc(doc(owner, "babies/del1/diapers/d1")));
    await assertSucceeds(deleteDoc(doc(owner, "babies/del1/invites/x@y.com")));
    await assertSucceeds(deleteDoc(doc(owner, "babies/del1")));

    // Nothing left anywhere, which is the whole claim.
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      const db = ctx.firestore();
      for (const path of [
        "babies/del1",
        "babies/del1/feedings/f1",
        "babies/del1/diapers/d1",
        "babies/del1/invites/x@y.com",
      ]) {
        const snap = await getDoc(doc(db, path));
        assert.equal(snap.exists(), false, `${path} survived`);
      }
    });
  });

  it("strands the children if the baby goes first", async () => {
    // The bug this replaces, kept as a test because it is the reason the
    // order exists. Delete the parent and the feeding is still stored and no
    // longer reachable by anyone — not readable, not deletable, for good.
    await seed();
    const owner = asAlice();

    await assertSucceeds(deleteDoc(doc(owner, "babies/del1")));

    let survived = false;
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      survived = (
        await getDoc(doc(ctx.firestore(), "babies/del1/feedings/f1"))
      ).exists();
    });
    assert.equal(survived, true, "the feeding should still be stored");

    await assertFails(getDoc(doc(owner, "babies/del1/feedings/f1")));
    await assertFails(deleteDoc(doc(owner, "babies/del1/feedings/f1")));
  });

  it("does not let a member delete the baby, only the owner", async () => {
    await seed();
    await assertFails(deleteDoc(doc(asBob(), "babies/del1")));
  });

  it("but a member may clear the entries, so the sweep is not owner-gated", async () => {
    await seed();
    await assertSucceeds(deleteDoc(doc(asBob(), "babies/del1/feedings/f1")));
  });
});

// --- Leaving the allowlist (#28) -------------------------------------------
//
// Deleting an account has to take the address with it, or the deletion keeps
// the one piece of it that identifies a person.
describe("removing your own allowlist entry", () => {
  beforeEach(async () => {
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      const db = ctx.firestore();
      await setDoc(doc(db, "allowedUsers", ALICE_EMAIL), { note: "owner" });
      await setDoc(doc(db, "allowedUsers", BOB_EMAIL), { note: "invited" });
    });
  });

  it("lets you delete your own", async () => {
    await assertSucceeds(deleteDoc(doc(asAlice(), "allowedUsers", ALICE_EMAIL)));
  });

  it("does not let you delete anybody else's", async () => {
    // The whole risk in loosening this rule: the allowlist is what keeps the
    // app private, so one caregiver must not be able to evict another.
    await assertFails(deleteDoc(doc(asAlice(), "allowedUsers", BOB_EMAIL)));
    await assertFails(deleteDoc(doc(asMallory(), "allowedUsers", ALICE_EMAIL)));
  });

  it("matches the address case-insensitively, as the read does", async () => {
    const shouting = testEnv
      .authenticatedContext("alice", { email: "Alice@Example.COM" })
      .firestore();
    await assertSucceeds(deleteDoc(doc(shouting, "allowedUsers", ALICE_EMAIL)));
  });

  it("still refuses a signed-out caller", async () => {
    await assertFails(deleteDoc(doc(asAnon(), "allowedUsers", ALICE_EMAIL)));
  });

  it("does not open the door to writing one", async () => {
    // There is no create rule, so leaving is one-way: coming back means
    // someone adding the address again by hand.
    await assertFails(
      setDoc(doc(asAlice(), "allowedUsers", "newcomer@example.com"), {}),
    );
    await assertFails(setDoc(doc(asAlice(), "allowedUsers", ALICE_EMAIL), {}));
  });
});

// The writes the fridge makes to keep every device's slots the same:
// placing a bottle that has none, a drag that swaps two, and saving from a
// bottle's sheet. Made by Bob, a caregiver who did not add the bottles —
// a slot move is as often one parent's as the other's.
describe("fridge slots, between caregivers", () => {
  beforeEach(async () => {
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      const db = ctx.firestore();
      await setDoc(babyDoc(db), {
        name: "Ada",
        ownerUid: "alice",
        memberUids: ["alice", "bob"],
        members: { alice: "owner", bob: "editor" },
      });
      const bottles = (id) => doc(db, "babies", BABY, "bottles", id);
      await setDoc(bottles("x"), bottle({ slot: "a" }));
      await setDoc(bottles("y"), bottle({ slot: "c" }));
      // Saved by an app from before slots.
      await setDoc(bottles("legacy"), bottle());
    });
  });

  const bottleRef = (db, id) => doc(db, "babies", BABY, "bottles", id);
  const moved = (slot) => ({ slot, ...edited("bob") });

  it("places a bottle saved without a slot", async () => {
    const db = asBob();
    const batch = writeBatch(db);
    batch.update(bottleRef(db, "legacy"), moved("b"));
    await assertSucceeds(batch.commit());
  });

  it("swaps two bottles in one batch, as a drag does", async () => {
    const db = asBob();
    const batch = writeBatch(db);
    batch.update(bottleRef(db, "x"), moved("c"));
    batch.update(bottleRef(db, "y"), moved("a"));
    await assertSucceeds(batch.commit());
  });

  it("saves a bottle's sheet with its new slot", async () => {
    const db = asBob();
    await assertSucceeds(
      updateDoc(bottleRef(db, "y"), {
        filledAt: AT,
        amountMl: 80,
        kind: "formula",
        position: null,
        notes: null,
        slot: "b",
        ...edited("bob"),
      }),
    );
  });

  it("records when a bottle took its slot", async () => {
    // Settles which bottle keeps a letter two devices filled at once.
    const db = asBob();
    const batch = writeBatch(db);
    batch.update(bottleRef(db, "legacy"), {
      ...moved("b"),
      slottedAt: Timestamp.now(),
    });
    await assertSucceeds(batch.commit());
    await assertSucceeds(
      setDoc(
        bottleRef(db, "pumped"),
        bottle({ slot: "other", slottedAt: Timestamp.now(), ...stamped("bob") }),
      ),
    );
  });

  it("still refuses a slot move that does not own up to who made it", async () => {
    const db = asBob();
    await assertFails(
      updateDoc(bottleRef(db, "x"), { slot: "b", ...edited("alice") }),
    );
  });
});

// Pouring one bottle into another (#35): the kept bottle takes the sum and
// the older time, and the poured one goes, in one batch. Made by Bob, who
// added neither — whoever is at the fridge pours.
describe("combining two bottles, between caregivers", () => {
  beforeEach(async () => {
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      const db = ctx.firestore();
      await setDoc(babyDoc(db), {
        name: "Ada",
        ownerUid: "alice",
        memberUids: ["alice", "bob"],
        members: { alice: "owner", bob: "editor" },
      });
      const bottles = (id) => doc(db, "babies", BABY, "bottles", id);
      await setDoc(bottles("kept"), bottle({ amountMl: 80, notes: "left" }));
      await setDoc(bottles("poured"), bottle({ amountMl: 30 }));
    });
  });

  const bottleRef = (db, id) => doc(db, "babies", BABY, "bottles", id);

  it("updates one and deletes the other in one batch", async () => {
    const db = asBob();
    const batch = writeBatch(db);
    batch.update(bottleRef(db, "kept"), {
      filledAt: AT,
      amountMl: 110,
      kind: "expressed",
      notes: "left · for daycare",
      ...edited("bob"),
    });
    batch.delete(bottleRef(db, "poured"));
    await assertSucceeds(batch.commit());
  });

  it("pours part of one, leaving the rest in it", async () => {
    // A partial pour: both bottles stay, one fuller and one emptier.
    const db = asBob();
    const batch = writeBatch(db);
    batch.update(bottleRef(db, "kept"), {
      filledAt: AT,
      amountMl: 100,
      kind: "expressed",
      notes: "left",
      ...edited("bob"),
    });
    batch.update(bottleRef(db, "poured"), { amountMl: 10, ...edited("bob") });
    await assertSucceeds(batch.commit());
  });

  it("still refuses the batch when it does not own up to who made it", async () => {
    const db = asBob();
    const batch = writeBatch(db);
    batch.update(bottleRef(db, "kept"), { amountMl: 110, ...edited("alice") });
    batch.delete(bottleRef(db, "poured"));
    await assertFails(batch.commit());
  });
});

// Doses of medicine (#37): what is accepted, what is refused, and that the
// other caregiver can correct a dose they did not log.
describe("medicine", () => {
  beforeEach(async () => {
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(babyDoc(ctx.firestore()), {
        name: "Ada",
        ownerUid: "alice",
        memberUids: ["alice", "bob"],
        members: { alice: "owner", bob: "editor" },
      });
    });
  });

  const medRef = (db, id) => doc(db, "babies", BABY, "meds", id);

  it("accepts a dose with no amount written down", async () => {
    await assertSucceeds(
      setDoc(medRef(asAlice(), "no-dose"), med({ dose: null, unit: null })),
    );
  });

  for (const unit of ["ml", "mg", "drops", "tablet", "puff"]) {
    it(`accepts a dose in ${unit}`, async () => {
      await assertSucceeds(setDoc(medRef(asAlice(), `u-${unit}`), med({ unit })));
    });
  }

  it("refuses a dose with no name", async () => {
    await assertFails(setDoc(medRef(asAlice(), "nameless"), med({ name: "" })));
  });

  it("refuses a name past 60 characters", async () => {
    await assertFails(
      setDoc(medRef(asAlice(), "long"), med({ name: "x".repeat(61) })),
    );
  });

  it("refuses a dose of nothing, or less", async () => {
    await assertFails(setDoc(medRef(asAlice(), "zero"), med({ dose: 0 })));
    await assertFails(setDoc(medRef(asAlice(), "neg"), med({ dose: -1 })));
  });

  it("refuses a unit the app does not offer", async () => {
    await assertFails(setDoc(medRef(asAlice(), "cup"), med({ unit: "cup" })));
  });

  it("accepts a wait before the next dose, in whole hours", async () => {
    await assertSucceeds(setDoc(medRef(asAlice(), "wait"), med({ waitHours: 6 })));
  });

  it("refuses a wait of nothing, of a fraction, or past a week", async () => {
    await assertFails(setDoc(medRef(asAlice(), "w0"), med({ waitHours: 0 })));
    await assertFails(setDoc(medRef(asAlice(), "wf"), med({ waitHours: 2.5 })));
    await assertFails(setDoc(medRef(asAlice(), "wl"), med({ waitHours: 200 })));
  });

  it("lets the other caregiver correct a dose", async () => {
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(medRef(ctx.firestore(), "given"), med());
    });
    await assertSucceeds(
      updateDoc(medRef(asBob(), "given"), { dose: 5, ...edited("bob") }),
    );
  });
});

describe("the daily checklist", () => {
  beforeEach(async () => {
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(babyDoc(ctx.firestore()), {
        name: "Ada",
        ownerUid: "alice",
        memberUids: ["alice", "bob"],
        members: { alice: "owner", bob: "editor" },
      });
    });
  });

  const item = (id) => ({ id, label: id, icon: "other" });
  const checkRef = (db, id) => doc(db, "babies", BABY, "checks", id);

  it("lets any caregiver set the list, as the app sends it", async () => {
    await assertSucceeds(
      updateDoc(babyDoc(asBob()), {
        checklist: [{ id: "vitamin-d", label: "Vitamin D", icon: "vitamin" }],
      }),
    );
  });

  it("refuses a list past twelve items", async () => {
    const thirteen = Array.from({ length: 13 }, (_, i) => item(`i${i}`));
    await assertFails(updateDoc(babyDoc(asAlice()), { checklist: thirteen }));
  });

  it("refuses a checklist that is not a list", async () => {
    await assertFails(
      updateDoc(babyDoc(asAlice()), { checklist: { a: item("a") } }),
    );
  });

  it("still lets a profile without one be edited", async () => {
    await assertSucceeds(updateDoc(babyDoc(asAlice()), { name: "Ada B" }));
  });

  it("lets the other caregiver untick it", async () => {
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(checkRef(ctx.firestore(), "c1"), check());
    });
    await assertSucceeds(deleteDoc(checkRef(asBob(), "c1")));
  });

  it("refuses a tick with no item, or someone else's name on it", async () => {
    await assertFails(setDoc(checkRef(asAlice(), "none"), check({ itemId: "" })));
    await assertFails(
      setDoc(checkRef(asAlice(), "forged"), check({ ...stamped("bob") })),
    );
  });

  it("accepts a tick saved before it carried the item's name", async () => {
    const { label, ...old } = check();
    await assertSucceeds(setDoc(checkRef(asAlice(), "old"), old));
  });

  it("accepts a timed session, in whole minutes", async () => {
    await assertSucceeds(
      setDoc(checkRef(asAlice(), "t1"), check({ itemId: "tummy-time", minutes: 12 })),
    );
  });

  it("refuses a session of nothing, a fraction, or past four hours", async () => {
    await assertFails(setDoc(checkRef(asAlice(), "t0"), check({ minutes: 0 })));
    await assertFails(setDoc(checkRef(asAlice(), "tf"), check({ minutes: 2.5 })));
    await assertFails(setDoc(checkRef(asAlice(), "tl"), check({ minutes: 241 })));
  });

  it("keeps a non-member out", async () => {
    await assertFails(setDoc(checkRef(asMallory(), "m1"), check()));
    await assertFails(getDoc(checkRef(asMallory(), "m1")));
  });
});

describe("a stay in someone else's care", () => {
  const stay = (over = {}) => ({
    droppedAt: AT,
    pickedUpAt: null,
    carer: "Grandparents",
    autoFeed: true,
    amountMl: 120,
    milk: "expressed",
    intervalMinutes: 180,
    autoUntil: null,
    ...stamped(),
    ...over,
  });
  const stayRef = (db, id) => doc(db, "babies", BABY, "stays", id);

  it("accepts a drop-off as the app writes it", async () => {
    await assertSucceeds(setDoc(stayRef(asAlice(), "s1"), stay()));
    await assertSucceeds(
      setDoc(stayRef(asAlice(), "s2"), stay({ autoFeed: false, amountMl: null, milk: null })),
    );
  });

  it("refuses a gap too short or too long, or a carer that is not a name", async () => {
    await assertFails(setDoc(stayRef(asAlice(), "b1"), stay({ intervalMinutes: 5 })));
    await assertFails(setDoc(stayRef(asAlice(), "b2"), stay({ intervalMinutes: 2000 })));
    await assertFails(setDoc(stayRef(asAlice(), "b3"), stay({ intervalMinutes: 90.5 })));
    await assertFails(setDoc(stayRef(asAlice(), "b4"), stay({ carer: "x".repeat(61) })));
    await assertFails(setDoc(stayRef(asAlice(), "b5"), stay({ milk: "juice" })));
  });

  it("takes a pick-up, and how far the automatic feeds have got", async () => {
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(stayRef(ctx.firestore(), "e1"), stay());
    });
    await assertSucceeds(
      updateDoc(stayRef(asAlice(), "e1"), { autoUntil: AT, ...edited() }),
    );
    await assertSucceeds(
      updateDoc(stayRef(asAlice(), "e1"), { pickedUpAt: AT, ...edited() }),
    );
    await assertSucceeds(deleteDoc(stayRef(asAlice(), "e1")));
  });

  it("keeps a non-member out", async () => {
    await assertFails(setDoc(stayRef(asMallory(), "m"), stay({ ...stamped("mallory") })));
    await assertFails(getDoc(stayRef(asMallory(), "m")));
  });

  it("lets an automatic feed be written under its own id", async () => {
    const feedRef = doc(asAlice(), "babies", BABY, "feedings", "auto-s1-1700000000000");
    await assertSucceeds(
      setDoc(feedRef, {
        type: "bottle",
        startTime: AT,
        durationMinutes: null,
        amountMl: 120,
        side: null,
        notes: "At Grandparents",
        isSnack: false,
        milk: "expressed",
        ...stamped(),
      }),
    );
  });
});

describe("sleeps", () => {
  const sleepRef = (db, id) => doc(db, "babies", BABY, "sleeps", id);

  it("accepts a sleep still going, as the one-tap start writes it", async () => {
    await assertSucceeds(setDoc(sleepRef(asAlice(), "s1"), sleep({ end: null })));
  });

  it("refuses a waking at or before falling asleep", async () => {
    await assertFails(setDoc(sleepRef(asAlice(), "b1"), sleep({ end: AT })));
    await assertFails(
      setDoc(
        sleepRef(asAlice(), "b2"),
        sleep({ end: Timestamp.fromDate(new Date("2026-08-13T08:00:00Z")) }),
      ),
    );
  });

  it("refuses a start that is not a time, or notes that run on", async () => {
    await assertFails(setDoc(sleepRef(asAlice(), "b3"), sleep({ start: "9am" })));
    await assertFails(setDoc(sleepRef(asAlice(), "b4"), sleep({ start: null })));
    await assertFails(setDoc(sleepRef(asAlice(), "b5"), sleep({ end: "later" })));
    await assertFails(
      setDoc(sleepRef(asAlice(), "b6"), sleep({ notes: "x".repeat(1001) })),
    );
  });

  it("takes a waking, and its undo, as updates to the end alone", async () => {
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(sleepRef(ctx.firestore(), "e1"), sleep({ end: null }));
    });
    await assertSucceeds(
      updateDoc(sleepRef(asAlice(), "e1"), { end: AT_PLUS_90, ...edited() }),
    );
    await assertSucceeds(
      updateDoc(sleepRef(asAlice(), "e1"), { end: null, ...edited() }),
    );
    await assertFails(
      updateDoc(sleepRef(asAlice(), "e1"), { end: AT, ...edited() }),
    );
    await assertSucceeds(deleteDoc(sleepRef(asAlice(), "e1")));
  });

  it("keeps a non-member out", async () => {
    await assertFails(
      setDoc(sleepRef(asMallory(), "m"), sleep({ ...stamped("mallory") })),
    );
    await assertFails(getDoc(sleepRef(asMallory(), "m")));
  });
});

describe("the diaper stock, retired", () => {
  const line = (over = {}) => ({
    action: "added",
    at: AT,
    count: 44,
    notes: null,
    ...stamped(),
    ...over,
  });
  const stockRef = (db, id) => doc(db, "babies", BABY, "diaperStock", id);

  it("takes nothing new, however well formed", async () => {
    await assertFails(setDoc(stockRef(asAlice(), "s1"), line()));
    await assertFails(
      setDoc(stockRef(asAlice(), "s2"), line({ action: "counted", count: 0 })),
    );
  });

  it("lets a member read and delete what is left, not edit it", async () => {
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(stockRef(ctx.firestore(), "e1"), line());
    });
    await assertSucceeds(getDoc(stockRef(asAlice(), "e1")));
    await assertFails(
      updateDoc(stockRef(asAlice(), "e1"), { count: 99, ...edited() }),
    );
    await assertSucceeds(deleteDoc(stockRef(asAlice(), "e1")));
  });

  it("keeps a non-member out", async () => {
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(stockRef(ctx.firestore(), "m"), line());
    });
    await assertFails(getDoc(stockRef(asMallory(), "m")));
    await assertFails(deleteDoc(stockRef(asMallory(), "m")));
  });
});

describe("the fridge's history", () => {
  const entry = (over = {}) => ({
    action: "removed",
    at: AT,
    bottleId: "bottle1",
    amountMl: 120,
    kind: "expressed",
    filledAt: AT,
    notes: null,
    otherMl: null,
    ...stamped(),
    ...over,
  });
  const logRef = (db, id) => doc(db, "babies", BABY, "fridgeLog", id);

  for (const action of ["added", "removed", "fed", "split", "combined", "restored"]) {
    it(`accepts a ${action} entry as the app writes it`, async () => {
      await assertSucceeds(
        setDoc(logRef(asAlice(), `e-${action}`), entry({ action, otherMl: 40 })),
      );
    });
  }

  it("refuses an action the app does not have", async () => {
    await assertFails(setDoc(logRef(asAlice(), "x"), entry({ action: "drank" })));
  });

  it("refuses an empty bottle, or none named", async () => {
    await assertFails(setDoc(logRef(asAlice(), "z"), entry({ amountMl: 0 })));
    await assertFails(setDoc(logRef(asAlice(), "n"), entry({ bottleId: "" })));
  });

  it("is not edited after it is written", async () => {
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(logRef(ctx.firestore(), "e1"), entry());
    });
    await assertFails(
      updateDoc(logRef(asAlice(), "e1"), { amountMl: 999, ...edited() }),
    );
  });

  it("keeps a non-member out", async () => {
    await assertFails(setDoc(logRef(asMallory(), "m"), entry({ ...stamped("mallory") })));
    await assertFails(getDoc(logRef(asMallory(), "m")));
  });

  it("puts a removed bottle back under its old id", async () => {
    await assertSucceeds(
      setDoc(doc(asAlice(), "babies", BABY, "bottles", "bottle1"), bottle()),
    );
  });
  it("names the pump session a bottle is from, or none", async () => {
    const bottleRef = (id) => doc(asAlice(), "babies", BABY, "bottles", id);
    await assertSucceeds(setDoc(bottleRef("from1"), bottle({ pumpId: "pump1" })));
    await assertSucceeds(setDoc(bottleRef("from2"), bottle({ pumpId: null })));
    await assertSucceeds(
      setDoc(logRef(asAlice(), "p1"), entry({ action: "added", pumpId: "pump1" })),
    );
  });

  it("keeps the ages a combined bottle holds", async () => {
    const bottleRef = (id) => doc(asAlice(), "babies", BABY, "bottles", id);
    const parts = [
      { at: AT, ml: 60 },
      { at: AT, ml: 30 },
    ];
    await assertSucceeds(setDoc(bottleRef("mix1"), bottle({ parts })));
    await assertSucceeds(setDoc(bottleRef("mix2"), bottle({ parts: null })));
    await assertSucceeds(
      setDoc(logRef(asAlice(), "mix3"), entry({ action: "combined", parts })),
    );
  });

  it("keeps when a bottle was made the one up next", async () => {
    const bottleRef = (id) => doc(asAlice(), "babies", BABY, "bottles", id);
    await assertSucceeds(setDoc(bottleRef("q1"), bottle({ queuedAt: AT })));
    await assertSucceeds(setDoc(bottleRef("q2"), bottle({ queuedAt: null })));
    await assertFails(setDoc(bottleRef("q3"), bottle({ queuedAt: true })));
  });

  it("keeps what the milk is kept in: a bottle or a container", async () => {
    const bottleRef = (id) => doc(asAlice(), "babies", BABY, "bottles", id);
    await assertSucceeds(setDoc(bottleRef("v1"), bottle({ vessel: "container" })));
    await assertSucceeds(setDoc(bottleRef("v2"), bottle({ vessel: "bottle" })));
    await assertSucceeds(
      setDoc(logRef(asAlice(), "v3"), entry({ vessel: "container" })),
    );
    await assertFails(setDoc(bottleRef("v4"), bottle({ vessel: "jug" })));
    await assertFails(setDoc(logRef(asAlice(), "v5"), entry({ vessel: 3 })));
  });

  it("keeps where a bottle stands, as a time", async () => {
    const bottleRef = (id) => doc(asAlice(), "babies", BABY, "bottles", id);
    await assertSucceeds(setDoc(bottleRef("place1"), bottle({ placeAt: AT })));
    await assertSucceeds(
      setDoc(logRef(asAlice(), "place2"), entry({ placeAt: AT })),
    );
    await assertFails(setDoc(bottleRef("place3"), bottle({ placeAt: "front" })));
  });

  it("refuses ages that are not times and amounts", async () => {
    const bottleRef = (id) => doc(asAlice(), "babies", BABY, "bottles", id);
    const p = { at: AT, ml: 10 };
    await assertFails(setDoc(bottleRef("bad5"), bottle({ parts: [p] })));
    await assertFails(setDoc(bottleRef("bad6"), bottle({ parts: [p, p, p, p, p] })));
    await assertFails(setDoc(bottleRef("bad7"), bottle({ parts: [p, { at: AT, ml: 0 }] })));
    await assertFails(setDoc(bottleRef("bad8"), bottle({ parts: [p, { at: "x", ml: 5 }] })));
    await assertFails(
      setDoc(bottleRef("bad9"), bottle({ parts: [p, p, { ...p, extra: 1 }] })),
    );
    await assertFails(setDoc(bottleRef("bad10"), bottle({ parts: "lots" })));
  });

  it("refuses a pump session that is not an id", async () => {
    const bottleRef = (id) => doc(asAlice(), "babies", BABY, "bottles", id);
    await assertFails(setDoc(bottleRef("bad1"), bottle({ pumpId: "" })));
    await assertFails(setDoc(bottleRef("bad2"), bottle({ pumpId: 7 })));
    await assertFails(setDoc(bottleRef("bad3"), bottle({ pumpId: "x".repeat(65) })));
    await assertFails(setDoc(logRef(asAlice(), "bad4"), entry({ pumpId: "" })));
  });
});
