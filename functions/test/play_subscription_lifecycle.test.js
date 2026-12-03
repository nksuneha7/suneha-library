/* eslint-disable require-jsdoc, max-len */
const {test} = require("node:test");
const assert = require("node:assert/strict");
const {acquireFence, releaseFence, reconcileIndexedPurchase, LEASE_MS} =
  require("../play_subscription_lifecycle");
const {fixture, hash, currentPath, purchasePath} = require("./play_lifecycle_test_support");

async function reconcile(f, options = {}) {
  const fence = await acquireFence(f.db, hash);
  try {
    return await reconcileIndexedPurchase({db: f.db, hash,
      googlePurchase: f.googlePurchase, fence, expectedOwnerUid: "owner-A", ...options});
  } finally {
    await releaseFence(f.db, fence);
  }
}

for (const state of ["ACTIVE", "IN_GRACE_PERIOD", "CANCELED", "PENDING",
  "ON_HOLD", "PAUSED", "EXPIRED", "PENDING_PURCHASE_CANCELED"]) {
  test(`${state} maps to the authoritative access state and preserves purchased limits`, async () => {
    const f = fixture();
    const original = f.records.get(purchasePath).entitlementSnapshot;
    f.googlePurchase.subscriptionState = `SUBSCRIPTION_STATE_${state}`;
    await reconcile(f);
    const current = f.records.get(currentPath);
    const active = ["ACTIVE", "IN_GRACE_PERIOD", "CANCELED"].includes(state);
    assert.equal(current.status, active ? "active" : state.toLowerCase());
    assert.deepEqual(current.entitlementSnapshot.limits, original.limits);
    assert.deepEqual(current.entitlementSnapshot.features, original.features);
    assert.equal(current.entitlementSnapshot.planVersion, original.planVersion);
    assert.equal(f.records.get(purchasePath).ownerUid, "owner-A");
  });
}

test("active/canceled expiry that has passed disables paid access", async () => {
  for (const state of ["ACTIVE", "CANCELED"]) {
    const f = fixture();
    f.googlePurchase.subscriptionState = `SUBSCRIPTION_STATE_${state}`;
    f.googlePurchase.lineItems[0].expiryTime = new Date(Date.now() - 1000).toISOString();
    await reconcile(f);
    assert.equal(f.records.get(currentPath).status, "expired");
  }
});

test("pending without Google expiry retains previous date evidence but disables access", async () => {
  const f = fixture();
  f.googlePurchase.subscriptionState = "SUBSCRIPTION_STATE_PENDING";
  delete f.googlePurchase.lineItems[0].expiryTime;
  const expiry = f.records.get(currentPath).endDate.toMillis();
  await reconcile(f);
  assert.equal(f.records.get(currentPath).status, "pending");
  assert.equal(f.records.get(currentPath).endDate.toMillis(), expiry);
});

test("renewal extends expiry without repricing/versioning the purchased snapshot", async () => {
  const f = fixture();
  const expiry = Date.now() + 86400000 * 30;
  f.googlePurchase.lineItems[0].expiryTime = new Date(expiry).toISOString();
  await reconcile(f);
  assert.equal(f.records.get(currentPath).endDate.toMillis(), expiry);
});

test("duplicate evidence performs no lifecycle writes or duplicate history", async () => {
  const f = fixture();
  await reconcile(f);
  const count = f.writes.filter((p) => !p.startsWith("play_billing_reconciliation/")).length;
  assert.equal((await reconcile(f)).changed, false);
  assert.equal(f.writes.filter((p) => !p.startsWith("play_billing_reconciliation/")).length, count);
  assert.equal([...f.records.keys()].filter((p) => p.startsWith("subscription_history/")).length, 1);
});

