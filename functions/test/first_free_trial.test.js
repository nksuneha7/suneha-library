/* eslint-disable require-jsdoc, max-len */
const {test} = require("node:test");
const assert = require("node:assert/strict");
const {initializeFirstFreeTrial} = require("../first_free_trial_functions");

function plan() {
  const limits = {};
  for (const key of ["activeStudents", "rooms", "totalSeats", "shifts", "devices",
    "expenseEntriesPerMonth", "feePaymentsPerMonth", "maxSeatsPerRoom", "maxSeatCreatePerOperation"]) {
    limits[key] = {unlimited: false, value: 5};
  }
  return {schemaVersion: 3, planVersion: 7, name: "Trial", planType: "trial",
    isFirstFreePlan: true, isActive: true, trialDays: 7, limits,
    features: {reports: false, attendance: true}, fairUse: {note: "canonical"}};
}

// Optimistic transaction double: overlapping reads cause retries before writes.
// The same behavioral suite below also runs against real Firestore when available.
function memoryDb() {
  const records = new Map();
  let version = 0;
  return {
    doc: (path) => ({path,
      set: async (data) => {
        records.set(path, data);
        version++;
      },
      delete: async () => {
        records.delete(path);
        version++;
      },
      get: async () => ({exists: records.has(path), data: () => records.get(path)})}),
    collection: (path) => ({where: () => ({collection: path})}),
    runTransaction: async (callback) => {
      for (;;) {
        const seen = version;
        const writes = [];
        const result = await callback({
          get: async (ref) => ref.collection ? {docs: [...records.entries()]
              .filter(([path, data]) => path.startsWith(ref.collection + "/") && data.isFirstFreePlan)
              .map(([path, data]) => ({id: path.split("/").pop(), data: () => data}))} :
            {exists: records.has(ref.path), data: () => records.get(ref.path)},
          create: (ref, data) => writes.push([ref.path, data]),
        });
        if (seen !== version) continue;
        for (const [path] of writes) assert.equal(records.has(path), false);
        for (const [path, data] of writes) records.set(path, data);
        if (writes.length) version++;
        return result;
      }
    },
  };
}

async function suite(db) {
  const prefix = `p001-${Date.now()}-${Math.random().toString(36).slice(2)}`;
  const planRef = db.doc(`plans/${prefix}`);
  const canonical = plan();
  await planRef.set(canonical);
  const paths = [planRef];
  function owner(suffix) {
    const uid = prefix + suffix;
    const current = db.doc(`users/${uid}/subscription/current`);
    const marker = db.doc(`users/${uid}/internal/first_free_trial`);
    paths.push(current, marker);
    return {current, marker, request: {auth: {uid}, data: {}}};
  }
  try {
    await assert.rejects(initializeFirstFreeTrial(db, {data: {}}), {code: "unauthenticated"});
    const a = owner("signup");
    for (const data of [
      {entitlementSnapshot: {limits: {activeStudents: {unlimited: true, value: 0}}}},
      {planVersion: 999}, {features: {reports: true}}, {ownerUid: "victim"},
    ]) {
      await assert.rejects(initializeFirstFreeTrial(db, {...a.request, data}), {code: "invalid-argument"});
      assert.equal((await a.current.get()).exists, false);
    }
    assert.equal((await initializeFirstFreeTrial(db, a.request)).status, "created");
    const first = (await a.current.get()).data();
    assert.deepEqual(first.entitlementSnapshot.limits, canonical.limits);
    assert.deepEqual(first.entitlementSnapshot.features, canonical.features);
    assert.deepEqual(first.entitlementSnapshot.fairUse, canonical.fairUse);
    assert.equal(first.entitlementSnapshot.schemaVersion, 3);
    assert.equal(first.entitlementSnapshot.planVersion, 7);
    assert.equal(first.endDate.toMillis() - first.startDate.toMillis(), 7 * 86400000);
    assert.equal((await a.marker.get()).exists, true);
    assert.equal((await initializeFirstFreeTrial(db, a.request)).status, "already-initialized");
    assert.deepEqual((await a.current.get()).data(), first);
    // Canonical plan edits do not change a grandfathered subscription.
    await planRef.set({...canonical, planVersion: 8});
    await initializeFirstFreeTrial(db, a.request);
    assert.deepEqual((await a.current.get()).data(), first);
    await a.current.delete();
    await assert.rejects(initializeFirstFreeTrial(db, a.request), {code: "failed-precondition"});
    assert.equal((await a.current.get()).exists, false);
    const b = owner("concurrent");
    const results = await Promise.all(Array.from({length: 8}, () => initializeFirstFreeTrial(db, b.request)));
    assert.equal(results.filter((result) => result.status === "created").length, 1);
    assert.equal(results.filter((result) => result.status === "already-initialized").length, 7);
    assert.equal((await b.current.get()).data().entitlementSnapshot.planVersion, 8);
    const c = owner("paid");
    const paid = {status: "active", planId: "paid", purchaseToken: "test", entitlementSnapshot: {planVersion: 2}};
    await c.current.set(paid);
    await initializeFirstFreeTrial(db, c.request);
    assert.deepEqual((await c.current.get()).data(), paid);
    assert.equal((await c.marker.get()).exists, false);
    const d = owner("invalid");
    await planRef.set({...canonical, limits: {}});
    await assert.rejects(initializeFirstFreeTrial(db, d.request), {code: "failed-precondition"});
    assert.equal((await d.current.get()).exists, false);
    assert.equal((await d.marker.get()).exists, false);
    await planRef.set({...canonical, isActive: false});
    assert.equal((await initializeFirstFreeTrial(db, d.request)).status, "no-active-trial");
    assert.equal((await d.current.get()).exists, false);
    await planRef.set(canonical);
    const duplicate = db.doc(`plans/${prefix}-duplicate`);
    paths.push(duplicate);
    await duplicate.set(canonical);
    await assert.rejects(initializeFirstFreeTrial(db, d.request), {code: "failed-precondition"});
    assert.equal((await d.marker.get()).exists, false);
    await duplicate.delete();
    canonical.limits.totalSeats = {unlimited: true, value: 0};
    await planRef.set(canonical);
    await initializeFirstFreeTrial(db, d.request);
    assert.deepEqual((await d.current.get()).data().entitlementSnapshot.limits.totalSeats,
        {unlimited: true, value: 0});
  } finally {
    await Promise.all(paths.map((ref) => ref.delete()));
  }
}

test("P0-01: auth, canonical terms, forgery, retry, concurrency, redemption, paid preservation", async () => {
  await suite(memoryDb());
});

test("P0-01: real Firestore transaction integration (dedicated emulator only)", {
  skip: !process.env.FIRESTORE_EMULATOR_HOST,
}, async () => {
  const {initializeApp, deleteApp} = require("firebase-admin/app");
  const {getFirestore} = require("firebase-admin/firestore");
  const app = initializeApp({projectId: "demo-suneha-p001"}, "p001-test");
  const db = getFirestore(app);
  try {
    await suite(db);
  } finally {
    await db.terminate();
    await deleteApp(app);
  }
});
