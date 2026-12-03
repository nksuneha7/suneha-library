/* eslint-disable require-jsdoc, max-len */
const {test, after} = require("node:test");
const assert = require("node:assert/strict");
const crypto = require("crypto");
const Module = require("node:module");
const firestore = require("firebase-admin/firestore");
const {playOwnerBinding} = require("../play_owner_binding");

const token = "synthetic-binding-test-token";
const hash = crypto.createHash("sha256").update(token).digest("hex");
const purchasePath = `play_billing_purchases/${hash}`;
const plan = {name: "Plan", planType: "paid", schemaVersion: 3, planVersion: 1,
  isActive: true, limits: {devices: {unlimited: false, value: 2}}, features: {},
  playBilling: {enabled: true, productId: "product", monthlyEnabled: true,
    monthlyBasePlanId: "monthly"}};
let records;
let googlePurchase;
let googleFailure;
let beforeGoogleReturn;
let acknowledgements;
let writes;
let beforeTransaction;
let queue;
function ref(path) {
  return {path, id: path.split("/").pop(), collection: (name) => collection(`${path}/${name}`),
    get: async () => ({exists: records.has(path), data: () => records.get(path)}),
    set: async (data) => {
      records.set(path, {...records.get(path), ...data});
      if (!path.startsWith("play_billing_reconciliation/")) writes++;
    }};
}
function collection(path) {
  return {doc: (id) => ref(`${path}/${id}`),
    where: () => ({limit: () => ({get: async () => ({docs: [
      {id: "plan", data: () => plan},
    ]})})})};
}
const db = {doc: ref, collection, runTransaction: (callback) => {
  const run = queue.then(async () => {
    const staged = [];
    const result = await callback({get: (document) => {
      if (beforeTransaction && document.path === purchasePath) {
        beforeTransaction(); beforeTransaction = null;
      }
      return document.get();
    },
    set: (document, data) => staged.push([document, data])});
    for (const [document, data] of staged) await document.set(data);
    return result;
  });
  queue = run.catch(() => {});
  return run;
}};
const originalLoad = Module._load;
Module._load = function(id, ...args) {
  if (id === "firebase-admin/firestore") return {...firestore, getFirestore: () => db};
  if (id === "googleapis") {
    return {google: {auth: {GoogleAuth: class {}},
      androidpublisher: () => ({purchases: {
        subscriptionsv2: {get: async () => {
          if (googleFailure) throw googleFailure;
          if (beforeGoogleReturn) {
            const hook = beforeGoogleReturn; beforeGoogleReturn = null;
            hook();
          }
          return {data: googlePurchase};
        }},
        subscriptions: {acknowledge: async () => {
          acknowledgements++;
        }},
      }})}};
  }
  return originalLoad.call(this, id, ...args);
};
let verify;
try {
  verify = require("../play_billing_functions").verifyGooglePlaySubscription;
} catch (error) {
  Module._load = originalLoad;
  throw error;
}
after(() => {
  Module._load = originalLoad;
});
function reset(binding = playOwnerBinding("owner-A")) {
  records = new Map([["plans/plan", plan]]);
  writes = 0;
  googleFailure = null;
  beforeGoogleReturn = null;
  acknowledgements = 0;
  beforeTransaction = null;
  queue = Promise.resolve();
  googlePurchase = {subscriptionState: "SUBSCRIPTION_STATE_ACTIVE",
    acknowledgementState: "ACKNOWLEDGEMENT_STATE_PENDING",
    startTime: new Date(Date.now() - 1000).toISOString(),
    lineItems: [{productId: "product", offerDetails: {basePlanId: "monthly"},
      expiryTime: new Date(Date.now() + 86400000).toISOString()}],
    externalAccountIdentifiers: {obfuscatedExternalAccountId: binding}};
}
function claim(uid, extra = {}) {
  return verify.run({auth: {uid}, data: {productId: "product", purchaseToken: token, ...extra}});
}
test("matching Google binding grants entitlement and opaque index ownership", async () => {
  reset();
  assert.equal((await claim("owner-A")).ok, true);
  assert.equal(records.get(purchasePath).ownerUid, "owner-A");
  assert.equal(records.get("users/owner-A/subscription/current").status, "active");
  assert.equal(acknowledgements, 1);
});
test("mismatch writes no entitlement/index, acknowledges nothing and logs no token", async (t) => {
  reset();
  const logged = [];
  t.mock.method(console, "error", (...values) => logged.push(values.join(" ")));
  await assert.rejects(claim("owner-B"), (e) => e.details.reason === "purchase-owner-binding-mismatch");
  assert.equal(writes, 0);
  assert.equal(records.has(purchasePath), false);
  assert.equal(records.has("users/owner-B/subscription/current"), false);
  assert.equal(acknowledgements, 0);
  assert.equal(logged.some((line) => line.includes(token)), false);
});
test("same-owner retry uses the same index and subscription/history IDs", async () => {
  reset();
  await claim("owner-A");
  const paths = [...records.keys()].sort();
  googlePurchase.acknowledgementState = "ACKNOWLEDGEMENT_STATE_ACKNOWLEDGED";
  await claim("owner-A");
  assert.deepEqual([...records.keys()].sort(), paths);
  assert.equal(acknowledgements, 1);
});
test("indexed token belonging to another owner is still rejected", async () => {
  reset();
  await claim("owner-A");
  const before = writes;
  await assert.rejects(claim("owner-B"), (e) => e.details.reason === "purchase-token-reused");
  assert.equal(writes, before);
  assert.equal(records.get(purchasePath).ownerUid, "owner-A");
});
test("concurrent first claims cannot bypass owner binding", async () => {
  reset();
  const results = await Promise.allSettled([claim("owner-B"), claim("owner-A"), claim("owner-B")]);
  assert.equal(results[0].status, "rejected");
  assert.equal(results[2].status, "rejected");
  // Contention returns a safe retry, rather than allowing overlapping Google responses.
  if (results[1].status === "rejected") {
    assert.equal(results[1].reason.details.reason, "play-reconciliation-retry");
    await claim("owner-A");
  }
  assert.equal(records.get(purchasePath).ownerUid, "owner-A");
});
test("unindexed legacy token fails closed; indexed same-owner legacy retry works", async () => {
  reset(undefined);
  delete googlePurchase.externalAccountIdentifiers;
  await assert.rejects(claim("owner-A"), (e) => e.details.reason === "purchase-owner-binding-required");
  assert.equal(writes, 0);
  assert.equal(acknowledgements, 0);
  reset();
  await claim("owner-A");
  googlePurchase.externalAccountIdentifiers = {
    obfuscatedExternalAccountId: "legacy-or-older-binding-format",
  };
  assert.equal((await claim("owner-A")).ok, true);
  await assert.rejects(claim("owner-B"), (e) => e.details.reason === "purchase-token-reused");
});
test("client owner UID and binding cannot override authenticated expected owner", async () => {
  reset();
  await assert.rejects(claim("owner-B", {ownerUid: "owner-A", uid: "owner-A",
    obfuscatedExternalAccountId: playOwnerBinding("owner-A")}),
  (e) => e.details.reason === "purchase-owner-binding-mismatch");
  assert.equal(writes, 0);
});
test("ownership is checked again against transaction-authoritative index", async () => {
  reset();
  beforeTransaction = () => records.set(purchasePath, {ownerUid: "owner-B"});
  await assert.rejects(claim("owner-A"), (e) => e.details.reason === "purchase-token-reused");
  assert.equal(writes, 0);
  assert.equal(acknowledgements, 0);
});
test("binding is stable domain-separated SHA256, not raw UID/email/phone", () => {
  const expected = crypto.createHash("sha256").update("suneha-play-owner-v1:owner-A").digest("hex");
  assert.equal(playOwnerBinding("owner-A"), expected);
  assert.match(expected, /^[a-f0-9]{64}$/);
  assert.notEqual(expected, playOwnerBinding("owner-B"));
  assert.equal(expected.includes("owner-A"), false);
});

