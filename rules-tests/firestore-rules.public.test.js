import { after, before, beforeEach, describe, it } from "node:test";
import { readFileSync } from "node:fs";
import assert from "node:assert/strict";

import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from "@firebase/rules-unit-testing";
import { deleteDoc, doc, getDoc, setDoc, updateDoc } from "firebase/firestore";

const BABY = "baby1";
const ALICE_EMAIL = "alice@example.com";
const MALLORY_EMAIL = "mallory@example.com";

const privateRules = readFileSync(
  new URL("../firestore.rules", import.meta.url),
  "utf8",
);
const publicRules = readFileSync(
  new URL("../firestore.public.rules", import.meta.url),
  "utf8",
);

let testEnv;

before(async () => {
  testEnv = await initializeTestEnvironment({
    projectId: "demo-baby-app-public",
    firestore: {
      rules: publicRules,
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
  await testEnv.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db, "babies", BABY), {
      name: "Ada",
      ownerUid: "alice",
      memberUids: ["alice"],
      members: { alice: "owner" },
    });
  });
});

const asMallory = () =>
  testEnv.authenticatedContext("mallory", { email: MALLORY_EMAIL }).firestore();
const asAnon = () => testEnv.unauthenticatedContext().firestore();

describe("public Firestore rules (#67)", () => {
  it("stay identical to private firestore.rules outside mayStartHousehold()", () => {
    const normalize = (src) =>
      src
        .replace(/\r\n/g, "\n")
        .replace(
          /^[ \t]*(?:\/\/.*\n[ \t]*)*function mayStartHousehold\(\) \{[\s\S]*?\n[ \t]*\}/m,
          "    /* mayStartHousehold */",
        );

    assert.equal(normalize(publicRules), normalize(privateRules));
  });

  it("allows any signed-in user to create their own household without allowedUsers", async () => {
    await assertSucceeds(
      setDoc(doc(asMallory(), "babies", "mallory-baby"), {
        name: "Milo",
        ownerUid: "mallory",
        memberUids: ["mallory"],
        members: { mallory: "owner" },
      }),
    );
  });

  it("still blocks unauthenticated baby creation", async () => {
    await assertFails(
      setDoc(doc(asAnon(), "babies", "anon-baby"), {
        name: "Anon",
        ownerUid: "anon",
        memberUids: ["anon"],
        members: { anon: "owner" },
      }),
    );
  });

  it("still blocks creating a baby owned by another user or adding other members", async () => {
    await assertFails(
      setDoc(doc(asMallory(), "babies", "spoof1"), {
        name: "Spoof",
        ownerUid: "alice",
        memberUids: ["alice"],
        members: { alice: "owner" },
      }),
    );
    await assertFails(
      setDoc(doc(asMallory(), "babies", "spoof2"), {
        name: "Spoof",
        ownerUid: "mallory",
        memberUids: ["mallory", "alice"],
        members: { mallory: "owner", alice: "editor" },
      }),
    );
  });

  it("still isolates another household's baby from non-members", async () => {
    await assertFails(getDoc(doc(asMallory(), "babies", BABY)));
    await assertFails(
      updateDoc(doc(asMallory(), "babies", BABY), { name: "Hijacked" }),
    );
    await assertFails(deleteDoc(doc(asMallory(), "babies", BABY)));
  });

  it("allows deleting one's own (absent) allowedUsers entry during account deletion", async () => {
    await assertSucceeds(deleteDoc(doc(asMallory(), "allowedUsers", MALLORY_EMAIL)));
    await assertFails(deleteDoc(doc(asMallory(), "allowedUsers", ALICE_EMAIL)));
  });
});