test("active -> hold -> active with identical expiry preserves both transition histories", async () => {
  const f = fixture();
  await reconcile(f);
  f.googlePurchase.subscriptionState = "SUBSCRIPTION_STATE_ON_HOLD";
  await reconcile(f);
  f.googlePurchase.subscriptionState = "SUBSCRIPTION_STATE_ACTIVE";
  await reconcile(f);
  assert.equal([...f.records.keys()].filter((p) => p.startsWith("subscription_history/")).length, 3);
});

for (const replacement of [
  {subscriptionId: "new-play", googlePlay: {purchaseTokenHash: "new-hash"}},
  {subscriptionId: "manual", assignedBy: "admin"},
  {assignedBy: "admin"},
]) {
  test(`old token cannot alter current replacement ${JSON.stringify(replacement)}`, async () => {
    const f = fixture();
    const current = {...f.records.get(currentPath), ...replacement};
    f.records.set(currentPath, current);
    f.googlePurchase.subscriptionState = "SUBSCRIPTION_STATE_EXPIRED";
    await reconcile(f);
    assert.deepEqual(f.records.get(currentPath), current);
    assert.equal(f.records.get(purchasePath).subscriptionState, "SUBSCRIPTION_STATE_EXPIRED");
    assert.equal(f.records.get("subscriptions/play-existing").status, "expired");
  });
}

test("unknown state, malformed expiry and product/base-plan mismatch preserve access", async () => {
  for (const mutate of [
    (p) => p.subscriptionState = "UNKNOWN",
    (p) => p.lineItems[0].expiryTime = null,
    (p) => p.lineItems[0].productId = "other",
    (p) => p.lineItems[0].offerDetails.basePlanId = "other",
  ]) {
    const f = fixture();
    const current = f.records.get(currentPath);
    mutate(f.googlePurchase);
    await assert.rejects(reconcile(f));
    assert.deepEqual(f.records.get(currentPath), current);
    assert.equal(f.writes.some((p) => p.startsWith("subscription_history/")), false);
  }
});

test("cross-owner index change or linked token cannot mutate billing evidence", async () => {
  for (const linked of [false, true]) {
    const f = fixture();
    if (linked) {
      const {hashToken} = require("../play_subscription_lifecycle");
      f.googlePurchase.linkedPurchaseToken = "other-owner-linked-token";
      f.records.set(`play_billing_purchases/${hashToken(f.googlePurchase.linkedPurchaseToken)}`, {ownerUid: "owner-B"});
    } else {
      f.records.set(purchasePath, {...f.records.get(purchasePath), ownerUid: "owner-B"});
    }
    await assert.rejects(reconcile(f), (e) => e.code === "permission-denied");
    assert.equal(f.writes.some((p) => p === currentPath), false);
  }
});

test("expired worker loses fence after takeover and cannot commit or release successor lease", async () => {
  const f = fixture();
  let clock = Date.now();
  const now = () => clock;
  const first = await acquireFence(f.db, hash, now);
  clock += LEASE_MS + 1;
  const second = await acquireFence(f.db, hash, now);
  const latest = {...f.googlePurchase, subscriptionState: "SUBSCRIPTION_STATE_EXPIRED"};
  await reconcileIndexedPurchase({db: f.db, hash, fence: second,
    googlePurchase: latest, expectedOwnerUid: "owner-A", now});
  await assert.rejects(reconcileIndexedPurchase({db: f.db, hash, fence: first,
    googlePurchase: f.googlePurchase, expectedOwnerUid: "owner-A", now}),
  (e) => e.details.reason === "play-reconciliation-retry");
  await releaseFence(f.db, first);
  assert.equal(f.records.get(second.ref.path).worker, second.worker);
  assert.equal(f.records.get(currentPath).status, "expired");
});

test("unexpired lease rejects concurrent client/RTDN worker; released lease permits fresh retry", async () => {
  const f = fixture();
  const fence = await acquireFence(f.db, hash);
  await assert.rejects(acquireFence(f.db, hash), (e) => e.details.reason === "play-reconciliation-retry");
  await releaseFence(f.db, fence);
  await reconcile(f);
});