test("indexed negative client verification disables saved access before rejecting", async () => {
  reset();
  await claim("owner-A");
  googlePurchase.subscriptionState = "SUBSCRIPTION_STATE_ON_HOLD";
  await assert.rejects(claim("owner-A"), (e) => e.details.reason === "subscription-not-entitled");
  assert.equal(records.get("users/owner-A/subscription/current").status, "on_hold");
  assert.equal(acknowledgements, 1);
});

test("indexed active client retry cannot overwrite a newer/manual current subscription", async () => {
  reset();
  await claim("owner-A");
  const path = "users/owner-A/subscription/current";
  const current = {...records.get(path), subscriptionId: "manual-new", assignedBy: "admin"};
  records.set(path, current);
  await claim("owner-A");
  assert.deepEqual(records.get(path), current);
});

test("expired indexed client verification reconciles expiry before rejecting", async () => {
  reset();
  await claim("owner-A");
  googlePurchase.lineItems[0].expiryTime = new Date(Date.now() - 1000).toISOString();
  await assert.rejects(claim("owner-A"), (e) => e.details.reason === "subscription-not-entitled");
  assert.equal(records.get("users/owner-A/subscription/current").status, "expired");
});

test("client Google API failure preserves access and does not log purchase token", async (t) => {
  reset();
  await claim("owner-A");
  const current = records.get("users/owner-A/subscription/current");
  const logs = [];
  t.mock.method(console, "error", (...args) => logs.push(args.join(" ")));
  googleFailure = new Error(`Synthetic Google request URL contains ${token}`);
  await assert.rejects(claim("owner-A"), (e) => e.code === "unavailable");
  assert.deepEqual(records.get("users/owner-A/subscription/current"), current);
  assert.equal(logs.join(" ").includes(token), false);
});

