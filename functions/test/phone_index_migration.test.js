/* eslint-disable max-len */

const assert = require("node:assert/strict");
const {before, test} = require("node:test");
const {initializeApp, getApps} = require("firebase-admin/app");

let migration;

before(() => {
  if (getApps().length === 0) initializeApp({projectId: "phone-migration-test"});
  migration = require("../phone_index_migration");
});

test("dry-run plan reports missing, invalid, unique and collision phones", () => {
  const plan = migration.buildMigrationPlan([
    {uid: "a", phone: "9999999999"},
    {uid: "b", phone: "+919999999999"},
    {uid: "c", phone: "8888888888"},
    {uid: "d", phone: ""},
    {uid: "e", phone: "123"},
  ]);
  assert.equal(plan.totalOwners, 5);
  assert.equal(plan.validPhones, 3);
  assert.equal(plan.missingPhones, 1);
  assert.equal(plan.invalidPhones, 1);
  assert.equal(plan.uniqueCanonicalPhones, 2);
  assert.equal(plan.collisionPhones, 1);
  assert.equal(plan.eligible.length, 1);
  assert.equal(plan.collisions[0].maskedPhone, "+91******9999");
});

test("migration plan never prints full phone numbers in collisions", () => {
  const plan = migration.buildMigrationPlan([
    {uid: "a", phone: "9999999999"},
    {uid: "b", phone: "+919999999999"},
  ]);
  assert.equal(JSON.stringify(plan.collisions).includes("+919999999999"), false);
});

test("apply never overwrites an index owned by another owner", async () => {
  const stored = new Map();
  const plan = migration.buildMigrationPlan([
    {uid: "owner-a", phone: "9999999999"},
  ]);
  stored.set(`auth_phone_index/${plan.eligible[0].hash}`, {
    ownerUid: "owner-b",
  });
  const firestore = {
    collection: (name) => ({doc: (id) => ({path: `${name}/${id}`})}),
    runTransaction: async (operation) => operation({
      get: async (ref) => ({
        exists: stored.has(ref.path),
        data: () => stored.get(ref.path),
      }),
      create: (ref, value) => stored.set(ref.path, value),
      set: (ref, value) => stored.set(ref.path, value),
    }),
  };
  const result = await migration.applyMigrationPlan(firestore, plan);
  assert.equal(result.created, 0);
  assert.equal(result.conflicts.length, 1);
  assert.equal(
      stored.get(`auth_phone_index/${plan.eligible[0].hash}`).ownerUid,
      "owner-b",
  );
});

test("apply skips owner when phone changed after plan was built", async () => {
  const stored = new Map();
  const plan = migration.buildMigrationPlan([
    {uid: "owner-a", phone: "9999999999"},
  ]);

  stored.set("users/owner-a", {
    uid: "owner-a",
    phone: "8888888888",
  });

  const firestore = {
    collection: (name) => ({doc: (id) => ({path: `${name}/${id}`})}),
    runTransaction: async (operation) => operation({
      get: async (ref) => ({
        exists: stored.has(ref.path),
        data: () => stored.get(ref.path),
      }),
      create: (ref, value) => stored.set(ref.path, value),
      set: (ref, value) => stored.set(ref.path, value),
    }),
  };

  const result = await migration.applyMigrationPlan(firestore, plan);

  assert.equal(result.created, 0);
  assert.equal(result.conflicts.length, 1);
  assert.equal(
      stored.has(`auth_phone_index/${plan.eligible[0].hash}`),
      false,
  );
  assert.equal(
      stored.get("users/owner-a").phone,
      "8888888888",
  );
});