test("Firestore transaction retry discards first attempt and writes only one history event", async () => {
  const f = fixture();
  const fence = await acquireFence(f.db, hash);
  f.retryNextTransaction();
  await reconcileIndexedPurchase({db: f.db, hash, fence,
    googlePurchase: f.googlePurchase, expectedOwnerUid: "owner-A"});
  assert.equal(f.writes.filter((p) => p.startsWith("subscription_history/")).length, 1);
});

test("transaction retry rechecks ownership before any entitlement commit", async () => {
  const f = fixture();
  const fence = await acquireFence(f.db, hash);
  f.retryNextTransaction(() => {
    f.records.set(purchasePath, {...f.records.get(purchasePath), ownerUid: "owner-B"});
  });
  await assert.rejects(reconcileIndexedPurchase({db: f.db, hash, fence,
    googlePurchase: f.googlePurchase, expectedOwnerUid: "owner-A"}),
  (e) => e.code === "permission-denied");
  assert.equal(f.writes.some((p) => p === currentPath), false);
  assert.equal(f.records.get(purchasePath).ownerUid, "owner-B");
});

test("lease expiring during transaction reads cannot commit lifecycle writes", async () => {
  const f = fixture();
  const started = Date.now();
  const fence = await acquireFence(f.db, hash, () => started);
  let calls = 0;
  const now = () => ++calls <= 2 ? started : started + LEASE_MS + 1;
  await assert.rejects(reconcileIndexedPurchase({db: f.db, hash, fence,
    googlePurchase: f.googlePurchase, expectedOwnerUid: "owner-A", now}),
  (e) => e.details.reason === "play-reconciliation-retry");
  assert.equal(f.writes.some((p) => p === currentPath), false);
});

test("missing global record fails before all lifecycle writes and preserves current access/evidence", async () => {
  const f = fixture();
  f.records.delete("subscriptions/play-existing");
  const current = f.records.get(currentPath);
  const index = f.records.get(purchasePath);
  f.googlePurchase.subscriptionState = "SUBSCRIPTION_STATE_EXPIRED";
  await assert.rejects(reconcile(f), (e) => e.details.reason === "play-subscription-record-missing");
  assert.equal(f.records.has("subscriptions/play-existing"), false);
  assert.deepEqual(f.records.get(currentPath), current);
  assert.deepEqual(f.records.get(purchasePath), index);
  assert.equal(f.writes.some((p) => !p.startsWith("play_billing_reconciliation/")), false);
});

test("canceled pending replacement changes only its own record, never its separately valid linked subscription", async () => {
  const f = fixture();
  const {hashToken} = require("../play_subscription_lifecycle");
  const linkedToken = "separately-valid-linked-subscription-token";
  const linkedHash = hashToken(linkedToken);
  const linkedIndex = {...f.records.get(purchasePath), purchaseTokenHash: linkedHash, subscriptionId: "valid-linked"};
  f.records.set(`play_billing_purchases/${linkedHash}`, linkedIndex);
  const current = {...f.records.get(currentPath), subscriptionId: linkedIndex.subscriptionId,
    googlePlay: {purchaseTokenHash: linkedHash}};
  f.records.set(currentPath, current);
  f.records.set("subscriptions/valid-linked", {...current, ownerUid: "owner-A"});
  const linkedGlobal = f.records.get("subscriptions/valid-linked");
  f.googlePurchase.subscriptionState = "SUBSCRIPTION_STATE_PENDING_PURCHASE_CANCELED";
  f.googlePurchase.linkedPurchaseToken = linkedToken;
  await reconcile(f);
  assert.deepEqual(f.records.get(currentPath), current);
  assert.deepEqual(f.records.get(`play_billing_purchases/${linkedHash}`), linkedIndex);
  assert.deepEqual(f.records.get("subscriptions/valid-linked"), linkedGlobal);
  assert.equal(f.records.get("subscriptions/play-existing").status, "pending_purchase_canceled");
});