test("pending new purchase does not create paid entitlement/index or acknowledge", async () => {
  reset();
  googlePurchase.subscriptionState = "SUBSCRIPTION_STATE_PENDING";
  await assert.rejects(claim("owner-A"), (e) => e.details.reason === "subscription-not-entitled");
  assert.equal(writes, 0);
  assert.equal(records.has(purchasePath), false);
  assert.equal(acknowledgements, 0);
});

test("stale client Google response cannot overwrite successor state or release successor fence", async () => {
  reset();
  await claim("owner-A");
  const currentPath = "users/owner-A/subscription/current";
  const leasePath = `play_billing_reconciliation/${hash}`;
  beforeGoogleReturn = () => {
    const lease = records.get(leasePath);
    records.set(leasePath, {...lease, worker: "successor", revision: lease.revision + 1});
    records.set(currentPath, {...records.get(currentPath), status: "expired"});
  };
  await assert.rejects(claim("owner-A"), (e) => e.details.reason === "play-reconciliation-retry");
  assert.equal(records.get(currentPath).status, "expired");
  assert.equal(records.get(leasePath).worker, "successor");
  assert.equal(acknowledgements, 1);
});

function seedCurrentPlay({startMillis, expiryMillis, ownerUid = "owner-A"}) {
  const oldToken = "synthetic-current-play-token";
  const oldHash = crypto.createHash("sha256").update(oldToken).digest("hex");
  const current = {subscriptionId: "play-current", assignedBy: "google_play", status: "active",
    startDate: firestore.Timestamp.fromMillis(startMillis), endDate: firestore.Timestamp.fromMillis(expiryMillis),
    googlePlay: {purchaseTokenHash: oldHash}};
  records.set("users/owner-A/subscription/current", current);
  records.set(`play_billing_purchases/${oldHash}`, {ownerUid, subscriptionId: current.subscriptionId,
    purchaseTokenHash: oldHash, startDate: current.startDate, endDate: current.endDate});
  return {current, oldToken, oldHash};
}

test("older unindexed annual token cannot replace newer monthly current despite later expiry", async () => {
  reset();
  const now = Date.now();
  const {current} = seedCurrentPlay({startMillis: now - 1000, expiryMillis: now + 86400000});
  googlePurchase.startTime = new Date(now - 86400000).toISOString();
  googlePurchase.lineItems[0].expiryTime = new Date(now + 86400000 * 365).toISOString();
  await assert.rejects(claim("owner-A"), (e) => e.details.reason === "current-subscription-protected");
  assert.deepEqual(records.get("users/owner-A/subscription/current"), current);
  assert.equal(records.has(purchasePath), false);
  assert.equal(writes, 0);
  assert.equal(acknowledgements, 0);
});

test("new unindexed purchase cannot replace active manual subscription, even with stale Play metadata", async () => {
  reset();
  const current = {subscriptionId: "manual", assignedBy: "admin-uid", status: "active",
    startDate: firestore.Timestamp.fromMillis(Date.now() - 86400000),
    endDate: firestore.Timestamp.fromMillis(Date.now() + 86400000),
    googlePlay: {purchaseTokenHash: "stale-hash"}, isFirstFreePlan: true, isFreeTrial: true};
  records.set("users/owner-A/subscription/current", current);
  await assert.rejects(claim("owner-A"), (e) => e.details.reason === "current-subscription-protected");
  assert.deepEqual(records.get("users/owner-A/subscription/current"), current);
  assert.equal(records.has(purchasePath), false);
  assert.equal(acknowledgements, 0);
});

test("legitimate linked upgrade/downgrade replaces current even with shorter expiry and equal start", async () => {
  reset();
  const start = new Date(googlePurchase.startTime).getTime();
  const {oldToken, oldHash} = seedCurrentPlay({startMillis: start, expiryMillis: Date.now() + 86400000 * 365});
  googlePurchase.linkedPurchaseToken = oldToken;
  await claim("owner-A");
  assert.equal(records.get("users/owner-A/subscription/current").googlePlay.purchaseTokenHash, hash);
  assert.equal(records.get(`play_billing_purchases/${oldHash}`).replacedByTokenHash, hash);
});

test("genuinely newer unlinked purchase remains allowed despite shorter expiry", async () => {
  reset();
  seedCurrentPlay({startMillis: Date.now() - 86400000, expiryMillis: Date.now() + 86400000 * 365});
  await claim("owner-A");
  assert.equal(records.get("users/owner-A/subscription/current").googlePlay.purchaseTokenHash, hash);
});

test("first paid purchase can replace the existing system first-free trial", async () => {
  reset();
  records.set("users/owner-A/subscription/current", {assignedBy: "system", planType: "trial", status: "trial",
    isFirstFreePlan: true, isFreeTrial: true, endDate: firestore.Timestamp.fromMillis(Date.now() + 86400000)});
  await claim("owner-A");
  assert.equal(records.get("users/owner-A/subscription/current").assignedBy, "google_play");
});

test("linked replacement cannot use another owner's current index as authorization", async () => {
  reset();
  const {oldToken, current} = seedCurrentPlay({startMillis: Date.now() - 86400000,
    expiryMillis: Date.now() + 86400000, ownerUid: "owner-B"});
  googlePurchase.linkedPurchaseToken = oldToken;
  await assert.rejects(claim("owner-A"), (e) => e.details.reason === "linked-token-owner-mismatch");
  assert.deepEqual(records.get("users/owner-A/subscription/current"), current);
  assert.equal(records.has(purchasePath), false);
});

test("failed pending replacement client verification preserves separately valid linked current", async () => {
  reset();
  const {oldToken, current, oldHash} = seedCurrentPlay({startMillis: Date.now() - 86400000,
    expiryMillis: Date.now() + 86400000});
  const linkedIndex = records.get(`play_billing_purchases/${oldHash}`);
  googlePurchase.subscriptionState = "SUBSCRIPTION_STATE_PENDING_PURCHASE_CANCELED";
  googlePurchase.linkedPurchaseToken = oldToken;
  await assert.rejects(claim("owner-A"), (e) => e.details.reason === "subscription-not-entitled");
  assert.deepEqual(records.get("users/owner-A/subscription/current"), current);
  assert.deepEqual(records.get(`play_billing_purchases/${oldHash}`), linkedIndex);
  assert.equal(records.has(purchasePath), false);
  assert.equal(acknowledgements, 0);
});

test("linked purchase from an older chain cannot replace different current even if candidate start is later", async () => {
  reset();
  const {current} = seedCurrentPlay({startMillis: Date.now() - 86400000, expiryMillis: Date.now() + 86400000});
  const olderToken = "different-old-chain-token";
  const olderHash = crypto.createHash("sha256").update(olderToken).digest("hex");
  records.set(`play_billing_purchases/${olderHash}`, {ownerUid: "owner-A"});
  googlePurchase.linkedPurchaseToken = olderToken;
  await assert.rejects(claim("owner-A"), (e) => e.details.reason === "current-subscription-protected");
  assert.deepEqual(records.get("users/owner-A/subscription/current"), current);
  assert.equal(records.has(purchasePath), false);
});

test("current changed to manual during verification is transactionally protected", async () => {
  reset();
  const current = {subscriptionId: "manual", assignedBy: "admin", status: "active",
    endDate: firestore.Timestamp.fromMillis(Date.now() + 86400000)};
  beforeTransaction = () => records.set("users/owner-A/subscription/current", current);
  await assert.rejects(claim("owner-A"), (e) => e.details.reason === "current-subscription-protected");
  assert.deepEqual(records.get("users/owner-A/subscription/current"), current);
  assert.equal(writes, 0);
});
